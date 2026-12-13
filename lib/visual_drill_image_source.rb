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
class VisualDrillImageSource
  API_ENDPOINT = 'https://commons.wikimedia.org/w/api.php'
  USER_AGENT = 'SlovoKlad/1.0 (https://github.com/Ikuyu/SlovoKlad)'
  ALLOWED_IMAGE_HOSTS = %w[upload.wikimedia.org thumb.wikimedia.org].freeze

  def initialize(cache_dir: File.join(Dir.home, '.cache', 'slovoklad', 'visual_drill_images'))
    @cache_dir = cache_dir
    @mutex = Mutex.new
    @requests = {}
    @images = {}
    @failed_at = {}
  end

  # Starts at most one background lookup per term. Returns the decoded image
  # when ready, otherwise nil while the lookup/download is in progress.
  def image_for(term, meaning: nil)
    term_text = term.to_s.strip
    meaning_text = meaning.to_s.strip
    key = [term_text, meaning_text].reject(&:empty?).join(' | ')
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
            image = load_or_fetch(term_text, meaning_text, key)
            @mutex.synchronize do
              if image
                @images[key] = image
                @images.shift while @images.length > 4
                @failed_at.delete(key)
                log_event(key, "image_ready title=#{image[:title].inspect} path=#{image[:path].inspect}")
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
    glyph = status == :loading ? "⌛\uFE0E" : '∅'
    inner_width = width - 2
    rows = []
    rows << "┌#{'─' * inner_width}┐"
    (height - 2).times do |index|
      content = index == (height - 2) / 2 ? glyph : ''
      content_width = Unicode::DisplayWidth.of(content)
      left = (inner_width - content_width) / 2
      right = inner_width - content_width - left
      rows << "│#{' ' * left}#{content}#{' ' * right}│"
    end
    rows << "└#{'─' * inner_width}┘"

    frame.render_widget(
      tui.paragraph(
        text: rows.join("\n"),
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
  def terminal_graphics_protocol
    program = ENV['TERM_PROGRAM'].to_s.downcase
    return :ghostty if program == 'ghostty' || ENV.key?('GHOSTTY_RESOURCES_DIR')
    return :iterm2 if program.include?('iterm') || ENV.key?('ITERM_SESSION_ID')

    nil
  end

  def graphics_supported?
    !terminal_graphics_protocol.nil?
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

    protocol = terminal_graphics_protocol
    key = request.values_at(:path, :x, :y, :width, :height) + [protocol]
    return true if @visible_image_key == key

    clear_terminal_image
    sequence = +"\e[#{request.fetch(:y) + 1};#{request.fetch(:x) + 1}H"
    case protocol
    when :ghostty
      encoded_path = Base64.strict_encode64(request.fetch(:path))
      sequence << "\e_Ga=T,t=f,f=100,c=#{request.fetch(:width)},r=#{request.fetch(:height)},C=1,q=2;#{encoded_path}\e\\"
    when :iterm2
      png = File.binread(request.fetch(:path))
      encoded_png = Base64.strict_encode64(png)
      sequence << "\e]1337;File=inline=1;width=#{request.fetch(:width)};height=#{request.fetch(:height)};preserveAspectRatio=1;size=#{png.bytesize}:#{encoded_png}\a"
    else
      return false
    end
    $stdout.write(sequence)
    $stdout.flush
    @visible_image_key = key
    log_event('visual-drill-image', "#{protocol}_image_placed x=#{request[:x]} y=#{request[:y]} width=#{request[:width]} height=#{request[:height]}")
    true
  rescue StandardError => error
    log_failure('terminal-image', error)
    false
  end

  # Remove our previous overlay when the user leaves an image-enabled view.
  def clear_terminal_image
    return false unless @visible_image_key

    # Kitty graphics has an explicit delete command. iTerm2's inline image
    # protocol is cell-based; the next Ratatui frame repaints those cells.
    if terminal_graphics_protocol == :ghostty
      $stdout.write("\e_Ga=d,d=a\e\\")
      $stdout.flush
    end
    @visible_image_key = nil
    true
  rescue StandardError => error
    log_failure('terminal-image', error)
    false
  end

  private

  def load_or_fetch(term, meaning, cache_key)
    FileUtils.mkdir_p(@cache_dir)
    key = Digest::SHA256.hexdigest(cache_key.downcase)
    png_path = File.join(@cache_dir, "#{key}.png")
    title_path = File.join(@cache_dir, "#{key}.json")

    unless File.file?(png_path) && File.file?(title_path)
      log_event(term, 'cache_miss_searching_commons')
      title, image_url = search_commons(term, meaning)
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

  def search_commons(term, meaning)
    queries = [term, meaning, [term, meaning].reject(&:empty?).join(' ')]
              .map(&:strip).reject(&:empty?).uniq
    page_candidates = []
    queries.each do |query|
      search_uri = URI(API_ENDPOINT)
      search_uri.query = URI.encode_www_form(
        action: 'query',
        generator: 'search',
        gsrsearch: query,
        gsrnamespace: '6',
        gsrlimit: '12',
        format: 'json'
      )
      log_event(term, "commons_request query=#{query.inspect}")
      search_response = http_get(search_uri)
      search_data = JSON.parse(search_response.body)
      pages = search_data.dig('query', 'pages') || {}
      log_event(term, "commons_response http=#{search_response.code} query=#{query.inspect} pages=#{pages.length}")
      page_candidates.concat(pages.values)
    end
    pages = page_candidates.uniq { |candidate| candidate['pageid'] }
    return [nil, nil] if pages.empty?

    info_uri = URI(API_ENDPOINT)
    info_uri.query = URI.encode_www_form(
      action: 'query',
      prop: 'imageinfo',
      pageids: pages.map { |page| page['pageid'] }.join('|'),
      iiprop: 'url|extmetadata',
      iiextmetadatafilter: 'ImageDescription|ObjectName|Categories',
      iiurlwidth: '768',
      format: 'json'
    )
    info_response = http_get(info_uri)
    info_pages = JSON.parse(info_response.body).dig('query', 'pages') || {}
    log_event(term, "commons_imageinfo_response http=#{info_response.code} pages=#{info_pages.length}")
    term_tokens = term.downcase.scan(/[[:alnum:]]{3,}/).uniq
    meaning_tokens = meaning.downcase.scan(/[[:alnum:]]{3,}/).uniq
    matches = []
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

      metadata = info.fetch('extmetadata', {})
      description = %w[ImageDescription ObjectName Categories].filter_map do |field|
        metadata.dig(field, 'value')
      end.join(' ').gsub(/<[^>]*>/, ' ').downcase
      searchable_text = "#{candidate.fetch('title')} #{description}".downcase
      searchable_tokens = searchable_text.scan(/[[:alnum:]]{3,}/).uniq
      term_overlap = (term_tokens & searchable_tokens).length
      meaning_overlap = (meaning_tokens & searchable_tokens).length
      # Search is run independently in both languages. Commons filenames
      # often contain only the headword, so one title-token match is enough
      # when combined with Commons' own relevance ranking.
      next if term_overlap.zero? && meaning_overlap.zero?

      matches << {
        score: [term_overlap, meaning_overlap].max,
        title: candidate.fetch('title'),
        url: image_url
      }
    end
    best = matches.max_by { |candidate| candidate[:score] }
    if best
      log_event(term, "commons_match title=#{best[:title].inspect} image_host=#{URI(best[:url]).host}")
      return [best[:title], best[:url]]
    end

    log_failure(term, 'Wikimedia Commons search returned no title-matched image')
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
