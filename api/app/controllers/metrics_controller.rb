# typed: true
# frozen_string_literal: true

class MetricsController < ActionController::API
  include ActionController::HttpAuthentication::Token::ControllerMethods

  before_action :require_token

  def show
    render plain: PrometheusText.render(Imports::Health.families + queue_families),
           content_type: PrometheusText::CONTENT_TYPE
  end

  private

  def require_token
    expected = Rails.configuration.x.metrics_token.to_s
    return head(:not_found) if expected.empty?

    authenticate_or_request_with_http_token do |token, _options|
      ActiveSupport::SecurityUtils.secure_compare(token, expected)
    end
  end

  def queue_families
    ready = SolidQueue::ReadyExecution.group(:queue_name).count
    oldest = SolidQueue::ReadyExecution.minimum(:created_at)
    [
      family("csv_triage_queue_ready_jobs", "Jobs waiting for a worker, by queue.", "gauge",
             ready.map { |queue, count| [{ queue: queue.to_s }, count] }),
      family("csv_triage_queue_oldest_ready_seconds", "Seconds the oldest waiting job has waited.", "gauge",
             [[{}, oldest ? (Time.current - oldest).round(3) : 0]]),
      family("csv_triage_failed_jobs", "Jobs that failed and wait for a retry or a discard.", "gauge",
             [[{}, SolidQueue::FailedExecution.count]])
    ]
  end

  def family(name, help, type, samples)
    PrometheusText::Family.new(name:, help:, type:, samples:)
  end
end
