# frozen_string_literal: true

require 'base64'
require 'digest'
require 'fileutils'
require 'json'
require 'net/http'
require 'open3'
require 'tmpdir'
require 'time'
require 'uri'

# Finds a representative Wikimedia Commons image for a term and displays it
# with the Kitty graphics protocol supported by Ghostty and iTerm2. Network
# work is performed off the TUI thread; PNGs are cached between sessions.
class TerminalImageRenderer
  API_ENDPOINT = 'https://commons.wikimedia.org/w/api.php'
  USER_AGENT = 'SlovoKlad/1.0 (https://github.com/Ikuyu/SlovoKlad)'
  ALLOWED_IMAGE_HOSTS = %w[upload.wikimedia.org thumb.wikimedia.org].freeze

  def initialize(cache_dir: File.join(Dir.home, '.cache', 'slovoklad', 'term_images'))
    @cache_dir = cache_dir
    @mutex = Mutex.new
    @requests = {}
    @images = {}
    @failed_at = {}
  end

  # Starts at most one background lookup per term. Returns the decoded image
  # when ready, otherwise nil while the lookup/download is in progress.
  def image_for(term)
    key = term.to_s.strip
    return nil if key.empty?

    cached, cooling_down = @mutex.synchronize do
      [@images[key], @failed_at[key] && (Time.now - @failed_at[key]) < 300]
    end
    if cached
      log_event(key, 'memory_cache_hit')
      return cached
    end
    if cooling_down
      log_event(key, 'cooldown_active')
      return nil
    end

    @mutex.synchronize do
      unless @requests.key?(key)
        @requests[key] = true
        log_event(key, 'lookup_started')
        Thread.new do
          begin
            image = load_or_fetch(key)
            @mutex.synchronize do
              if image
                @images[key] = image
                @images.shift while @images.length > 4
                @failed_at.delete(key)
                log_event(key, "image_ready title=#{image[:title].inspect} dimensions=#{image[:pixels].first.length}x#{image[:pixels].length}")
              else
                @failed_at[key] = Time.now
                log_event(key, 'lookup_finished_without_image')
              end
            end
          rescue StandardError => error
            # Keep failures diagnosable without interrupting the quiz or test.
            log_failure(key, error)
            @mutex.synchronize { @failed_at[key] = Time.now }
          ensure
            @mutex.synchronize { @requests.delete(key) }
          end
        end
      end
    end
    nil
  end

  # Returns the visible state for a term so callers can show feedback
  # instead of leaving an unexplained blank area.
  def status_for(term)
    key = term.to_s.strip
    return :missing if key.empty?

    @mutex.synchronize do
      return :ready if @images.key?(key)
      return :loading if @requests.key?(key)

      :missing
    end
  end

  # Draws a compact, dimmed frame while an image is loading or unavailable.
  def render_placeholder(frame, tui, rect, status)
    return false unless rect.width.to_i >= 3 && rect.height.to_i >= 3

    width = rect.width.to_i
    height = rect.height.to_i
    glyph = status == :loading ? "⌛\\uFE0E" : '∅'
    inner_width = width - 2
    rows = []
    rows << "┌#{'─' * inner_width}┐"
    (height - 2).times do |index|
      content = index == (height - 2) / 2 ? glyph : ''
      content_width = content.start_with?('⌛') ? 1 : content.length
      left = (inner_width - content_width) / 2
      right = inner_width - content_width - left
      rows << "│#{' ' * left}#{content}#{' ' * right}│"
    end
    rows << "└#{'─' * inner_width}┘"

    frame.render_widget(
      tui.paragraph(
        text: rows.join("\\n"),
        style: {
          fg: AppConfig.settings.theme_item(:window_border),
          bg: AppConfig.settings.theme_item(:background)
        }
      ),
      rect
    )
    true
  rescue StandardError
    false
  end

  # Only enable terminal graphics in the two terminal emulators used by the app.
  def graphics_supported?
    program = ENV['TERM_PROGRAM'].to_s.downcase
    program == 'ghostty' || program.include?('iterm') ||
      ENV.key?('ITERM_SESSION_ID') || ENV.key?('GHOSTTY_RESOURCES_DIR')
  end

  # Builds a placement request during the Ratatui draw pass. The actual escape
  # sequence is sent only after Ratatui has flushed the frame.
  def terminal_request(image, rect)
    return nil unless graphics_supported? && image && File.file?(image[:path])

    {
      path: image[:path],
      x: rect.x.to_i,
      y: rect.y.to_i,
      width: rect.width.to_i,
      height: rect.height.to_i
    }
  end

  # Place a PNG using native terminal pixels, not character-cell approximations.
  def display_terminal_image(request)
    return false unless request && graphics_supported?

    key = request.values_at(:path, :x, :y, :width, :height)
    return true if @visible_image_key == key

    clear_terminal_image
    encoded_path = Base64.strict_encode64(request.fetch(:path))
    sequence = +"\\e[#{request.fetch(:y) + 1};#{request.fetch(:x) + 1}H"
    sequence << "\\e_Ga=T,t=f,f=100,c=#{request.fetch(:width)},r=#{request.fetch(:height)},C=1,q=2;#{encoded_path}\\e\\\\"
    $stdout.write(sequence)
    $stdout.flush
    @visible_image_key = key
    log_event('terminal-image', "kitty_image_placed x=#{request[:x]} y=#{request[:y]} width=#{request[:width]} height=#{request[:height]}")
    true
  rescue StandardError => error
    log_failure('terminal-image', error)
    false
  end

  # Remove our previous overlay when the user leaves an image-enabled view.
  def clear_terminal_image
    return false unless @visible_image_key

    $stdout.write("\\e_Ga=d,d=a\\e\\\\")
    $stdout.flush
    @visible_image_key = nil
    true
  rescue StandardError => error
    log_failure('terminal-image', error)
    false
  end

  private

  def load_or_fetch(term)
    FileUtils.mkdir_p(@cache_dir)
    key = Digest::SHA256.hexdigest(term.downcase)
    png_path = File.join(@cache_dir, "#{key}.png")
    title_path = File.join(@cache_dir, "#{key}.json")

    unless File.file?(png_path) && File.file?(title_path)
      log_event(term, 'cache_miss_searching_commons')
      title, image_url = search_commons(term)
      return nil unless image_url

      download_and_convert(image_url, png_path, term)
      File.write(title_path, JSON.generate(title: title, term: term))
    end

    log_event(term, "png_ready bytes=#{File.size(png_path)}")
    { title: JSON.parse(File.read(title_path)).fetch('title', term), path: png_path }
  rescue StandardError => error
    log_failure(term, error)
    [png_path, title_path].each { |path| File.delete(path) if path && File.file?(path) }
    nil
  end

  def search_commons(term)
    search_uri = URI(API_ENDPOINT)
    search_uri.query = URI.encode_www_form(
      action: 'query',
      generator: 'search',
      gsrsearch: term,
      gsrnamespace: '6',
      gsrlimit: '8',
      format: 'json'
    )
    log_event(term, "commons_request url=#{search_uri.host} query=#{search_uri.query}")
    search_response = http_get(search_uri)
    search_data = JSON.parse(search_response.body)
    pages = search_data.dig('query', 'pages') || {}
    log_event(term, "commons_response http=#{search_response.code} pages=#{pages.length}")
    return [nil, nil] if pages.empty?

    # Fetch image metadata in a separate request. Combining generator=search
    # and prop=imageinfo can return search pages without usable imageinfo on
    # some Commons responses.
    info_uri = URI(API_ENDPOINT)
    info_uri.query = URI.encode_www_form(
      action: 'query',
      prop: 'imageinfo',
      pageids: pages.keys.join('|'),
      iiprop: 'url',
      iiurlwidth: '768',
      format: 'json'
    )
    info_response = http_get(info_uri)
    info_pages = JSON.parse(info_response.body).dig('query', 'pages') || {}
    log_event(term, "commons_imageinfo_response http=#{info_response.code} pages=#{info_pages.length}")
    info_pages.each_value do |candidate|
      info = candidate.dig('imageinfo', 0)
      image_url = info && (info['thumburl'] || info['url'])
      image_uri = begin
        URI(image_url) if image_url
      rescue URI::InvalidURIError
        nil
      end
      host = image_uri&.host
      log_event(term, "commons_candidate title=#{candidate['title'].inspect} imageinfo=#{!info.nil?} host=#{host.inspect}")
      next unless allowed_image_uri?(image_uri)

      log_event(term, "commons_match title=#{candidate.fetch('title').inspect} image_host=#{host}")
      return [candidate.fetch('title'), image_url]
    end

    log_failure(term, 'Wikimedia Commons search returned pages but no usable image URLs')
    [nil, nil]
  end

  def download_and_convert(image_url, png_path, term)
    uri = URI(image_url)
    raise 'Unexpected image host' unless allowed_image_uri?(uri)

    log_event(term, "image_download_started host=#{uri.host}")
    response = http_get(uri)
    log_event(term, "image_downloaded http=#{response.code} bytes=#{response.body.bytesize} content_type=#{response['content-type'].inspect}")
    Dir.mktmpdir('slovoklad-image') do |directory|
      extension = File.extname(uri.path)
      extension = '.img' if extension.empty?
      source_path = File.join(directory, "source-image#{extension}")
      File.binwrite(source_path, response.body)
      output_path = File.join(directory, 'image.png')

      if RUBY_PLATFORM.include?('darwin')
        _stdout, stderr, status = Open3.capture3('sips', '-s', 'format', 'png', source_path, '--out', output_path)
        raise "Image conversion failed: #{stderr}" unless status.success?
      elsif system('magick', '-version', out: File::NULL, err: File::NULL)
        _stdout, stderr, status = Open3.capture3('magick', source_path, 'PNG:' + output_path)
        raise "Image conversion failed: #{stderr}" unless status.success?
      else
        raise 'No supported image converter is installed'
      end

      raise 'Image converter produced no output file' unless File.file?(output_path) && File.size?(output_path)

      FileUtils.mv(output_path, png_path)
      log_event(term, "image_converted_to_png bytes=#{File.size(png_path)}")
    end
  end

  def allowed_image_uri?(uri)
    uri && uri.scheme == 'https' && ALLOWED_IMAGE_HOSTS.include?(uri.host)
  end

  def http_get(uri)
    request = Net::HTTP::Get.new(uri)
    request['User-Agent'] = USER_AGENT
    request['Accept'] = 'image/*, application/json'
    response = Net::HTTP.start(uri.host, uri.port, use_ssl: true,
                               open_timeout: 4, read_timeout: 7) do |http|
      http.request(request)
    end
    raise "HTTP #{response.code}" unless response.is_a?(Net::HTTPSuccess)

    response
  end

  # Reads uncompressed 24-bit or 32-bit Windows BMP files and returns
  # top-to-bottom RGB pixel rows.
  def read_bmp(path)
    bytes = File.binread(path)
    raise 'Invalid BMP' unless bytes.start_with?('BM')

    pixel_offset = bytes[10, 4].unpack1('V')
    header_size = bytes[14, 4].unpack1('V')
    raise 'Unsupported BMP header' if header_size < 40

    width, signed_height = bytes[18, 8].unpack('V l<')
    bits = bytes[28, 2].unpack1('v')
    compression = bytes[30, 4].unpack1('V')
    supported_rgb = compression.zero? && [24, 32].include?(bits)
    standard_bitfields = bits == 32 && compression == 3 &&
                         bytes[54, 12]&.unpack('V3') == [0x00FF0000, 0x0000FF00, 0x000000FF]
    raise "Unsupported BMP encoding (#{bits}-bit, compression #{compression})" unless supported_rgb || standard_bitfields

    height = signed_height.abs
    bytes_per_pixel = bits / 8
    stride = ((width * bytes_per_pixel + 3) / 4) * 4
    top_down = signed_height.negative?

    Array.new(height) do |y|
      source_y = top_down ? y : height - y - 1
      row_offset = pixel_offset + (source_y * stride)
      Array.new(width) do |x|
        offset = row_offset + (x * bytes_per_pixel)
        blue, green, red = bytes[offset, 3].unpack('C3')
        [red, green, blue]
      end
    end
  end

  def log_event(term, event)
    FileUtils.mkdir_p(@cache_dir)
    File.open(File.join(@cache_dir, 'renderer-debug.log'), 'a') do |file|
      file.puts("#{Time.now.utc.iso8601} term=#{term.inspect} event=#{event}")
    end
  rescue StandardError
    nil
  end

  def log_failure(term, error)
    FileUtils.mkdir_p(@cache_dir)
    detail = error.respond_to?(:message) ? error.message : error.to_s
    error_type = error.class
    File.open(File.join(@cache_dir, 'renderer-errors.log'), 'a') do |file|
      file.puts("#{Time.now.utc.iso8601} term=#{term.inspect} #{error_type}: #{detail}")
    end
  rescue StandardError
    nil
  end

end
