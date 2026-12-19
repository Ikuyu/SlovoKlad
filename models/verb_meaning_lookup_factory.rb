# frozen_string_literal: true

require_relative 'sourced_verb_meaning_lookup'
require_relative 'google_translate_verb_meaning_lookup'
require_relative 'cygnet_verb_meaning_lookup'

# Builds the selected translation route while retaining curated pair data first.
class VerbMeaningLookupFactory
  def self.build(strategy:, google_config: {}, batch_endpoint_for_single: false, include_sourced_data: true)
    fallback = case strategy.to_s
               when 'cygnet'
                 CygnetVerbMeaningLookup.new
               when 'google'
                 config = google_config || {}
                 GoogleTranslateVerbMeaningLookup.new(
                   provider: config['mode'].to_s.empty? ? :endpoint : config['mode'],
                   api_key: config['api_key'],
                   batch_endpoint: config['endpoint'].to_s.empty? ?
                     GoogleTranslateVerbMeaningLookup::BATCH_ENDPOINT : config['endpoint'],
                   batch_endpoint_for_single: batch_endpoint_for_single
                 )
               else
                 raise ArgumentError, "Unknown verb meaning route: #{strategy.inspect}"
               end

    include_sourced_data ? SourcedVerbMeaningLookup.new(fallback_lookup: fallback) : fallback
  end
end
