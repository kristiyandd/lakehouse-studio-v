# typed: strict
# frozen_string_literal: true

module Keyset
  extend T::Sig

  sig do
    type_parameters(:R)
      .params(records: T::Array[T.type_parameter(:R)], size: Integer)
      .returns([T::Array[T.type_parameter(:R)], T.nilable(T.type_parameter(:R))])
  end
  def self.split(records, size)
    [records.first(size), records.size > size ? records[size - 1] : nil]
  end
end
