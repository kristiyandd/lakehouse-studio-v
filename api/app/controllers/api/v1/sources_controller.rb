# typed: true
# frozen_string_literal: true

module Api
  module V1
    class SourcesController < ApplicationController
      def index
        sources = Imports::Catalog.sources(current_user_id)
        stats = Imports::Catalog.import_stats(sources)
        render json: { sources: sources.map { |source| SourceJson.call(source, stats[source.id]) } }
      end

      def create
        source = Imports::Catalog.add_source(current_user_id, params.require(:name).to_s)
        return render_error(:unprocessable_content, "Invalid source", source.errors.to_hash) unless source.persisted?

        render json: SourceJson.call(source, nil), status: :created
      end
    end
  end
end
