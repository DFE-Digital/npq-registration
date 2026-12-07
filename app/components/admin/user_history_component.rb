class Admin::UserHistoryComponent < Admin::RecordHistoryComponent
  LABELS = {
    "ecf_id" => "User ID",
    "trn" => "TRN",
    "uid" => "UID",
    "provider" => "Login provider",
    "trn_verified" => "TRN verified",
    "trn_auto_verified" => "TRN auto verified",
  }.freeze

private

  # Columns ignored by the User model may still be present in older versions,
  # so they are removed before anything is formatted or rendered.
  def hidden_attributes
    @hidden_attributes ||= (
      HIDDEN_ATTRIBUTES +
      User.ignored_columns.map(&:to_s) +
      User::INSIGNIFICANT_ATTRIBUTES +
      %w[significantly_updated_at]
    ).freeze
  end

  def show_object_changes(key, change)
    label = LABELS.fetch(key) { record.class.human_attribute_name(key) }
    new_value = format_change(change[1])

    new_value.blank? ? "#{label} cleared" : "#{label} changed to #{new_value}"
  end

  def format_change(value)
    value.is_a?(Array) ? value.join(", ") : super
  end
end
