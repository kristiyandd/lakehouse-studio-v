# typed: strict
# frozen_string_literal: true

module Imports
  module Reconciliation
    extend T::Sig

    Found = T.type_alias { T::Hash[String, Integer] }

    sig { params(import: Import).returns(T::Hash[String, T.any(Integer, T::Boolean, T::Array[String])]) }
    def self.check(import)
      accepted = ImportRow.where(import_id: import.id, status: "accepted").select(:external_id, :digest)
      audit = Records::Audit.compare(import.source_id, accepted)
      found = { "accepted" => audit[:expected], "missing" => audit[:missing], "mismatched" => audit[:mismatched],
                "stamped" => Records::Audit.stamped(import.id) }
      problems = problems(import, found)
      found.merge("ok" => problems.empty?, "problems" => problems)
    end

    sig { params(import: Import, found: Found).returns(T::Array[String]) }
    def self.problems(import, found)
      written = import.count(:created) + import.count(:updated)
      total = written + import.count(:unchanged)
      [
        ("#{found["missing"]} accepted rows have no order" if found["missing"].to_i.positive?),
        ("#{found["mismatched"]} orders differ from their accepted row" if found["mismatched"].to_i.positive?),
        ("counts add up to #{total}, not #{found["accepted"]}" if total != found["accepted"]),
        ("#{found["stamped"]} orders carry this import, #{written} were written" if found["stamped"] != written)
      ].compact
    end
    private_class_method :problems
  end
end
