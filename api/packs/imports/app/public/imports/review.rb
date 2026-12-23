# typed: true
# frozen_string_literal: true

module Imports
  module Review
    extend T::Sig

    OPEN = %w[review ready].freeze
    RULES = T.let(
      {
        "date_order" => %w[dmy mdy],
        "decimal_mark" => [",", "."],
        "encoding" => %w[UTF-8 Windows-1251 Windows-1252 ISO-8859-2]
      }.freeze,
      T::Hash[String, T::Array[String]]
    )

    sig { params(import: Import, choices: T::Hash[String, String]).returns(Result) }
    def self.resolve(import, choices)
      picked = choices.select { |key, value| RULES.key?(key) && value.present? }
      return Result.fail(:invalid_choice) unless valid?(picked)

      source = T.must(import.source)
      moved = transition(import, to: :queued) do
        Source.where(id: source.id).update_all(["rules = rules || ?::jsonb, updated_at = now()", picked.to_json])
      end
      moved ? Result.ok(import).tap { InspectJob.perform_later(import.id) } : Result.fail(:not_open)
    end

    sig { params(picked: T::Hash[String, String]).returns(T::Boolean) }
    def self.valid?(picked)
      picked.any? && picked.all? { |key, value| RULES.fetch(key).include?(value) }
    end
    private_class_method :valid?

    sig { params(import: Import).returns(Result) }
    def self.apply(import)
      return Result.fail(:not_open) unless transition(import, to: :applying, from: %w[ready])

      ApplyJob.perform_later(import.id)
      Result.ok(import)
    end

    sig do
      params(import: Import, to: Symbol, from: T::Array[String], blk: T.nilable(T.proc.void)).returns(T::Boolean)
    end
    def self.transition(import, to:, from: OPEN, &blk)
      import.with_lock do
        next false unless from.include?(import.status)

        blk&.call
        import.update!(status: to)
        true
      end
    end
    private_class_method :transition
  end
end
