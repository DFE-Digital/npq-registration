class Admin::RecordHistoryComponent < BaseComponent
  attr_reader :record, :changes

  def initialize(record:)
    @record = record
    @changes = build_changes
  end

private

  def hidden_attributes
    raise NotImplementedError, "Subclasses must implement the hidden_attributes method"
  end

  def build_changes
    record.versions.where(event: "update").where.not(object_changes: nil)
      .select { |version| (version.object_changes.keys - hidden_attributes).any? }
      .pluck(:created_at, :whodunnit, :object_changes)
      .map { |created_at, whodunnit, object_changes|
        object_changes.except(*hidden_attributes).map do |key, value|
          {
            title: show_object_changes(key, value),
            by: show_whodunnit(whodunnit),
            at: created_at,
            description: description(record, object_changes, created_at, key, value),
          }
        end
      }.flatten
  end

  def show_object_changes(key, change)
    if key =~ /_id$/
      label = key.sub(/_id$/, "")
      change_to = format_association_change(label, change[1])
    else
      label = key
      change_to = format_change(change[1])
    end

    record.class.human_attribute_name(label).tap do |output_string|
      output_string << " changed"
      output_string << " to #{change_to}" if change_to
    end
  end

  def description(_record, _object_changes, _created_at, _key, _value)
    nil
  end

  def format_association_change(label, change)
    return unless change

    fallback = "ID: #{change}"
    reflection = record.class.reflections[label]
    if reflection
      object = reflection.klass.find(change)
      object.respond_to?(:name) ? object.name : fallback
    else
      fallback
    end
  end

  def format_change(value)
    if [TrueClass, FalseClass].include?(value.class)
      value ? "yes" : "no"
    else
      value
    end
  end

  def show_whodunnit(whodunnit)
    if whodunnit.nil?
      "unknown"
    elsif whodunnit.match(/Admin\ (\d+)/)
      ::Admin.find(whodunnit.match(/Admin\ (\d+)/)[1]).full_name
    elsif whodunnit.match(/Public User\ (\d+)/)
      User.find(whodunnit.match(/Public User\ (\d+)/)[1]).full_name
    elsif whodunnit.match(/Lead provider\ (\d+)/)
      LeadProvider.find(whodunnit.match(/Lead provider\ (\d+)/)[1]).name
    else
      whodunnit
    end
  rescue ActiveRecord::RecordNotFound
    whodunnit
  end
end
