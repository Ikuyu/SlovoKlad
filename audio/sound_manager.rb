# https://soundinator.net

require 'native_audio'
require 'shellwords'
require 'json'
require 'base64'
require 'tempfile'
require 'time'

module SoundManager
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

    def say(word, command:, voice: nil, lang: nil)
      raise ArgumentError, 'speech_not_configured' if command.to_s.empty?
      return if @shutting_down

      # Als we al aan het spreken zijn, slaan we dit woord op in de wachtrij.
      # Druk je twee keer snel, dan wordt de 'pending' netjes overschreven naar het nieuwste woord.
      if speaking?
        @pending_speech = { word: word, command: command, voice: voice, lang: lang }
        return
      end

      execute_say(word, command: command, voice: voice, lang: lang)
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

      @speaking = false
      true
    rescue StandardError
      false
    end

    private

    def execute_say(word, command:, voice: nil, lang: nil)
      raise ArgumentError, 'speech_not_configured' if command.to_s.empty?
      raise ArgumentError, 'speech_not_configured' if @shutting_down

      persistent = command.start_with?('persistent:')
      command_body = persistent ? command.delete_prefix('persistent:').strip : command
      raise ArgumentError, 'speech_command_invalid' if command_body.empty?

      template_args = Shellwords.split(command_body)

      unless persistent
        if command.include?('say') || command.include?('espeak')
          unless template_args.include?('{text}') && template_args.include?('{voice}')
            raise ArgumentError, 'speech_missing_placeholders'
          end
          raise ArgumentError, 'speech_not_configured' if voice.to_s.empty?
        elsif !template_args.include?('{text}')
          raise ArgumentError, 'speech_missing_placeholders'
        end
      end

      final_command = command_body.dup
      final_command.gsub!('{text}', normalize_word(word, lang: lang)) unless persistent
      final_command.gsub!('{voice}', voice.to_s) if voice
      final_command.gsub!('{lang}', lang.to_s) if lang

      self.speaking = true

      if persistent
        execute_persistent_say(final_command, normalize_word(word, lang: lang))
      else
        execute_one_shot_say(final_command)
      end

      nil
    rescue Errno::ENOENT => e
      self.speaking = false
      raise Errno::ENOENT, e.message
    rescue ArgumentError => e
      self.speaking = false
      raise ArgumentError, e.message.include?('speech_') ? e.message : 'speech_command_invalid'
    end

    def log_speech_timing(event, started_at: nil, **details)
      record = {
        timestamp: Time.now.utc.iso8601(3),
        event: event
      }
      record[:elapsed_seconds] = (Process.clock_gettime(Process::CLOCK_MONOTONIC) - started_at).round(3) if started_at
      record.merge!(details)

      log_path = ENV.fetch('SLOVOKLAD_TTS_LOG', '/tmp/slovoklad-silero-timing.log')
      File.open(log_path, 'a') { |file| file.puts(JSON.generate(record)) }
    rescue StandardError
      nil
    end

    # Persistent workers read one JSON object per line and return synthesized WAV
    # data as base64. Ruby handles playback through the native_audio backend.
    def execute_persistent_say(command, normalized_word)
      io = @persistent_io
      unless io && !io.closed?
        io = IO.popen(['bash', '-c', command], 'r+', pgroup: true, err: File::NULL)
        raise Errno::ENOENT, 'Could not start persistent speech command' unless io

        io.sync = true
        @persistent_io = io
        @persistent_pid = io.pid
      end

      @persistent_thread = Thread.new do
        source = nil
        request_started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
        begin
          io.puts(JSON.generate(text: normalized_word))
          response = io.gets
          log_speech_timing('ruby_worker_response_received', started_at: request_started,
                            response_bytes: response&.bytesize)
          raise IOError, 'Persistent speech worker closed its output' unless response

          acknowledgement = JSON.parse(response)
          raise IOError, 'Persistent speech worker reported an error' unless acknowledgement['ok'] == true

          decode_started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
          wav_data = Base64.strict_decode64(acknowledgement.fetch('audio_wav_base64'))
          log_speech_timing('ruby_wav_decoded', started_at: decode_started, wav_bytes: wav_data.bytesize)

          Tempfile.create(['slovoklad-speech-', '.wav']) do |wav_file|
            wav_file.binmode
            wav_file.write(wav_data)
            wav_file.flush
            log_speech_timing('ruby_tempfile_written', started_at: decode_started)

            clip_started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
            clip = NativeAudio::Clip.new(wav_file.path)
            log_speech_timing('ruby_clip_created', started_at: clip_started,
                              clip_duration: (clip.duration.to_f rescue nil))
            source = NativeAudio::AudioSource.new(clip)
            @speech_audio_source = source

            play_started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
            source.play
            log_speech_timing('ruby_source_play_returned', started_at: play_started,
                              channel_active: !source.channel.nil?)

            playback_started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
            # AudioSource#channel is cleared by a native callback. Do not rely on
            # that callback for timing: wait for the known clip duration instead.
            playback_deadline = playback_started + clip.duration.to_f + 0.1
            while !@shutting_down &&
                  Process.clock_gettime(Process::CLOCK_MONOTONIC) < playback_deadline
              sleep 0.01
            end
            log_speech_timing('ruby_playback_wait_finished', started_at: playback_started,
                              channel_active: !source.channel.nil?)
            source.stop if source.channel
          end
        rescue StandardError => error
          log_speech_timing('ruby_playback_error', started_at: request_started,
                            error: "#{error.class}: #{error.message}")
          reset_persistent_worker(io)
        ensure
          @speech_audio_source = nil if @speech_audio_source.equal?(source)
          self.speaking = false
        end
      end
    end

    def execute_one_shot_say(command)
      pid = Process.spawn(
        'bash', '-c', command,
        out: File::NULL,
        err: File::NULL,
        pgroup: true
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

    def terminate_process_group(pid)
      return unless pid

      Process.kill('TERM', -pid)
      sleep 0.2
      Process.kill('KILL', -pid)
    rescue Errno::ESRCH, Errno::ECHILD
      nil
    end

    def process_queue
      return if @shutting_down || !@pending_speech

      args = @pending_speech
      @pending_speech = nil
      execute_say(args[:word], command: args[:command], voice: args[:voice], lang: args[:lang])
    end

    public

    def play(type)
      return if defined?(AppConfig) && AppConfig.settings.respond_to?(:sounds) && AppConfig.settings.sounds == false
      return if defined?(CliHandler) && CliHandler.options[:no_sounds] == true

      normalized_type = type.to_sym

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
        end

      return unless filename

      path = File.expand_path("audio/#{filename}", Dir.pwd)
      return unless File.file?(path)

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
