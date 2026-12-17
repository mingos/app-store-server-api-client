# frozen_string_literal: true
require 'openssl'
require 'jwt'

module AppStoreServerApi
  module Utils
    module Decoder
      module_function

      # Extensions Apple puts in the certificates that sign App Store data
      LEAF_CERT_OID = '1.2.840.113635.100.6.11.1'
      INTERMEDIATE_CERT_OID = '1.2.840.113635.100.6.2.1'

      # Decode a signed JWT
      # @param [String] jws The signed JWT to decode
      # @return [Hash] The decoded payload
      # @raise [JWT::DecodeError] if the signature or the certificate chain is invalid
      def decode_jws!(jws)
        payload, = JWT.decode(jws, nil, true, {algorithm: 'ES256'}) do |headers, unverified_payload|
          verified_public_key(headers['x5c'], unverified_payload['signedDate'])
        end

        payload
      end

      # Verify the x5c certificate chain (leaf, intermediate, root) up to the Apple root certificate
      # @param [Array<String>] x5c Base64 encoded DER certificates
      # @param [Integer, nil] signed_date UNIX time in milliseconds. The certificates must be valid
      #   at this time, so that data signed before a certificate expired can still be decoded.
      # @return [OpenSSL::PKey::EC] public key of the leaf certificate
      # @raise [JWT::VerificationError] if the chain is invalid
      def verified_public_key(x5c, signed_date = nil)
        unless x5c.is_a?(Array) && x5c.size == 3 && x5c.all?(String)
          raise JWT::VerificationError, 'x5c header must contain 3 certificates'
        end

        leaf, intermediate, = x5c.map {|cert| OpenSSL::X509::Certificate.new(cert.unpack1('m'))}

        store = make_apple_cert_store
        store.time = Time.at(signed_date / 1000) if signed_date.is_a?(Integer)

        unless store.verify(leaf, [intermediate])
          raise JWT::VerificationError, "Certificate verification failed: #{store.error_string}"
        end

        unless cert_extension?(leaf, LEAF_CERT_OID) && cert_extension?(intermediate, INTERMEDIATE_CERT_OID)
          raise JWT::VerificationError, 'Certificate is not for signing App Store data'
        end

        leaf.public_key
      rescue OpenSSL::X509::CertificateError => e
        raise JWT::VerificationError, "Invalid certificate: #{e.message}"
      end

      def cert_extension?(cert, oid)
        cert.extensions.any? {|extension| extension.oid == oid}
      end

      def decode_transaction(signed_transaction:)
        decode_jws! signed_transaction
      end

      def decode_transactions(signed_transactions:)
        signed_transactions.map do |signed_transaction|
          decode_transaction signed_transaction: signed_transaction
        end
      end

      def apple_root_certs
        Dir.glob(File.join(__dir__, 'certs', '*.cer')).map do |filename|
          OpenSSL::X509::Certificate.new File.binread(filename)
        end
      end

      def make_apple_cert_store
        apple_cert_store = OpenSSL::X509::Store.new
        apple_root_certs.each do |cert|
          apple_cert_store.add_cert cert
        end

        apple_cert_store
      end

    end
  end
end
