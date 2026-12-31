# Building, testing and changing Lathe

Everything for a day under the hood. Part of [the Lathe guide](README.md).

## Requirements

- iOS 17+ / macOS 14+
- Swift 6.0 toolchain (Xcode 16+)

### Toolchain

The package declares `swift-tools-version: 6.0` rather than the 5.9 minimum, so
it builds in the **Swift 6 language mode**. `Sendable` correctness across the
progress and cancellation seam is the whole point of that seam, and having the
compiler check it beats having a reviewer check it.

Tests use **Swift Testing** (`import Testing`) rather than XCTest: parameterised
cases via `arguments:` are a much better fit for "assert this property for every
image format", and the capability suite leans on it heavily.

### Building

```sh
swift build
swift test
```

> If your checkout lives on a network or synced volume, codesigning the test
> bundles can fail with `resource fork, Finder information, or similar detritus
> not allowed`. Build to local disk instead:
> `swift build --scratch-path /tmp/lathe-build`.

Nothing has to be fetched or installed first — including for `LatheFetch`, which
binds CPython at run time rather than at build time. Two environment variables
change what the suite covers:

```sh
LATHE_FETCH_NETWORK_TESTS=1 swift test     # also exercise PyPI. Off by default.
LATHE_PYTHON_HOME=/path/to/framework/Versions/3.13 \
LATHE_PYTHON_LIBRARY=/path/to/libpython3.13.dylib swift test   # pin an interpreter
```

The interpreter tests run against whatever CPython the machine has — Xcode's own
`Python3.framework` is the last-resort fallback, so in practice they run
everywhere — and record a **known issue naming the reason** when there is none,
rather than failing or quietly passing.

## Tests

**No binary media is committed to this repository.** Every clip the suite needs —
solid-colour and split-colour video at a known size and frame rate, tracks of
silence, of a continuous tone, and of 0.2 s of tone inside a minute of silence,
AAC files at a known bitrate with iTunes tags and cover art, multi-channel PCM
with a real channel layout, plus audio-only and deliberately-not-media files — is
synthesised at run time by `AVAssetWriter` and `AVAudioFile`. Fixture properties are therefore known by
construction rather than measured from a file somebody once made, and there is
nothing whose provenance has to be explained. A machine that cannot generate a
given clip records a known issue naming the reason instead of quietly passing.

Anything asserting about **size** uses deterministic white noise rather than a
tone, and the reason is a bug this caught: a sine wave is the easiest signal a
psychoacoustic model will ever meet, so AVFoundation's AAC encoder writes one at
a quarter of the bitrate it was asked for. A size test built on a tone measures
the encoder's opinion of sine waves. The AAC fixtures also pin
`AVEncoderBitRateStrategyKey` to constant, so a fixture's bitrate is what it was
told to be rather than a ceiling it may come nowhere near.

The document fixtures go one step further and write their **ZIP archives by
hand**, stored-method, with a real CRC per entry. Asking the system to zip a
folder cannot reliably produce the members that matter — a `__MACOSX/._page.jpg`
resource fork, a bare directory entry, a deliberately corrupt page — and those
are exactly what the page-counting rules are about, so the archives contain
precisely what each test claims they contain. The same goes for the PDFs: a
`/Rotate` of 90 on a page whose MediaBox origin is `(36, 72)` is not something
`CGPDFContext` can even express, so those pages are written with Core Graphics
and rotated with PDFKit.

The Python suite follows the same rule with the same reasoning. **No wheel is
committed either**: the archives it needs — a pure one, one with a `.so` in it
whose filename claims otherwise, one with a `../` member, one that is ZIP64 by
its sentinel — are assembled byte by byte at run time, stored-method, with a real
CRC per entry. No packaging tool will produce those on request, and they are
precisely what the installer's refusals are about. The interpreter tests need no
fixture at all; they need a CPython, and say so when there is none.

## Continuous integration

`.github/workflows/ci.yml` builds and tests for macOS and the iOS Simulator, and
prints the discovered capability table for each — so the encode-support matrix is
regenerated per platform on every run instead of being maintained by hand.

Two things in it are resolved at run time rather than hard-coded, for the same
reason: both rot. The simulator destination is chosen from
`xcrun simctl list devices available`, and the Xcode scheme from
`xcodebuild -list -json` — preferring a `-Package` scheme, falling back to the
package's own name. The raw scheme listing is printed unconditionally, so a
failure on a future runner image can be diagnosed from the log without a rerun.

`.github/workflows/release.yml` builds the Lathe Mac app from `App/` on a `v*`
tag, signs it with a Developer ID, notarizes it, and attaches `Lathe.dmg` and
its checksum to the GitHub release.

## Versioning

Lathe follows [semantic versioning](https://semver.org) from 1.0.0:

- **Patch** releases fix bugs.
- **Minor** releases add API and capabilities. Nothing public is removed or
  renamed, and existing calls keep their meaning.
- **Major** releases may break API, and say how in the release notes.

Output is not part of that promise: a minor release may produce smaller files
or different bytes for the same input. `LatheVersion.engine` changes whenever it
does, so a cache keyed on `JobDescriptor.jobID()` notices.

Depend on a major version:

```swift
.package(url: "https://github.com/blaineam/Lathe.git", from: "1.0.0")
```

## Contributing

Rules for anything that lands here:

1. **No version gating for codec capability.** Probe at runtime and degrade.
2. **No GPL or AGPL dependencies**, direct or transitive.
3. **A third-party dependency comes with a `VENDORING.md`** — whether it is
   vendored as source, linked, or bound at run time: the pinned version, how it
   is acquired and why that route, what a consumer has to do, a refresh script,
   and its licence reproduced in `THIRD-PARTY-NOTICES.md`.
4. **Network ingest gets its own product** and never joins the `Lathe` umbrella.
   See [Linking contract](modules.md#linking-contract).

## Licence

Apache-2.0. See [LICENSE](../../LICENSE).
