require 'json'
require 'net/http'
require 'uri'
require 'rubygems/version'
require 'thread'

module NotificationHandler
  def trigger_system_beep
    return if defined?(AppConfig) && AppConfig.settings.respond_to?(:sounds) && AppConfig.settings.sounds == false
    return if defined?(CliHandler) && CliHandler.options[:no_sounds] == true

    # 1. Start de hoorbare BEEP/Bell asynchroon op de achtergrond
    if RUBY_PLATFORM =~ /darwin/
      # macOS: Native AppleScript beep (omzeilt terminal-beperkingen)
      system("osascript -e 'beep 1' &")
    elsif RUBY_PLATFORM =~ /mswin|mingw|cygwin/
      # Windows: PowerShell inline .NET console frequency beep (werkt ALTIJD)
      system('powershell -Command "[Console]::Beep(800, 150)" &')
    else
      # Linux / Unix: Fallback naar aplay, paplay, of spd-say indien beschikbaar
      begin
        system("spd-say 'beep' &")
      rescue StandardError
        nil
      end
      print "\a"
      $stdout.flush
    end
  end

  def trigger_statusbar_message(msg, type: :error, beep: nil, expires: true)
    # Beep by default only for warnings and errors; informational feedback stays silent.
    beep = %i[warning warn error].include?(type.to_s.downcase.to_sym) if beep.nil?

    if beep && !@cli_no_sounds_override && defined?(AppConfig) && AppConfig.settings.respond_to?(:sounds) && AppConfig.settings.sounds == true
      trigger_system_beep
    end

    msg_type = case type.to_s.downcase.to_sym
               when :info
                 'i'  # Resulteert in [i]
               when :warning
                 '!'  # Resulteert in [!]
               when :error
                 'x'  # Resulteert in [x]
               else
                 '!'  # Veilige fallback
               end

    msg_str = format(
      msg,
      app_name: @app_name
    )

    @status_message = "[#{msg_type}] #{msg_str}"

    @status_message_expires_at = if expires
                                   Process.clock_gettime(Process::CLOCK_MONOTONIC) + 3.5
                                 else
                                   nil
                                 end

    #     begin
    #       if RUBY_PLATFORM =~ /darwin/
    #         # --- MACOS (AppleScript Notificatie) ---
    #         system("osascript -e 'display notification \"#{msg_str}\" with title \"#{msg_notify}\"' &")
    #
    #       elsif RUBY_PLATFORM =~ /linux/ || RUBY_PLATFORM =~ /freebsd/
    #         # --- LINUX (Universal libnotify / notify-send) ---
    #         system("notify-send \"#{msg_notify}\" \"#{msg_str}\" -i dialog-error &")
    #
    #       elsif RUBY_PLATFORM =~ /mswin|mingw|cygwin/
    #         # --- WINDOWS (Native PowerShell Toast Notification) ---
    #         ps_command = "[void] [System.Reflection.Assembly]::LoadWithPartialName('System.Windows.Forms'); " \
    #                      '$objNotifyIcon = New-Object System.Windows.Forms.NotifyIcon; ' \
    #                      '$objNotifyIcon.Icon = [System.Drawing.SystemIcons]::Error; ' \
    #                      "$objNotifyIcon.BalloonTipIcon = 'Error'; " \
    #                      "$objNotifyIcon.BalloonTipTitle = '#{msg_notify}'; " \
    #                      "$objNotifyIcon.BalloonTipText = '#{msg_str}'; " \
    #                      '$objNotifyIcon.Visible = $True; ' \
    #                      '$objNotifyIcon.ShowBalloonTip(5000)'
    #
    #         system("start /b powershell -Command \"#{ps_command}\"")
    #       end
    #     rescue StandardError
    #       nil
    #     end

    # Herteken de interface direct schoon
    @tree.refresh_nodes if @tree.respond_to?(:refresh_nodes)
  end

  def clear_statusbar_message(expected_message)
    return false unless @status_message == expected_message

    @status_message = nil
    @status_message_expires_at = nil
    true
  end

  # Once the renderer has shown the message, the next keypress clears it immediately
  # instead of waiting for the timer.
  def active_statusbar_message
    return nil if @status_message.nil?

    if @status_message_expires_at && Process.clock_gettime(Process::CLOCK_MONOTONIC) >= @status_message_expires_at
      @status_message = nil
      @status_message_expires_at = nil
      return nil
    end

    @status_message
  end
  # Check the latest stable GitHub release without delaying the TUI.
  def start_update_check
    return if @update_check_thread

    @update_check_result = Queue.new
    @update_check_thread = Thread.new do
      @update_check_result << fetch_latest_release
    end
  end

  def fetch_latest_release
    uri = URI('https://api.github.com/repos/Ikuyu/SlovoKlad/releases/latest')
    request = Net::HTTP::Get.new(uri)
    request['Accept'] = 'application/vnd.github+json'
    request['User-Agent'] = 'SlovoKlad'

    response = Net::HTTP.start(
      uri.host,
      uri.port,
      use_ssl: true,
      open_timeout: 2,
      read_timeout: 2
    ) { |http| http.request(request) }

    return unless response.is_a?(Net::HTTPSuccess)

    release = JSON.parse(response.body)
    latest_version = release['tag_name'].to_s.sub(/\Av/i, '')
    return if latest_version.empty?

    current = Gem::Version.new(@app_version.to_s.sub(/\Av/i, ''))
    latest = Gem::Version.new(latest_version)
    return unless latest > current

    "v#{latest_version}"
  rescue StandardError
    # Update checks must never interfere with normal application startup.
    nil
  end

  def process_update_check_result
    # Keep the independent startup notice from overwriting an explicit update flow.
    return if @manual_update_pending || @awaiting_update_confirmation || @update_execution_pending
    return unless @update_check_result && !@update_check_result.empty?

    latest_version = @update_check_result.pop(true)
    return unless latest_version

    message = AppConfig.settings
                       .language_string(:statusbar_update_available)
                       .gsub('%{version}', latest_version)

    trigger_statusbar_message(message, type: :info, beep: false)
  rescue ThreadError
    nil
  end

end
