# typed: false
# frozen_string_literal: true

FactoryBot.define do
  factory :user, class: "Identity::User" do
    sequence(:email) { |n| "user#{n}@example.com" }
    password { "correct-horse-battery" }
  end

  factory :source, class: "Imports::Source" do
    sequence(:name) { |n| "Shop #{n}" }
    user_id { association(:user).id }
  end
end
