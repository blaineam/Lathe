# Contributing to Lathe

Lathe is an on-device media processing engine for Apple platforms: it resizes, recompresses and re-encodes images, video, animation and audio, and edits PDFs and comic archives, with no subprocesses and no server. Thank you for thinking about helping. Small fixes, bug reports and good questions are all welcome.

## Before you start

- Please read our [Code of Conduct](CODE_OF_CONDUCT.md). Be kind; assume good intent.
- For anything bigger than a small fix, please **open an issue first** so we can talk about the approach
  before you spend a week on it.
- Found a security problem? Do not open a public issue. Follow [SECURITY.md](SECURITY.md) instead.

## Build and test

You need Xcode with a Swift 6 toolchain (iOS 17 and macOS 14 are the minimums). Nothing has to be installed first.

```sh
swift build
swift test
```

Test files are made at run time, so please do not commit binary media. If your checkout sits on a synced volume and signing the test bundles fails, build to local disk with `swift build --scratch-path /tmp/lathe-build`. `LATHE_FETCH_NETWORK_TESTS=1 swift test` also exercises the network installer. The Mac app lives in `App/` (`swift build --package-path App`).

## Style

CI runs `swift format lint --recursive --strict Sources Tests TestSupport`, so please run `swift format` before you push. Tests use Swift Testing (`import Testing`). [The guide](docs/guide/building.md#contributing) has the house rules: probe codecs at run time instead of gating by version, no GPL or AGPL dependencies, every third-party dependency needs a `VENDORING.md` and a notice in `THIRD-PARTY-NOTICES.md`, and network ingest stays in its own product.

## Proposing a change

1. Fork the repository and make a branch.
2. Keep the change focused: one idea per pull request, with the tests that go with it.
3. Run the checks above, then open a pull request that says what changed and why.

## License of your contribution

Contributions are accepted under the project's [Apache License 2.0](LICENSE), as described in section 5 of that license. By opening a pull request you confirm that you wrote the change, or have the right to submit it.

## Reporting a bug

Open an issue and tell us what you did, what you expected, what happened instead, and your version and
device or system. A screenshot or log helps. Please leave personal data out of it.

Thanks again. We are glad you are here.
