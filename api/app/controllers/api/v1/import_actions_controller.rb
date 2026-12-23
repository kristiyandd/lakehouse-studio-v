# typed: true
# frozen_string_literal: true

module Api
  module V1
    class ImportActionsController < ApplicationController
      CONFLICTS = {
        "resolve" => "The import is no longer waiting for an answer",
        "apply" => "The import is not ready to apply"
      }.freeze

      def issues
        groups = Imports::Catalog.issue_groups(import)
        render json: { groups: groups.map(&:serialize) }
      end

      def rows
        status = choice_param(:status, Imports::Catalog::ROW_STATUSES)
        rows, next_cursor = Imports::Catalog.rows(import, status:, after: id_param(:cursor, max: INTEGER))
        render json: { rows: rows.map { |row| RowJson.call(row) }, next_cursor: next_cursor&.to_s }
      end

      def resolve
        keys = %i[date_order decimal_mark encoding]
        choices = params.slice(*keys).permit(*keys).to_h.to_h { |key, value| [key.to_s, value.to_s] }
        respond(Imports::Review.resolve(import, choices))
      end

      def apply
        respond(Imports::Review.apply(import))
      end

      private

      def import
        @import ||= Imports::Catalog.import(current_user_id, id_param(:id))
      end

      def respond(result)
        return render json: ImportJson.call(import.reload), status: :accepted if result.ok?

        return render_error(:unprocessable_content, "Pick a supported value") if result.error == :invalid_choice

        render_error(:conflict, CONFLICTS.fetch(action_name))
      end
    end
  end
end
