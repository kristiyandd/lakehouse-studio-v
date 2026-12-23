# typed: true
# frozen_string_literal: true

module Api
  module V1
    class OrdersController < ApplicationController
      def index
        orders, next_cursor = Records::Catalog.orders(user_id: current_user_id, source_id: id_param(:source_id),
                                                      before: id_param(:cursor))
        render json: { orders: orders.map { |order| OrderJson.call(order) }, next_cursor: next_cursor&.to_s }
      end
    end
  end
end
