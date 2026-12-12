# frozen_string_literal: true

require 'json'
require 'net/http'
require 'uri'

# Reads translations from the English Wiktionary edition.
class WiktionaryMeaningFetcher
  API_URL = 'https://en.wiktionary.org/w/api.php'
  USER_AGENT = 'SlovoKlad/1.0 (https://github.com/Ikuyu/SlovoKlad; Wiktionary meaning import)'
  BATCH_SIZE = 40

  def initialize
    @validated_languages = {}
    @language_names = {}
  end

  def validate_language!(language_code)
    code = normalize_code(language_code)
    raise ArgumentError, 'Meaning language code is not a valid Wiktionary language code.' unless code.match?(/\A[a-z][a-z0-9-]{1,19}\z/)
    return code if @validated_languages[code]

    result = api_request(
      action: 'expandtemplates',
      text: "{{#invoke:languages/templates|exists|#{code}}}",
      prop: 'wikitext',
      format: 'json'
    )
    supported = result.dig('expandtemplates', 'wikitext').to_s.strip
    raise ArgumentError, "Wiktionary does not support meaning language '#{code}'." unless supported == '1'

    @validated_languages[code] = true
    code
  end

  # Returns only translations found in the selected source-language entry.
  def fetch_meanings(verbs, source_language:, target_language:)
    target = validate_language!(target_language)
    source = source_language.to_s.strip.downcase
    source_name = wiktionary_language_name(source)
    return {} unless source_name

    words = Array(verbs).map { |verb| verb.infinitive.to_s.strip }.reject(&:empty?).uniq
    results = {}

    words.each_slice(BATCH_SIZE) do |batch|
      response = api_request(
        action: 'query',
        prop: 'revisions',
        rvprop: 'content',
        rvslots: 'main',
        redirects: true,
        titles: batch.join('|'),
        format: 'json',
        formatversion: '2'
      )
      pages = response.dig('query', 'pages')
      raise IOError, 'Wiktionary returned an invalid page response.' unless pages.is_a?(Array)

      pages.each do |page|
        next if page['missing']

        content = page.dig('revisions', 0, 'slots', 'main', 'content')
        next unless content.is_a?(String)

        meaning = extract_translation(content, source_name, target)
        results[normalize_lemma(page['title'])] = meaning unless meaning.to_s.empty?
      end
    end

    words.each_with_object({}) do |word, hash|
      meaning = results[normalize_lemma(word)]
      hash[word] = meaning if meaning
    end
  end

  # Resolve the canonical section heading from Wiktionary itself. This also
  # supports custom verb-table language codes without maintaining a local list.
  def wiktionary_language_name(language_code)
    code = normalize_code(language_code)
    return @language_names[code] if @language_names.key?(code)

    result = api_request(
      action: 'expandtemplates',
      text: "{{#invoke:languages/templates|getCanonicalName|#{code}}}",
      prop: 'wikitext',
      format: 'json'
    )
    name = result.dig('expandtemplates', 'wikitext').to_s.strip
    @language_names[code] = name.empty? ? nil : name
  end

  private

  def api_request(parameters)
    uri = URI(API_URL)
    uri.query = URI.encode_www_form(parameters)
    request = Net::HTTP::Get.new(uri)
    request['User-Agent'] = USER_AGENT
    request['Accept'] = 'application/json'
    response = Net::HTTP.start(uri.host, uri.port, use_ssl: true, open_timeout: 15, read_timeout: 45) do |http|
      http.request(request)
    end
    raise IOError, "Wiktionary request failed (HTTP #{response.code})." unless response.is_a?(Net::HTTPSuccess)

    parsed = JSON.parse(response.body)
    raise IOError, "Wiktionary API error: #{parsed.dig('error', 'info')}" if parsed['error']

    parsed
  rescue JSON::ParserError
    raise IOError, 'Wiktionary returned invalid JSON.'
  end

  def extract_translation(wikitext, source_language_name, target_code)
    sections = wikitext.split(/^(==[^=].*?==)\s*$/)
    heading_index = sections.each_index.find do |index|
      index.odd? && sections[index].delete('=').strip.casecmp?(source_language_name)
    end
    return nil unless heading_index

    body = sections[heading_index + 1].to_s
    part_of_speech_sections = body.split(/^(===[^=].*?===)\s*$/)
    verb_heading_index = part_of_speech_sections.each_index.find do |index|
      index.odd? && part_of_speech_sections[index].delete('=').strip.casecmp?('Verb')
    end
    return nil unless verb_heading_index

    verb_body = part_of_speech_sections[verb_heading_index + 1].to_s
    translation_section = verb_body.split(/^={4,}\s*Translations\s*={4,}\s*$/i, 2)[1]
    return nil unless translation_section

    translation_section = translation_section.split(/^={4,}[^=].*?={4,}\s*$/, 2).first.to_s
    template_pattern = /\{\{(?:t\+?|t-check|t-simple|tt|l)\s*\|\s*#{Regexp.escape(target_code)}\s*\|\s*([^|}\n]+)/i
    values = translation_section.scan(template_pattern).flatten.map { |value| clean_wikitext(value) }.reject(&:empty?)
    values.uniq.join('; ')
  end

  def clean_wikitext(value)
    value.to_s.gsub(/\[\[([^\]|]+\|)?([^\]]+)\]\]/, '\\2')
         .gsub(/<[^>]*>/, '')
         .gsub(/'''?/, '')
         .gsub(/\{\{[^{}]*\}\}/, '')
         .strip
  end

  def normalize_code(value)
    value.to_s.strip.downcase
  end

  def normalize_lemma(value)
    value.to_s.strip.unicode_normalize(:nfc).downcase.tr('_', ' ')
  end
end
