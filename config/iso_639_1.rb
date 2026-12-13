# frozen_string_literal: true

# ISO 639-1 language identifiers. Kept separate from verb-table templates:
# custom tables may be created for any registered language, even without
# built-in conjugation metadata.
module ISO6391
  CODES = %w[
    aa ab ae af ak am an ar as av ay az ba be bg bh bi bm bn bo br bs ca ce ch co cr cs cu cv cy da de dv dz ee el en eo es et eu fa ff fi fj fo fr fy ga gd gl gn gu gv ha he hi ho hr ht hu hy hz ia id ie ig ii ik io is it iu ja jv ka kg ki kj kk kl km kn ko kr ks ku kv kw ky la lb lg li ln lo lt lu lv mg mh mi mk ml mn mr ms mt my na nb nd ne ng nl nn no nr nv ny oc oj om or os pa pi pl ps pt qu rm rn ro ru rw sa sc sd se sg si sk sl sm sn so sq sr ss st su sv sw ta te tg th ti tk tl tn to tr ts tt tw ty ug uk ur uz ve vi vo wa wo xh yi yo za zh zu
  ].freeze

  module_function

  def valid?(code)
    CODES.include?(code.to_s.strip.downcase)
  end

  def normalize(code)
    normalized = code.to_s.strip.downcase
    raise ArgumentError, 'Language code must be a valid two-letter ISO 639-1 code.' unless valid?(normalized)

    normalized
  end
end
