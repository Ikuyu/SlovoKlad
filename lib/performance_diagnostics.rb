# Optional timing diagnostics for packaged TUI performance investigations.
#
# Enable for one run with:
#   SLOVOKLAD_PERF_DIAGNOSTICS=1 ./dist/linux/SlovoKlad
#
# Slow operations are appended as JSON Lines to:
#   ~/.local/share/slovoklad/performance.log
# or $XDG_DATA_HOME/slovoklad/performance.log.
#
# The instrumentation is completely inactive unless the environment variable
# is explicitly enabled.

module SlovoKladPerformanceDiagnostics
  ENABLED = ENV['SLOVOKLAD_PERF_DIAGNOSTICS'] == '1'

  if ENABLED
    require 'json'
    require 'fileutils'
    require 'time'
  end
  MAX_LOG_BYTES = 5 * 1024 * 1024
  LOG_PATH = ENV['SLOVOKLAD_PERF_LOG'].to_s.empty? ?
    File.join(ENV.fetch('XDG_DATA_HOME', File.join(Dir.home, '.local', 'share')),
              'slovoklad', 'performance.log') :
    File.expand_path(ENV['SLOVOKLAD_PERF_LOG'])

  BASE_METHODS = %i[
    render_application
    render_application_frame
    draw_main_interface
    draw_bottom_region
    draw_top_region
    draw_middle_left_region
    draw_middle_right_region
    render_normal_mode
    render_study_mode
    render_study_content
    poll_application_event
    process_application_event
    finalize_mouse_panel_switch
    handle_mouse_hover
    handle_mouse_menu_move,
    build_bottom_block,
    bottom_status_context,
    os_keyboard_layout,
    refresh_keyboard_layout
  ].freeze

  @mutex = Mutex.new

  class << self
    def install!(app_class)
      return unless ENABLED

      methods = (
        BASE_METHODS +
        app_class.instance_methods(true).grep(/\A(?:render_|draw_|handle_mouse_)/) +
        app_class.private_instance_methods(true).grep(/\A(?:render_|draw_|handle_mouse_)/)
      ).uniq

      wrappers = Module.new

      methods.each do |method_name|
        next unless app_class.method_defined?(method_name) ||
                    app_class.private_method_defined?(method_name)

        original_is_private = app_class.private_method_defined?(method_name)
        wrapped_name = method_name

        wrappers.define_method(wrapped_name) do |*args, **kwargs, &block|
          wall_started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
          cpu_started = SlovoKladPerformanceDiagnostics.process_cpu_time
          gc_before = GC.stat
          if wrapped_name == :process_application_event
            @slovoklad_perf_current_event = SlovoKladPerformanceDiagnostics.describe_event(args.first)
          end

          error = nil
          begin
            super(*args, **kwargs, &block)
          rescue Exception => exception
            error = exception
            raise
          ensure
            wall_ms = (Process.clock_gettime(Process::CLOCK_MONOTONIC) - wall_started) * 1000.0
            cpu_ms = cpu_started && SlovoKladPerformanceDiagnostics.process_cpu_time ? (SlovoKladPerformanceDiagnostics.process_cpu_time - cpu_started) * 1000.0 : nil
            gc_after = GC.stat
            SlovoKladPerformanceDiagnostics.record(
              self,
              wrapped_name,
              wall_ms,
              cpu_ms,
              gc_before,
              gc_after,
              error
            )
            @slovoklad_perf_current_event = nil if wrapped_name == :process_application_event
          end
        end

        wrappers.send(:private, wrapped_name) if original_is_private
      end

      app_class.prepend(wrappers)
      instrument_frame_methods!
      record_startup
    rescue StandardError => error
      warn "SlovoKlad performance diagnostics could not start: #{error.message}"
    end

    def instrument_frame_methods!
      frame_class = RatatuiRuby::Frame
      wrappers = Module.new

      %i[render_widget render_stateful_widget].each do |method_name|
        wrappers.define_method(method_name) do |*args, **kwargs, &block|
          wall_started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
          cpu_started = SlovoKladPerformanceDiagnostics.process_cpu_time
          gc_before = GC.stat
          error = nil

          begin
            super(*args, **kwargs, &block)
          rescue Exception => exception
            error = exception
            raise
          ensure
            wall_ms = (Process.clock_gettime(Process::CLOCK_MONOTONIC) - wall_started) * 1000.0
            cpu_now = SlovoKladPerformanceDiagnostics.process_cpu_time
            cpu_ms = cpu_started && cpu_now ? (cpu_now - cpu_started) * 1000.0 : nil
            gc_after = GC.stat
            SlovoKladPerformanceDiagnostics.record(
              self, method_name, wall_ms, cpu_ms, gc_before, gc_after, error
            )
          end
        end
      end

      frame_class.prepend(wrappers)
    end

    def process_cpu_time
      Process.clock_gettime(Process::CLOCK_PROCESS_CPUTIME_ID)
    rescue StandardError
      nil
    end

    def describe_event(event)
      return nil if event.nil?

      if event.is_a?(Hash)
        event.slice(:type, :kind, :button, :x, :y).transform_keys(&:to_s)
      else
        event.to_s[0, 180]
      end
    rescue StandardError
      event.class.name
    end

    def threshold_ms(method_name)
      return 500.0 if method_name == :poll_application_event
      return 2.0 if method_name == :process_application_event
      return 3.0 if method_name.to_s.start_with?('handle_mouse_')
      return 12.0 if method_name.to_s.start_with?('render_', 'draw_')

      10.0
    end

    def record(instance, method_name, wall_ms, cpu_ms, gc_before, gc_after, error)
      return if wall_ms < threshold_ms(method_name)

      payload = {
        timestamp: Time.now.utc.iso8601(3),
        method: method_name,
        wall_ms: wall_ms.round(2),
        cpu_ms: cpu_ms&.round(2),
        focus: safe_instance_value(instance, :@active_focus),
        study_mode: safe_instance_value(instance, :@current_study_mode),
        event: safe_instance_value(instance, :@slovoklad_perf_current_event),
        allocated_objects: gc_after[:total_allocated_objects].to_i - gc_before[:total_allocated_objects].to_i,
        minor_gc: gc_after[:minor_gc_count].to_i - gc_before[:minor_gc_count].to_i,
        major_gc: gc_after[:major_gc_count].to_i - gc_before[:major_gc_count].to_i
      }
      payload[:error] = "#{error.class}: #{error.message}" if error
      append(payload)
    rescue StandardError
      # Diagnostics must never interrupt or change normal application behavior.
      nil
    end

    def safe_instance_value(instance, variable)
      instance.instance_variable_get(variable)
    rescue StandardError
      nil
    end

    def record_startup
      terminal_size = begin
        $stdout.winsize if $stdout.respond_to?(:winsize) && $stdout.tty?
      rescue StandardError
        nil
      end

      append({
        record_type: 'startup',
        timestamp: Time.now.utc.iso8601(3),
        ruby: RUBY_VERSION,
        ruby_platform: RUBY_PLATFORM,
        ratatui_ruby: Gem.loaded_specs['ratatui_ruby']&.version&.to_s,
        executable: $PROGRAM_NAME,
        cwd: Dir.pwd,
        term: ENV['TERM'],
        term_program: ENV['TERM_PROGRAM'],
        stdout_tty: $stdout.tty?,
        stdin_tty: $stdin.tty?,
        terminal_size: terminal_size,
        pid: Process.pid
      })
    end

    def append(payload)
      @mutex.synchronize do
        FileUtils.mkdir_p(File.dirname(LOG_PATH))
        if File.exist?(LOG_PATH) && File.size(LOG_PATH) >= MAX_LOG_BYTES
          previous = "#{LOG_PATH}.1"
          File.delete(previous) if File.exist?(previous)
          File.rename(LOG_PATH, previous)
        end
        File.open(LOG_PATH, 'a') do |file|
          file.write(JSON.generate(payload))
          file.write("\n")
          file.flush
        end
      end
    rescue StandardError
      nil
    end
  end
end
