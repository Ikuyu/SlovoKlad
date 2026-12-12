module SpeechHandler
  def speak_term(term, context_receiver = self, lang: nil)
    return if term.to_s.strip.empty?

    settings = AppConfig.settings
    opts = CliHandler.options
    speech_command = opts[:speech_command]
    speech_language = lang || opts[:speech_lang]

    # The managed Silero worker contains a Russian-only model. Do not launch it
    # for another verb-table language: it cannot produce reliable speech there.
    if !lang.nil? && speech_command.to_s.include?('silero_tts_worker.py') &&
       !speech_language.to_s.downcase.start_with?('ru')
      message = format(
        settings.language_string(:statusbar_speech_language_not_supported),
        language: speech_language.to_s
      )
      context_receiver.trigger_statusbar_message(
        "#{message}!",
        type: :warn,
        beep: true,
        expires: true
      )
      return
    end

    begin
      loading_text = "#{settings.language_string(:statusbar_speech_engine_loading)}!"
      loading_message = "[i] #{loading_text}"

      SoundManager.say(
        term.to_s,
        command: speech_command,
        voice: opts[:speech_voice],
        lang: speech_language,
        on_loading: lambda {
          context_receiver.trigger_statusbar_message(
            loading_text,
            type: :info,
            beep: false,
            expires: false
          )
        },
        on_ready: lambda {
          context_receiver.clear_statusbar_message(loading_message)
        }
      )
    rescue ArgumentError => e
      msg_key = case e.message
                when 'speech_not_configured' then :statusbar_speech_command_not_configured
                when 'speech_missing_placeholders' then :statusbar_speech_command_missing_placeholders
                when 'speech_text_too_long' then :statusbar_speech_text_too_long
                else :statusbar_speech_command_invalid
                end

      context_receiver.trigger_statusbar_message(
        "#{settings.language_string(msg_key)}!",
        type: e.message == 'speech_not_configured' ? :info : :error,
        beep: true,
        expires: true
      )
    rescue Errno::ENOENT => e
      context_receiver.trigger_statusbar_message(
        "#{settings.language_string(:statusbar_speech_command_not_found)}: #{e.message}",
        type: :warn,
        beep: true,
        expires: true
      )
    end
  end
end
