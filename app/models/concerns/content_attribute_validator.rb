class ContentAttributeValidator < ActiveModel::Validator
  ALLOWED_SELECT_ITEM_KEYS = [:title, :value, :description].freeze
  ALLOWED_CARD_ITEM_KEYS = [:title, :description, :media_url, :actions].freeze
  ALLOWED_CARD_ITEM_ACTION_KEYS = [:text, :type, :payload, :uri].freeze
  ALLOWED_FORM_ITEM_KEYS = [:type, :placeholder, :label, :name, :options, :default, :required, :pattern, :title, :pattern_error].freeze
  ALLOWED_ARTICLE_KEYS = [:title, :description, :link].freeze

  WHATSAPP_SECTIONS_SCHEMA = JSONSchemer.schema({
    type: 'array', minItems: 1, maxItems: 10,
    items: {
      type: 'object', required: %w[title rows], additionalProperties: false,
      properties: {
        title: { type: 'string', pattern: '\S', maxLength: 24 },
        rows: {
          type: 'array', minItems: 1, maxItems: 10,
          items: {
            type: 'object', required: %w[id title], additionalProperties: false,
            properties: {
              id: { type: 'string', pattern: '\S', maxLength: 200 },
              title: { type: 'string', pattern: '\S', maxLength: 24 },
              description: { type: 'string', maxLength: 72 }
            }
          }
        }
      }
    }
  }.to_json)

  def validate(record)
    case record.content_type
    when 'input_select'
      validate_select!(record)
    when 'cards'
      validate_items!(record)
      validate_item_attributes!(record, ALLOWED_CARD_ITEM_KEYS)
      validate_item_actions!(record)
    when 'form'
      validate_items!(record)
      validate_item_attributes!(record, ALLOWED_FORM_ITEM_KEYS)
    when 'article'
      validate_items!(record)
      validate_item_attributes!(record, ALLOWED_ARTICLE_KEYS)
    end
  end

  private

  def validate_select!(record)
    sections = record.content_attributes['sections']
    return validate_sections!(record, sections) if !sections.nil? && sections != [] && record.inbox&.whatsapp?

    validate_items!(record)
    validate_item_attributes!(record, ALLOWED_SELECT_ITEM_KEYS)
  end

  def validate_sections!(record, sections)
    error = WHATSAPP_SECTIONS_SCHEMA.validate(sections).first
    return record.errors.add(:content_attributes, "invalid WhatsApp list at /sections#{error['data_pointer']} (#{error['type']})") if error

    rows = sections.flat_map { |section| section['rows'] }
    return record.errors.add(:content_attributes, 'WhatsApp lists allow at most 10 rows across all sections') if rows.size > 10
    return record.errors.add(:content_attributes, 'WhatsApp list row IDs must be unique') if rows.pluck('id').uniq.size != rows.size
    return if section_rows_match_items?(rows, record.items)

    record.errors.add(:content_attributes, 'section rows must match the select items by value, title, and description')
  end

  def section_rows_match_items?(rows, items)
    section_items = rows.map { |row| row.except('id').merge('value' => row['id']) }
    items.is_a?(Array) && section_items.tally == items.tally
  end

  def validate_items!(record)
    record.errors.add(:content_attributes, 'At least one item is required.') if record.items.blank?
    record.errors.add(:content_attributes, 'Items should be a hash.') if record.items.reject { |item| item.is_a?(Hash) }.present?
  end

  def validate_item_attributes!(record, valid_keys)
    item_keys = record.items.collect(&:keys).flatten.filter_map(&:to_sym)
    invalid_keys = item_keys - valid_keys
    record.errors.add(:content_attributes, "contains invalid keys for items : #{invalid_keys}") if invalid_keys.present?
  end

  def validate_item_actions!(record)
    if record.items.select { |item| item[:actions].blank? }.present?
      record.errors.add(:content_attributes, 'contains items missing actions') && return
    end

    validate_item_action_attributes!(record)
  end

  def validate_item_action_attributes!(record)
    item_action_keys = record.items.collect { |item| item[:actions].collect(&:keys) }
    invalid_keys = item_action_keys.flatten.compact.map(&:to_sym) - ALLOWED_CARD_ITEM_ACTION_KEYS
    record.errors.add(:content_attributes, "contains invalid keys for actions:  #{invalid_keys}") if invalid_keys.present?
  end
end
