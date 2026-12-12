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
    },
    'fr' => {
      code: 'fr',
      language_name: 'Français',
      infinitive_label: 'Infinitif',
      meaning_label: 'Betekenis',
      fields: [
        { key: 'present_first_person_singular', label: 'Présent (je)', kind: 'form', required: false },
        { key: 'past_participle', label: 'Participe passé', kind: 'form', required: false }
      ]
    },
    'es' => {
      code: 'es',
      language_name: 'Español',
      infinitive_label: 'Infinitivo',
      meaning_label: 'Betekenis',
      fields: [
        { key: 'present_first_person_singular', label: 'Presente (yo)', kind: 'form', required: false },
        { key: 'preterite_first_person_singular', label: 'Pretérito indefinido (yo)', kind: 'form', required: false },
        { key: 'past_participle', label: 'Participio', kind: 'form', required: false }
      ]
    },
    'it' => {
      code: 'it',
      language_name: 'Italiano',
      infinitive_label: 'Infinito',
      meaning_label: 'Betekenis',
      fields: [
        { key: 'present_first_person_singular', label: 'Presente (io)', kind: 'form', required: false },
        { key: 'past_participle', label: 'Participio passato', kind: 'form', required: false }
      ]
    },
    'pt' => {
      code: 'pt',
      language_name: 'Português',
      infinitive_label: 'Infinitivo',
      meaning_label: 'Betekenis',
      fields: [
        { key: 'present_first_person_singular', label: 'Presente (eu)', kind: 'form', required: false },
        { key: 'preterite_first_person_singular', label: 'Pretérito perfeito (eu)', kind: 'form', required: false },
        { key: 'past_participle', label: 'Particípio passado', kind: 'form', required: false }
      ]
    },
    'ja' => {
      code: 'ja',
      language_name: '日本語',
      infinitive_label: '辞書形',
      meaning_label: 'Betekenis',
      fields: [
        { key: 'polite_non_past', label: 'ます形', kind: 'form', required: false },
        { key: 'past_plain', label: 'た形', kind: 'form', required: false },
        { key: 'te_form', label: 'て形', kind: 'form', required: false }
      ]
    },
    'he' => {
      code: 'he',
      language_name: 'עברית',
      infinitive_label: 'שם הפועל',
      meaning_label: 'Betekenis',
      fields: [
        { key: 'present_masculine_singular', label: 'הווה (זכר יחיד)', kind: 'form', required: false },
        { key: 'present_feminine_singular', label: 'הווה (נקבה יחידה)', kind: 'form', required: false },
        { key: 'past_masculine_singular', label: 'עבר (זכר יחיד)', kind: 'form', required: false },
        { key: 'past_feminine_singular', label: 'עבר (נקבה יחידה)', kind: 'form', required: false },
        { key: 'future_first_person_singular', label: 'עתיד (אני)', kind: 'form', required: false }
      ]
    },

  }.freeze

  module_function

  def supported_languages
    %w[en de ru fr es it he pt ja]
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
