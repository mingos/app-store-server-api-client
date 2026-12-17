# frozen_string_literal: true

# These specs need neither network access nor App Store credentials.
# bundle exec rspec spec/offline_spec.rb
RSpec.describe 'AppStoreServerApi (offline)' do
  decoder = AppStoreServerApi::Utils::Decoder

  def build_cert(name, key, issuer: nil, issuer_key: key, oid: nil, ca: true, not_after: Time.now + 3600)
    cert = OpenSSL::X509::Certificate.new
    cert.version = 2
    cert.serial = rand(1..1_000_000)
    cert.subject = OpenSSL::X509::Name.parse("/CN=#{name}")
    cert.issuer = issuer ? issuer.subject : cert.subject
    cert.public_key = key
    cert.not_before = Time.now - 7200
    cert.not_after = not_after
    factory = OpenSSL::X509::ExtensionFactory.new
    cert.add_extension(factory.create_extension('basicConstraints', ca ? 'CA:TRUE' : 'CA:FALSE', true))
    cert.add_extension(OpenSSL::X509::Extension.new(oid, OpenSSL::ASN1::Null.new(nil).to_der)) if oid
    cert.sign(issuer_key, 'SHA256')
  end

  def new_key = OpenSSL::PKey::EC.generate('prime256v1')

  let(:root_key) { new_key }
  let(:intermediate_key) { new_key }
  let(:leaf_key) { new_key }
  let(:leaf_oid) { decoder::LEAF_CERT_OID }
  let(:intermediate_oid) { decoder::INTERMEDIATE_CERT_OID }
  let(:leaf_not_after) { Time.now + 3600 }
  let(:root) { build_cert('root', root_key) }
  let(:intermediate) do
    build_cert('intermediate', intermediate_key, issuer: root, issuer_key: root_key, oid: intermediate_oid)
  end
  let(:leaf) do
    build_cert('leaf', leaf_key, issuer: intermediate, issuer_key: intermediate_key, oid: leaf_oid, ca: false,
                                 not_after: leaf_not_after)
  end
  let(:payload) { { 'productId' => 'item', 'signedDate' => Time.now.to_i * 1000 } }
  let(:chain) { [leaf, intermediate, root] }
  let(:headers) { { x5c: chain.map { |cert| [cert.to_der].pack('m0') } } }
  let(:jws) { JWT.encode(payload, leaf_key, 'ES256', headers) }

  describe 'Decoder.decode_jws!' do
    context 'when the chain leads to the trusted root' do
      before { allow(decoder).to receive(:apple_root_certs).and_return([root]) }

      it 'returns the payload' do
        expect(decoder.decode_jws!(jws)).to eq payload
      end

      it 'rejects a payload signed by another key' do
        forged = JWT.encode(payload, new_key, 'ES256', headers)
        expect { decoder.decode_jws!(forged) }.to raise_error(JWT::VerificationError)
      end

      context 'with a leaf certificate that has expired' do
        let(:leaf_not_after) { Time.now - 1800 }

        it 'rejects data signed after the expiry' do
          expect { decoder.decode_jws!(jws) }.to raise_error(JWT::VerificationError, /expired/)
        end

        it 'accepts data signed before the expiry' do
          payload['signedDate'] = (Time.now.to_i - 3600) * 1000
          expect(decoder.decode_jws!(jws)).to eq payload
        end
      end

      context 'with a leaf certificate issued for another purpose' do
        let(:leaf_oid) { nil }

        it 'rejects it' do
          expect { decoder.decode_jws!(jws) }.to raise_error(JWT::VerificationError, /not for signing/)
        end
      end

      context 'with an intermediate certificate issued for another purpose' do
        let(:intermediate_oid) { nil }

        it 'rejects it' do
          expect { decoder.decode_jws!(jws) }.to raise_error(JWT::VerificationError, /not for signing/)
        end
      end
    end

    it 'rejects a chain that does not lead to the Apple root' do
      expect { decoder.decode_jws!(jws) }.to raise_error(JWT::VerificationError, /Certificate verification failed/)
    end

    it 'rejects missing or broken certificates' do
      [{}, { x5c: [] }, { x5c: %w[a b c] }].each do |broken|
        forged = JWT.encode(payload, leaf_key, 'ES256', broken)
        expect { decoder.decode_jws!(forged) }.to raise_error(JWT::VerificationError)
      end
    end
  end

  describe 'Client#generate_bearer_token' do
    it 'generates a token signed with the private key' do
      client = AppStoreServerApi::Client.new(private_key: leaf_key.to_pem, key_id: 'KEY', issuer_id: 'ISSUER',
                                             bundle_id: 'com.myapp.app', environment: :sandbox)
      claims, token_headers = JWT.decode(client.generate_bearer_token, leaf_key, true, algorithm: 'ES256')
      expect(claims).to include('iss' => 'ISSUER', 'bid' => 'com.myapp.app', 'aud' => 'appstoreconnect-v1')
      expect(token_headers).to eq('alg' => 'ES256', 'kid' => 'KEY', 'typ' => 'JWT')
    end
  end

  describe 'Client default token lifetime' do
    it 'stays well below the 60 minutes limit' do
      client = AppStoreServerApi::Client.new(private_key: leaf_key.to_pem, key_id: 'KEY', issuer_id: 'ISSUER',
                                             bundle_id: 'com.myapp.app')
      claims, = JWT.decode(client.generate_bearer_token, leaf_key, true, algorithm: 'ES256')
      expect(claims['exp'] - claims['iat']).to eq 1200
    end
  end

  describe 'HttpClient#request_with_retry' do
    let(:http_client) { AppStoreServerApi::Utils::HttpClient.new }

    it 'retries connection errors, starting from base_interval' do
      intervals = []
      allow_any_instance_of(Object).to receive(:sleep) { |_, seconds| intervals << seconds }
      calls = 0
      allow(http_client).to receive(:request) do
        calls += 1
        raise Faraday::ConnectionFailed, 'failed' if calls < 3

        :ok
      end

      expect(http_client.request_with_retry(url: 'https://example.com')).to eq :ok
      expect(calls).to eq 3
      expect(intervals.size).to eq 2
      expect(intervals).to all(be < 2)
    end
  end

  describe 'Error.handle_error' do
    def response(status, body) = instance_double(Faraday::Response, status: status, body: body)

    it 'maps an error code to its class' do
      body = '{"errorCode":4040010,"errorMessage":"Transaction id not found."}'
      expect { AppStoreServerApi::Error.handle_error(response(404, body)) }
        .to raise_error(AppStoreServerApi::Error::TransactionIdNotFoundError, 'Transaction id not found.')
    end

    it 'raises InvalidResponseError when the body is not a JSON object' do
      ['<html></html>', '', nil, '[]'].each do |body|
        expect { AppStoreServerApi::Error.handle_error(response(503, body)) }
          .to raise_error(AppStoreServerApi::Error::InvalidResponseError)
      end
    end
  end
end
