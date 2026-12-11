# frozen_string_literal: true

# Language-specific metadata for verb-table forms.
#
# These templates describe reference forms to store and display. They do not
# attempt to generate complete conjugations; that belongs to the later
# language-specific grammar/exercise layer.
module VerbLanguageTemplates
  TEMPLATES = {
    'en' => {
      code: 'en',
      language_name: 'English',
      infinitive_label: 'Infinitive',
      meaning_label: 'Betekenis',
      fields: [
        { key: 'past_simple', label: 'Past Simple', kind: 'form', required: false },
        { key: 'past_participle', label: 'Past Participle', kind: 'form', required: false }
      ]
    },
    'de' => {
      code: 'de',
      language_name: 'Deutsch',
      infinitive_label: 'Infinitiv',
      meaning_label: 'Betekenis',
      fields: [
        { key: 'praeteritum', label: 'Präteritum', kind: 'form', required: false },
        { key: 'partizip_ii', label: 'Partizip II', kind: 'form', required: false }
      ]
    },
    'ru' => {
      code: 'ru',
      language_name: 'Русский',
      infinitive_label: 'Инфинитив',
      meaning_label: 'Betekenis',
      fields: [
        { key: 'aspect', label: 'Вид', kind: 'attribute', required: true,
          options: %w[несовершенный совершенный] },
        { key: 'present_first_person_singular', label: '1-е лицо ед. ч. (наст. вр.)',
          kind: 'form', required: false, applies_when: { 'aspect' => 'несовершенный' } },
        { key: 'future_first_person_singular', label: '1-е лицо ед. ч. (буд. вр.)',
          kind: 'form', required: false, applies_when: { 'aspect' => 'совершенный' } },
        { key: 'past_masculine', label: 'Прошедшее время (м. р.)', kind: 'form', required: false },
        { key: 'past_feminine', label: 'Прошедшее время (ж. р.)', kind: 'form', required: false },
        { key: 'past_neuter', label: 'Прошедшее время (ср. р.)', kind: 'form', required: false },
        { key: 'past_plural', label: 'Прошедшее время (мн. ч.)', kind: 'form', required: false }
      ]
    }
  }.freeze

  module_function

  def supported_languages
    TEMPLATES.keys
  end

  def fetch(language_code)
    TEMPLATES[normalize_code(language_code)]
  end

  def fetch!(language_code)
    fetch(language_code) || raise(ArgumentError, "Unsupported verb-table language: #{language_code}")
  end

  def supported?(language_code)
    TEMPLATES.key?(normalize_code(language_code))
  end

  def normalize_code(language_code)
    language_code.to_s.strip.downcase
  end
  private_class_method :normalize_code
end
