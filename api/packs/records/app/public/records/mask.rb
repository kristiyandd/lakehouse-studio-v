# typed: strict
# frozen_string_literal: true

module Records
  module Mask
    extend T::Sig

    sig { params(email: String).returns(String) }
    def self.email(email)
      local, domain = email.split("@", 2)
      "#{local.to_s[0]}***@#{domain}"
    end

    sig { params(name: T.nilable(String)).returns(T.nilable(String)) }
    def self.name(name)
      return if name.nil?

      name.split.map { |part| "#{part[0]}***" }.join(" ")
    end
  end
end
