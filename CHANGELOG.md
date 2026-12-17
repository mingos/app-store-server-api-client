## [Unreleased]

## [0.2.0] - 2026-12-17

### Security

- `Utils::Decoder.decode_jws!` now rejects data whose certificate chain does not lead to the Apple root certificate.
  Previous versions ignored the result of the check, so forged data was accepted.
  It raises `JWT::VerificationError`.

### Changed

- Allow jwt 3.x and retriable 4.x / 5.x
- `HttpClient#request_with_retry` takes `retriable_options:` instead of separate retry arguments

### Fixed

- Fix random `UnauthorizedError` (401). Bearer tokens expired in exactly 60 minutes, the limit allowed by Apple, and were
  rejected depending on small clock differences. They now expire in 20 minutes by default.
- Raise `AppStoreServerApi::Error::InvalidResponseError` instead of `JSON::ParserError` when an error response is not JSON

## [0.1.1] - 2025-02-19

- Add `Client#get_all_subscription_statuses`

## [0.1.0] - 2025-02-14

- Initial release
