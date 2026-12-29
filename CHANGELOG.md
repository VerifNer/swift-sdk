# Changelog

All notable changes to this package are documented here. The format is
based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and the
package follows [Semantic Versioning](https://semver.org/) (during the alpha,
any release may break).

## [Unreleased]

### Added

- `VerifNerClient`, the client-token calls without the interface: `session()`,
  `precheck(_:document:side:onTimeout:)`, `mrzKey(_:)` and
  `verify(_:options:)`, with the same retries and timeouts as the React Native
  and Flutter SDKs (a 4xx is final, network failures and 5xx are retried, a
  busy service is waited out for about 30 s, an upload that stops moving is
  given up). Cancelling the task stops an upload. A release build refuses an
  `http://` API.
- `MrzKey` (the chip access key, from TD3 or TD1 lines) and `ChipData`, which
  never print their values.
