require 'fileutils'
require 'time'

# Writes diagnostics to a user-owned state file; never writes to the TUI terminal.
module SlovoKladRuntimeLog
  LOG_PATH = File.join(
    ENV['XDG_STATE_HOME'].to_s.empty? ? File.join(Dir.home, '.local', 'state') : ENV['XDG_STATE_HOME'],
    'slovoklad',
    'runtime.log'
  ).freeze

  def self.write(event, details = nil)
    FileUtils.mkdir_p(File.dirname(LOG_PATH))
    line = "#{Time.now.utc.iso8601(3)} pid=#{Process.pid} #{event}"
    line += " #{details.inspect}" unless details.nil?

    File.open(LOG_PATH, 'a') do |file|
      file.flock(File::LOCK_EX)
      file.puts(line)
      file.flush
    ensure
      file.flock(File::LOCK_UN) rescue nil
    end
  rescue StandardError
    # Logging must never interrupt the application or write into its terminal UI.
    nil
  end
end
