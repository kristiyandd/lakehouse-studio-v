# typed: true
# frozen_string_literal: true

module Records
  module Catalog
    extend T::Sig

    PAGE = 100

    sig do
      params(user_id: Integer, source_id: T.nilable(Integer), before: T.nilable(Integer))
        .returns([T::Array[Order], T.nilable(Integer)])
    end
    def self.orders(user_id:, source_id:, before:)
      scope = Order.where(user_id:).includes(:customer).order(id: :desc)
      scope = scope.where(source_id:) if source_id
      scope = scope.where(Order.arel_table[:id].lt(before)) if before
      page, last = Keyset.split(scope.limit(PAGE + 1).to_a, PAGE)
      [page, last&.id]
    end
  end
end
