# typed: true
# frozen_string_literal: true

module Api
  module V1
    class ImportsController < ApplicationController
      BODY_ALLOWANCE = 64 * 1024
      UPLOAD_ERRORS = {
        empty: [:unprocessable_content, "The file is empty"],
        too_large: [:content_too_large, "The file is larger than 50 MB"],
        not_text: [:unsupported_media_type, "Upload a CSV text file"]
      }.freeze

      rate_limit to: 30, within: 1.minute, only: :create, by: :current_user_id,
                 with: -> { render json: { error: "Too many uploads; wait a minute" }, status: :too_many_requests }

      def index
        imports, next_cursor = Imports::Catalog.imports(current_user_id, source_id: id_param(:source_id),
                                                                         before: id_param(:cursor))
        render json: { imports: imports.map { |import| ImportJson.call(import) }, next_cursor: next_cursor&.to_s }
      end

      def show
        render json: ImportJson.call(Imports::Catalog.import(current_user_id, id_param(:id)))
      end

      before_action :refuse_oversized_body, only: :create

      def create
        source = Imports::Catalog.source(current_user_id, id_param(:source_id))
        file = uploaded_file
        return render_error(:unprocessable_content, "Attach the CSV as file") if file.nil?

        import = (result = upload(source, file)).import
        return render_error(*UPLOAD_ERRORS.fetch(result.error)) if import.nil?

        render json: ImportJson.call(import), status: import.duplicate? ? :ok : :accepted
      end

      private

      def upload(source, file)
        Imports::Upload.call(source:, io: file.tempfile, filename: file.original_filename.to_s,
                             content_type: file.content_type)
      end

      def refuse_oversized_body
        limit = Imports::Upload::MAX_BYTES + BODY_ALLOWANCE
        render_error(*UPLOAD_ERRORS.fetch(:too_large)) if request.content_length.to_i > limit
      end

      def uploaded_file
        file = params.require(:file)
        file if file.is_a?(ActionDispatch::Http::UploadedFile)
      end
    end
  end
end
