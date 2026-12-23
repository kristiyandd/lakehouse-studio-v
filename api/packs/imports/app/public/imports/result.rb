# typed: strict
# frozen_string_literal: true

module Imports
  class Result < T::Struct
    extend T::Sig

    const :import, T.nilable(Import)
    const :error, T.nilable(Symbol)
    const :created, T::Boolean, default: false

    sig { params(import: Import, created: T::Boolean).returns(Result) }
    def self.ok(import, created: false) = new(import:, created:)

    sig { params(error: Symbol).returns(Result) }
    def self.fail(error) = new(import: nil, error:)

    sig { returns(T::Boolean) }
    def ok? = error.nil?
  end
end
