# https://soundinator.net

require 'shellwords'
require 'json'
require 'base64'
require 'tempfile'
require 'tmpdir'

module SoundManager
  MAX_PERSISTENT_SPEECH_TEXT_CHARS = 10_000
  MAX_PERSISTENT_RESPONSE_BYTES = 64 * 1024 * 1024
  class << self
    def speaking?
      @speaking ||= false
    end

    def speaking=(value)
      @speaking = value
      # Zodra het spreken klaar is, starten we direct de wachtrij als die er is!
      process_queue unless value || @shutting_down
    end

    def active_sources
      @active_sources ||= {}
    end

    def active_process_groups
      @active_process_groups ||= {}
    end

    def normalize_word(word, lang:)
      text = word.unicode_normalize(:nfd)

      if lang.to_s.downcase.start_with?('ru')
        text = text.gsub(/[\u0300\u0301]/, '') # Russische klemtoontekens
      end

      text.unicode_normalize(:nfc)
    end

    def say(word, command:, voice: nil, lang: nil, on_loading: nil, on_ready: nil)
      raise ArgumentError, 'speech_not_configured' if command.to_s.empty?
      return if @shutting_down

      # Als we al aan het spreken zijn, slaan we dit woord op in de wachtrij.
      # Druk je twee keer snel, dan wordt de 'pending' netjes overschreven naar het nieuwste woord.
      if speaking?
        @pending_speech = { word: word, command: command, voice: voice, lang: lang, on_loading: on_loading, on_ready: on_ready }
        return
      end

      execute_say(word, command: command, voice: voice, lang: lang, on_loading: on_loading, on_ready: on_ready)
    end

    # Stop all speech subprocesses before the terminal is restored.
    def shutdown
      @shutting_down = true
      @pending_speech = nil

      process_ids = active_process_groups.keys
      process_ids << @persistent_pid if @persistent_pid
      process_ids.uniq.each { |pid| terminate_process_group(pid) }

      @speech_audio_source&.stop
      @speech_audio_source = nil

      io = @persistent_io
      @persistent_io = nil
      @persistent_pid = nil
      io.close unless io.nil? || io.closed?
      @persistent_thread&.join(0.5)
      @persistent_thread&.kill if @persistent_thread&.alive?
      @persistent_worker_log&.close!
      @persistent_worker_log = nil
      @persistent_worker_log_path = nil

      @speaking = false
      true
    rescue StandardError
      false
    end

    private

    # Audio is optional for application startup and is loaded only when playback is requested.
    # A broken or unavailable native extension must not prevent the rest of SlovoKlad from running.
    def native_audio_available?
      return false if @native_audio_unavailable
      return true if defined?(NativeAudio::Clip) && defined?(NativeAudio::AudioSource)

      require 'native_audio'
      true
    rescue LoadError => error
      @native_audio_unavailable = true
      warn "Audio playback unavailable: #{error.message}"
      false
    end

    def execute_say(word, command:, voice: nil, lang: nil, on_loading: nil, on_ready: nil)
      raise ArgumentError, 'speech_not_configured' if command.to_s.empty?
      raise ArgumentError, 'speech_not_configured' if @shutting_down

      persistent = command.start_with?('persistent:')
      command_body = persistent ? command.delete_prefix('persistent:').strip : command
      raise ArgumentError, 'speech_command_invalid' if command_body.empty?

      template_args = Shellwords.split(command_body)

      unless persistent
        executable = File.basename(template_args.first).downcase.sub(/\.exe\z/, '')
        system_voice_command = %w[say espeak espeak-ng].include?(executable)

        if system_voice_command
          unless template_args.include?('{text}') && template_args.include?('{voice}')
            raise ArgumentError, 'speech_missing_placeholders'
          end
          raise ArgumentError, 'speech_not_configured' if voice.to_s.empty?
        elsif !template_args.include?('{text}')
          raise ArgumentError, 'speech_missing_placeholders'
        end
      end

      persistent_text = normalize_word(word, lang: lang) if persistent
      if persistent_text && persistent_text.length > MAX_PERSISTENT_SPEECH_TEXT_CHARS
        raise ArgumentError, 'speech_text_too_long'
      end

      final_args = template_args.map do |argument|
        value = argument.dup
        value.gsub!('{text}', normalize_word(word, lang: lang)) unless persistent
        value.gsub!('{voice}', voice.to_s) if voice
        value.gsub!('{lang}', lang.to_s) if lang
        value
      end

      self.speaking = true

      if persistent
        return execute_persistent_say(final_args, persistent_text, on_loading: on_loading, on_ready: on_ready)
      end

      execute_one_shot_say(final_args)
      nil
    rescue Errno::ENOENT => e
      self.speaking = false
      raise Errno::ENOENT, e.message
    rescue ArgumentError => e
      self.speaking = false
      raise ArgumentError, e.message.include?('speech_') ? e.message : 'speech_command_invalid'
    end

    # Persistent workers read one JSON object per line and return synthesized WAV
    # data as base64. Ruby handles playback through the native_audio backend.
    def execute_persistent_say(command_args, normalized_word, on_loading: nil, on_ready: nil)
      unless native_audio_available?
        self.speaking = false
        return nil
      end

      io = @persistent_io
      worker_started = !(io && !io.closed?)
      if worker_started
        io = IO.popen(command_args, 'r+', **process_group_options, err: persistent_worker_log)
        raise Errno::ENOENT, 'Could not start persistent speech command' unless io

        io.sync = true
        @persistent_io = io
        @persistent_pid = io.pid
      end

      on_loading&.call if worker_started

      @persistent_thread = Thread.new do
        source = nil
        ready_notified = false
        begin
          io.puts(JSON.generate(text: normalized_word))
          response = read_persistent_worker_line(io)
          raise IOError, 'Persistent speech worker closed its output' unless response

          acknowledgement = read_persistent_response(io, response)
          # New workers may announce readiness before returning the first audio.
          # Workers using the original protocol remain compatible.
          if acknowledgement['ready'] == true
            on_ready&.call
            ready_notified = true
            response = read_persistent_worker_line(io)
            raise IOError, 'Persistent speech worker closed its output' unless response
            acknowledgement = read_persistent_response(io, response)
          end
          if worker_started && !ready_notified
            on_ready&.call
            ready_notified = true
          end
          unless acknowledgement['ok'] == true
            # A synthesis error does not mean the model process is unusable.
            # Keep it alive so the next card does not reload the model.
            log = persistent_worker_log
            log.puts "Persistent speech worker returned an error: #{acknowledgement['error']}"
            log.flush
            next
          end

          wav_data = Base64.strict_decode64(acknowledgement.fetch('audio_wav_base64'))

          Tempfile.create(['slovoklad-speech-', '.wav']) do |wav_file|
            wav_file.binmode
            wav_file.write(wav_data)
            wav_file.flush

            clip = NativeAudio::Clip.new(wav_file.path)
            source = NativeAudio::AudioSource.new(clip)
            @speech_audio_source = source

            source.play

            playback_started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
            # AudioSource#channel is cleared by a native callback. Do not rely on
            # that callback for timing: wait for the known clip duration instead.
            playback_deadline = playback_started + clip.duration.to_f + 0.1
            while !@shutting_down &&
                  Process.clock_gettime(Process::CLOCK_MONOTONIC) < playback_deadline
              sleep 0.01
            end
            source.stop if source.channel
          end
        rescue StandardError => error
          log_persistent_worker_error(error)
          reset_persistent_worker(io)
        ensure
          on_ready&.call if worker_started && !ready_notified
          @speech_audio_source = nil if @speech_audio_source.equal?(source)
          self.speaking = false
        end
      end

      worker_started ? :loading : nil
    end

    def execute_one_shot_say(command_args)
      pid = Process.spawn(
        *command_args,
        out: File::NULL,
        err: File::NULL,
        **process_group_options
      )
      active_process_groups[pid] = true

      Thread.new do
        begin
          Process.wait(pid)
        rescue Errno::ECHILD
          # The process group may already have been stopped during shutdown.
        ensure
          active_process_groups.delete(pid)
          self.speaking = false
        end
      end
    end

    def read_persistent_worker_line(io, max_bytes = MAX_PERSISTENT_RESPONSE_BYTES)
      line = io.gets(max_bytes + 1)
      raise IOError, 'Persistent speech worker response exceeded the size limit' if line && line.bytesize > max_bytes

      line
    end

    def read_persistent_response(io, first_line = nil, max_bytes = MAX_PERSISTENT_RESPONSE_BYTES)
      line = first_line
      total_bytes = line ? line.bytesize : 0
      raise IOError, 'Persistent speech worker response exceeded the size limit' if total_bytes > max_bytes

      loop do
        raise IOError, 'Persistent speech worker closed its output' unless line

        begin
          response = JSON.parse(line)
          return response if response.is_a?(Hash)
        rescue JSON::ParserError
          log = persistent_worker_log
          log.puts "Ignored non-JSON output from speech worker: #{line.strip}"
          log.flush
        end

        remaining_bytes = max_bytes - total_bytes
        line = read_persistent_worker_line(io, remaining_bytes)
        total_bytes += line.bytesize if line
      end
    end

    def persistent_worker_log
      @persistent_worker_log ||= Tempfile.new(['slovoklad-tts-worker-', '.log'], Dir.tmpdir).tap do |file|
        file.sync = true
        @persistent_worker_log_path = file.path
      end
    end

    def log_persistent_worker_error(error)
      log = persistent_worker_log
      log.puts
      log.puts "SlovoKlad persistent speech worker failed: #{error.class}: #{error.message}"
      log.puts error.backtrace if error.backtrace
      log.flush
    rescue StandardError
      nil
    end

    def reset_persistent_worker(io)
      pid = io.pid
      if @persistent_io.equal?(io)
        @persistent_io = nil
        @persistent_pid = nil
      end

      io.close unless io.closed?
      terminate_process_group(pid)
    rescue StandardError
      nil
    end

    def process_group_options
      Gem.win_platform? ? {} : { pgroup: true }
    end

    def terminate_process_group(pid)
      return unless pid

      if Gem.win_platform?
        Process.kill('KILL', pid)
      else
        Process.kill('TERM', -pid)
        sleep 0.2
        Process.kill('KILL', -pid)
      end
    rescue Errno::ESRCH, Errno::ECHILD
      nil
    end

    def process_queue
      return if @shutting_down || !@pending_speech

      args = @pending_speech
      @pending_speech = nil
      execute_say(args[:word], command: args[:command], voice: args[:voice], lang: args[:lang], on_loading: args[:on_loading], on_ready: args[:on_ready])
    end

    public

    def play(type, force: false)
      normalized_type = type.to_sym

      # Test completion and failure are essential feedback, just like the test-start
      # countdown. Individual answer sounds respect the user's sound preference.
      force ||= %i[finished failed].include?(normalized_type)

      unless force
        return if defined?(AppConfig) && AppConfig.settings.respond_to?(:sounds) && AppConfig.settings.sounds == false
        return if defined?(CliHandler) && CliHandler.options[:no_sounds] == true
      end


      filename =
        case normalized_type
        when :right then 'right.mp3'
        when :wrong then 'wrong.mp3'
        when :finished then 'finished.mp3'
        when :failed then 'failed.mp3'
        when :select then 'select.mp3'
        when :exclude then 'exclude.mp3'
        when :toggle then 'toggle.mp3'
        when :off then 'off.mp3'
        when :cycle then 'cycle.mp3'
        when :start then 'start.mp3'
        when :switch then 'switch.mp3'
        when :chime then 'chime.mp3'
        when :draw_card then 'draw_card.mp3'
        when :next then 'next.mp3'
        when :beep then 'mac_beep.mp3'
        end

      return unless filename

      path = File.expand_path("audio/#{filename}", Dir.pwd)
      return unless File.file?(path)
      return unless native_audio_available?

      clip = NativeAudio::Clip.new(path)
      source = NativeAudio::AudioSource.new(clip)

      source.play

      active_sources[normalized_type] = source

      clip
    rescue StandardError => e
      warn "Audio play error: #{e.class}: #{e.message}"
      nil
    end

    def stop(type)
      source = active_sources.delete(type.to_sym)
      return false unless source

      source.stop
      true
    rescue StandardError => e
      warn "Audio stop error: #{e.class}: #{e.message}"
      false
    end
  end
end
