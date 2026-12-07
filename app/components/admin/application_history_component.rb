class Admin::ApplicationHistoryComponent < Admin::RecordHistoryComponent
  HIDDEN_ATTRIBUTES = (Admin::RecordHistoryComponent::HIDDEN_ATTRIBUTES + %w[funding_eligiblity_status_code]).freeze

private

  def hidden_attributes
    HIDDEN_ATTRIBUTES
  end

  def show_object_changes(key, change)
    return super unless key == "notes"

    "#{record.class.human_attribute_name(key)} updated"
  end

  def description(record, object_changes, created_at, key, value)
    case key
    when "training_status"
      reason = record.lookup_state_change_reason(changed_at: created_at, changed_status: value[1])
      { inset: "Reason for training status change: #{reason}" } if reason
    when "notes"
      { details_summary: "Review notes", details: simple_format(value[1]) }
    when "eligible_for_funding"
      { bullet: "Status code changed to #{object_changes['funding_eligiblity_status_code'][1]}" }
    end
  end
end
