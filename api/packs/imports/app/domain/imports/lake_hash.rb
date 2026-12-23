# typed: strict
# frozen_string_literal: true

module Imports
  class LakeHash
    extend T::Sig

    SEPARATOR = "\u001F"

    sig { params(external_id: String, digest: String).returns(Integer) }
    def self.row_hash(external_id, digest)
      Digest::SHA256.hexdigest("#{external_id}#{SEPARATOR}#{digest}")[0, 15].to_s.to_i(16)
    end

    sig { void }
    def initialize
      keys = Rails.application.key_generator
      @digest_key = T.let(keys.generate_key("lake-digest-key", 32), String)
      @customer_key = T.let(keys.generate_key("lake-customer-key", 32), String)
    end

    sig { params(digest: String).returns(String) }
    def digest(digest)
      OpenSSL::HMAC.hexdigest("SHA256", @digest_key, digest)
    end

    sig { params(user_id: Integer, email: String).returns(String) }
    def customer(user_id, email)
      OpenSSL::HMAC.hexdigest("SHA256", @customer_key, "#{user_id}#{SEPARATOR}#{email}")
    end

    sig { params(external_id: String, digest: String).returns(Integer) }
    def row(external_id, digest)
      self.class.row_hash(external_id, digest(digest))
    end
  end
end
