require 'rbconfig'
require_relative '../../models/update_service'
require 'thread'
require_relative '../../lib/runtime_logger'

module UpdateHandler
  def start_manual_update_check
    return if @manual_update_thread&.alive?

    SlovoKladRuntimeLog.write('manual_update_check_requested')
    @manual_update_pending = true
    @manual_update_result = Queue.new
    @manual_update_thread = Thread.new do
      begin
        result = UpdateService.new.check
        SlovoKladRuntimeLog.write('manual_update_check_finished', status: result.status, version: result.version, error: result.error, behind: (result.behind if result.respond_to?(:behind)))
        @manual_update_result << result
      rescue StandardError => e
        SlovoKladRuntimeLog.write('manual_update_check_exception', class: e.class.name, message: e.message, backtrace: e.backtrace)
        @manual_update_result << UpdateService::Result.new(status: :error, error: e.message)
      end
    end

    @update_return_focus =
      if %i[tree table].include?(@menu_origin_focus)
        @menu_origin_focus
      elsif %i[tree table].include?(@cockpit_panel_anchor)
        @cockpit_panel_anchor
      elsif %i[tree table].include?(@last_focus)
        @last_focus
      elsif %i[tree table].include?(@active_focus)
        @active_focus
      else
        :tree
      end
    @command_mode_visible = true
    @statusbar_field.text = '' if @statusbar_field
    @statusbar_field.is_focused = false if @statusbar_field
    @active_focus = :command_mode
    @last_focus = :command_mode
    restore_command_mode_focus
    trigger_statusbar_message(AppConfig.settings.language_string(:statusbar_update_checking), type: :info, beep: false, expires: false)
  end

  def process_manual_update_check_result
    return unless @manual_update_result && !@manual_update_result.empty?

    result = @manual_update_result.pop(true)
    @manual_update_pending = false
    SlovoKladRuntimeLog.write('manual_update_result_processed', status: result.status, version: result.version, error: result.error)
    case result.status
    when :available
      @awaiting_update_confirmation = result
      message = AppConfig.settings.language_string(:statusbar_update_confirm).gsub('%{version}', update_prompt_version(result))
      trigger_statusbar_message(message, type: :info, beep: false, expires: false)
      @active_focus = :command_mode
      @command_mode_visible = true
      restore_command_mode_focus
    when :current
      finish_update_prompt
      trigger_statusbar_message(AppConfig.settings.language_string(:statusbar_update_none), type: :info, beep: false)
    when :not_configured
      finish_update_prompt
      trigger_statusbar_message(AppConfig.settings.language_string(:statusbar_update_not_configured), type: :warning, beep: false)
    else
      finish_update_prompt
      show_update_error(result.error)
    end
  rescue ThreadError
    nil
  end

  def handle_update_confirmation_key(key, modifiers = [])
    return nil unless @awaiting_update_confirmation

    return true unless Array(modifiers).empty?

    key_str = key.to_s.strip.downcase
    case key_str
    when 'y'
      handle_update_confirmation('y')
    when 'n', 'escape', 'esc', "\e"
      handle_update_confirmation('n')
    else
      @statusbar_field.text = '' if @statusbar_field
      @statusbar_field.cursor_index = 0 if @statusbar_field&.respond_to?(:cursor_index=)
      message = AppConfig.settings.language_string(:statusbar_update_confirm)
      version = update_prompt_version(@awaiting_update_confirmation)
      trigger_statusbar_message(message.gsub('%{version}', version), type: :warning, beep: false, expires: false)
      @active_focus = :command_mode
      restore_command_mode_focus
    end
    true
  end

  def handle_update_confirmation(answer)
    case answer
    when 'y'
      SlovoKladRuntimeLog.write('manual_update_confirmation', answer: 'yes')
      @awaiting_update_confirmation = nil
      @update_execution_pending = true
      @update_execution_result = Queue.new
      @update_execution_thread = Thread.new do
        begin
          update_result = UpdateService.new.update!
          SlovoKladRuntimeLog.write('update_execution_finished', status: update_result.status, version: update_result.version, error: update_result.error, executable_path: update_result.executable_path)
          @update_execution_result << update_result
        rescue StandardError => e
          SlovoKladRuntimeLog.write('update_execution_exception', class: e.class.name, message: e.message, backtrace: e.backtrace)
          @update_execution_result << UpdateService::Result.new(status: :error, error: e.message)
        end
      end
      trigger_statusbar_message(AppConfig.settings.language_string(:statusbar_update_installing), type: :info, beep: false, expires: false)
      @active_focus = :command_mode
      @command_mode_visible = true
      restore_command_mode_focus
      false
    when 'n'
      SlovoKladRuntimeLog.write('manual_update_confirmation', answer: 'no')
      @awaiting_update_confirmation = nil
      finish_update_prompt
      # Cancelling an update silently returns to the previous focus.
      true
    else
      @statusbar_field.text = '' if @statusbar_field
      @statusbar_field.cursor_index = 0 if @statusbar_field&.respond_to?(:cursor_index=)
      message = AppConfig.settings.language_string(:statusbar_update_confirm)
      version = @awaiting_update_confirmation.version
      trigger_statusbar_message(message.gsub('%{version}', "v#{version}"), type: :warning, beep: false, expires: false)
      @active_focus = :command_mode
      false
    end
  end

  def process_update_execution_result
    return unless @update_execution_result && !@update_execution_result.empty?

    result = @update_execution_result.pop(true)
    @update_execution_pending = false
    SlovoKladRuntimeLog.write('update_execution_result_processed', status: result.status, version: result.version, error: result.error)
    case result.status
    when :scheduled
      # Windows cannot replace the running executable; its helper waits for a clean exit.
      @quit_requested = true
    when :replaced
      # Leave the TUI cleanly before exec so the terminal state is restored.
      # The replacement may carry a different Tebako payload digest; discard
      # the shared legacy cache only after the TUI has fully shut down.
      @clear_tebako_cache_before_restart = true
      @restart_command = [result.executable_path, *original_application_arguments]
      @quit_requested = true
    when :updated
      # Restart with the original CLI arguments and inherited environment after TUI cleanup.
      app_path = File.join(UpdateService::APP_ROOT, 'app.rb')
      @restart_command = [RbConfig.ruby, app_path, *original_application_arguments]
      @quit_requested = true
    when :current
      finish_update_prompt
      trigger_statusbar_message(AppConfig.settings.language_string(:statusbar_update_none), type: :info, beep: false)
    else
      finish_update_prompt
      show_update_error(result.error || AppConfig.settings.language_string(:statusbar_update_not_configured))
    end
  rescue ThreadError
    nil
  rescue SystemCallError => e
    finish_update_prompt
    show_update_error(e.message)
  end

  private

  def finish_update_prompt
    @command_mode_visible = false
    @statusbar_field.text = '' if @statusbar_field
    @statusbar_field.is_focused = false if @statusbar_field
    @statusbar_field.cursor_index = 0 if @statusbar_field&.respond_to?(:cursor_index=)
    @active_focus = @update_return_focus || @menu_origin_focus || @last_focus
    @active_focus = :tree unless %i[tree table].include?(@active_focus)
    @last_focus = @active_focus
    @update_return_focus = nil
    @status_message = nil
    @status_message_expires_at = nil
  end

  def clear_tebako_cache_before_restart!
    configured_home = ENV['TEBAKO_HOME'].to_s.strip
    cache_path = configured_home.empty? ? File.join(Dir.home, '.tebako') : File.expand_path(configured_home)

    SlovoKladRuntimeLog.write('restart_tebako_cache_clear_start', path: cache_path)
    FileUtils.rm_rf(cache_path)
    raise "Tebako cache still exists after cleanup: #{cache_path}" if File.exist?(cache_path)

    SlovoKladRuntimeLog.write('restart_tebako_cache_cleared', path: cache_path)
    cache_path
  end

  def original_application_arguments
    defined?(APP_ORIGINAL_ARGV) ? APP_ORIGINAL_ARGV : ARGV
  end

  def update_prompt_version(result)
    version = "v#{result.version.to_s.sub(/\Av/i, '')}"
    behind = result.behind if result.respond_to?(:behind)
    version += " (#{behind} commits)" if behind.to_i.positive?
    version
  end

  def show_update_error(error)
    message = AppConfig.settings.language_string(:statusbar_update_error).gsub('%{error}', error.to_s.gsub('%', '%%'))
    trigger_statusbar_message(message, type: :error, beep: true)
  end
end
