# typed: true
# frozen_string_literal: true

module SourceJson
  def self.call(source, stats)
    count, last = stats || [0, nil]
    { id: source.id, name: source.name, rules: source.rules, imports_count: count, last_import_at: last&.iso8601 }
  end
end
