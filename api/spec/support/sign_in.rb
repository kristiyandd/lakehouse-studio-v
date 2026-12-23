# typed: false
# frozen_string_literal: true

module SignIn
  ORIGIN = { "Origin" => "http://localhost:5173" }.freeze

  def sign_in(user, password: "correct-horse-battery")
    post "/api/v1/session", params: { email: user.email, password: }, as: :json, headers: ORIGIN
    expect(response).to have_http_status(:created)
  end

  def upload(source, text, name: "orders.csv", encoding: "UTF-8", type: "text/csv")
    file = Rack::Test::UploadedFile.new(StringIO.new(text.encode(encoding)), type, original_filename: name)
    post "/api/v1/sources/#{source.id}/imports", params: { file: }, headers: ORIGIN
  end
end

RSpec.configure do |config|
  config.include SignIn, type: :request
  config.include ActiveJob::TestHelper, type: :request
end
