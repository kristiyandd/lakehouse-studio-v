# typed: false
# frozen_string_literal: true

Rails.application.config.filter_parameters += [
  :passw, :secret, :token, :_key, :crypt, :salt, :certificate, :otp, :ssn, :cvv, :cvc,
  :email, :phone, :mobile, :iban, :account_number, :card_number, :national_id, :vat_id,
  /\A(first_|last_|full_|middle_|maiden_)?name\z/i,
  /\A(street|address|address_line_\d|postcode|postal_code|zip|zip_code)\z/i,
  /\A(ip|ip_address|remote_ip|bic|dob|birth_date|date_of_birth|tax_id)\z/i
]
