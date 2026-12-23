# typed: false
# frozen_string_literal: true

if Rails.env.development?
  user = Identity::User.find_or_initialize_by(email: "demo@example.com")
  user.update!(password: "demo-password-1") if user.new_record?
  Imports::Source.find_or_create_by!(user_id: user.id, name: "Sofia Shop")
  8.times do |worker|
    e2e = Identity::User.find_or_initialize_by(email: "e2e-#{worker}@example.com")
    e2e.update!(password: "demo-password-1") if e2e.new_record?
  end
end
