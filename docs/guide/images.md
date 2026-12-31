# Pictures and animations

Making pictures smaller without anyone noticing. Part of [the Lathe guide](README.md).

## Still-image encoding

`ImageEncoder` re-encodes one still: format, quality, aspect-fit downscale and
metadata policy, in a single pass.

```swift
let result = try await ImageEncoder().encode(
    source: heic, to: jpeg,
    format: .jpeg, quality: .quality(0.7),
    resize: .longestSide(2048), metadata: .stripLocation
)
```

Four things it refuses to get wrong, each of which is a way this goes wrong in
practice rather than in theory:

**It never enlarges.** The obvious implementation sets
`kCGImageDestinationImageMaxPixelSize`, which upsamples without complaint when
the number exceeds the image — so a "cap the longest edge at 2048" batch turns a
300-pixel avatar into a blurry 2048-pixel one and reports success. That key is
not used anywhere in this package. The size is resolved through
`ResizeTarget.resolve(from:)`, which clamps to the source, and the scaling path
is entered only when the result is strictly smaller.

**It never leaves a 0-byte file.** The format is checked against `EncodeSupport`
before anything is created, and the encode runs into a temporary file that is
moved into place only after `Finalize` succeeds. An unsupported format, a
cancellation or a codec failure therefore leaves the destination exactly as it
was — including leaving a *previous* file intact, which an in-place encode does
not.

**It never silently rotates a photo.** Re-encoding is the classic way to do that,
in two directions: drop the tag and the picture lands on its side, apply it *and*
keep it and the picture is rotated twice. `OrientationStrategy` makes the choice
explicit and implements both — and whether a destination format can carry the tag
at all is **probed at runtime**, not assumed. That is not a stylistic echo of the
capability probe; the first version of this code had a hand-written table saying
PNG could not carry an orientation, and current ImageIO writes one into the
`eXIf` chunk and reads it straight back. A format that turns out not to keep the
tag gets the rotation baked into its pixels instead of losing it.

Size arithmetic runs against the **displayed** size, not the stored one. A
portrait photo stored landscape with a rotation tag is the everyday case, and
fitting a box against the stored axes gives a differently *shaped* result from
the one the caller drew on screen.

**Metadata is written, not inherited.** `CGImageDestinationAddImageFromSource`
carries the source's metadata across implicitly, which makes a strip policy a
list of things somebody remembered to delete — and anything the source carried
that nobody thought of travels by default. For a feature whose whole purpose is
removing data, that is the wrong default. `CGImageDestinationAddImage` writes only
what it is handed, so `.stripAll` is provable by construction. (The other call,
`CGImageDestinationCopyImageSource`, copies encoded data through *without*
re-encoding. That is the right tool for "strip GPS and touch nothing else", and
it is not in Lathe 1.0. Asking this
encoder for `QualityTarget.lossless` is refused rather than reinterpreted —
**except for WebP**, where libwebp has a genuine lossless coder and `.lossless`
selects it.)

One thing no policy may remove is the orientation: dropping it does not
anonymise a picture, it rotates it.

Three platform findings the suite pins. The first two are the reason quality 1.0
deserves suspicion:

- **Quality 1.0 is not lossless.** On HEIC it still quantises, and re-encoding an
  already-compressed source at 1.0 routinely produces a *larger* file. The
  encoder honours the request, logs when the output grew, and reports both byte
  counts so a caller can keep the smaller file.
- **ImageIO's AVIF encoder rejects a quality of exactly 1.0** — `Finalize`
  returns false and writes nothing, while 0.999 encodes fine and every other
  lossy format accepts 1.0. Lathe does not clamp it silently; it fails, with an
  error that names the cause, and leaves no file.
- **ImageIO writes odd-sized AVIF that only Apple can read.** A small odd-sized
  picture is coded padded, so libavif — the decoder in Chrome and Firefox —
  shows 601 × 400 as 602 × 400; once ImageIO tiles the picture into a `grid`,
  libavif refuses any odd dimension as an invalid grid. Even dimensions decode
  exactly at every size tried, so an AVIF encode loses its last column and/or
  row: a crop, never a rescale, taken from the picture as displayed (a rotated
  source is baked upright first). `ImageFormat.requiresEvenDimensions` names
  the rule, and the visual comparison crops its reference to match rather than
  charging the encode for a one-pixel stretch.

### WebP, written by Lathe rather than ImageIO

ImageIO reads WebP and cannot write it. `EncodeSupport` proves that rather than
asserting it — `org.webmproject.webp` *is* advertised by
`CGImageDestinationCopyTypeIdentifiers()` and then refuses to produce a
destination, which is the whole reason the probe attempts an encode instead of
reading the advertised list. So `LatheImage` writes WebP itself, through libwebp
vendored as C source (see [THIRD-PARTY-NOTICES.md](../../THIRD-PARTY-NOTICES.md) and
`Sources/CWebP/VENDORING.md`).

It is the same call — same `QualityTarget`, `ResizeTarget`, `MetadataPolicy`,
progress, result type, and the same never-enlarge and never-a-partial-file rules:

```swift
try await ImageEncoder().encode(source: png, to: webp, format: .webp, quality: .lossless)
```

The probe was not taught to lie to make this work. `imageIOEncodableFormats` is
still exactly what ImageIO demonstrated and `destinationTypeIdentifier(for:)` is
still nil for WebP; `canEncode` answers "will this package write me one" and
`backend(for:)` says which encoder would. ImageIO wins ties, so the day it gains
a WebP encoder the routing switches on its own.

Two consequences worth knowing before you choose WebP as an output format:

- **`.lossless` is real**, and round-trips every pixel. It is also frequently
  *smaller* than lossy on synthetic images — a generated gradient measures 92
  bytes lossless against 702 lossy — so "lossless costs bytes" is a fact about
  photographs, not about WebP.
- **Metadata goes through libwebp's muxer.** EXIF and XMP live in WebP's
  extended `VP8X` container, which only the muxer writes, so the same
  policy-filtered properties ImageIO would get are serialised into `EXIF` and
  `XMP ` chunks instead (ImageIO writes the EXIF block, on a throwaway 1x1 JPEG,
  so there is one EXIF serialiser in the package rather than two). The
  orientation tag survives and ImageIO reads it back, so `.preserveTag` is
  honoured for WebP; `.stripLocation` removes the GPS IFD *and* the IPTC place
  names that ImageIO mirrors into XMP. An image with nothing to say gets a
  simple WebP with no chunks. No ICC profile is written — pixels are converted
  to sRGB on the way in, which is what an untagged WebP means.
- **Animated WebP is written too**, by libwebp's `WebPAnimEncoder` — see
  [Animations](#animations-from-stills) below. It is read by ImageIO, timing
  included; no demuxer is vendored.

## Visually lossless

A fixed quality is either wasteful or damaging, depending on the picture: a
busy photograph hides compression that a smooth sky shows. `QualitySearch`
decides per file instead. It encodes at the top of a range, then halves the
range, and keeps the lowest setting whose result still passes a
`VisualThreshold`.

```swift
if let result = try await ImageEncoder().encodeVisuallyLossless(
    source: photo, to: out, format: .heic) {
    print(result.quality, result.similarity.overall)
}
```

**What "looks the same" means here.** `VisualComparison` draws both pictures
at the candidate's displayed size and computes SSIM. Luma is compared at full
resolution and colour at half, which is about the eye's colour acuity and exactly
what 4:2:0 codecs keep. The worst 32 × 32 region is bounded separately, so a
local blemish fails even when the average passes. `.visuallyLossless` asks for
0.99 overall and 0.97 in the worst region. Pictures over 12 MP are compared
downscaled to 12 MP.

It is still lossy. It is a measurement, not a guarantee, and the search assumes
fidelity rises with the setting, which real encoders nearly but not always do.

## From a shell: `lathe-image`

The same encoder as a command, for the batch jobs a person would otherwise
script against the library. It is a thin wrapper: every decision about pixels
above is the library's, so a run from the shell behaves exactly as Sami does.

```sh
swift build -c release --product lathe-image
# Every JPEG under photos/ to AVIF beside it, each at the lowest quality whose
# result cannot be told apart from it, metadata stripped, six at a time:
find photos -name '*.jpg' | .build/release/lathe-image --metadata strip --jobs 6 -
```

AVIF is the default format and the visually lossless search the default
quality. `--quality` fixes the setting instead; `--min-ssim`,
`--min-region-ssim` and `--range` tune the search; `--max-side` downscales,
never up; `--output-dir` with `--base` mirrors a tree somewhere else;
`--only-if-smaller` discards an output that grew. One JSON object per input
goes to standard output — status, bytes in and out, the chosen quality and its
SSIM — and a summary to standard error. `lathe-image --help` lists the rest.

**What the search finds on pictures that are already compressed.** Measured
re-encoding a photography site's JPEGs. At the strict default threshold, AVIF
is often *larger* than its source, because staying within 0.99 SSIM of a JPEG
means reproducing the JPEG's own artefacts. At 0.97 overall and 0.92 in the
worst region — the same side by side at full size — 1,600–2,400 px photographs
came out a median 15–18 % smaller and about one in ten still grew; 9,000–22,000
px panoramas came out 35 % smaller; flat app icons downscaled for a 30 px slot
came out 99 % smaller. libaom (`avifenc`) at the same SSIM lands within a few
per cent of ImageIO, so this is the source, not the encoder. About one panorama
in five never passes the worst-region bound at any quality, in either encoder —
a flat region where the source's own noise is the structure being compared — so
a batch that must convert everything needs a second pass with
`--min-region-ssim 0` and a floor under `--range`.

**Video.** `VideoQualitySearch` cuts a few short clips with a passthrough
export, runs the caller's encode on those at each candidate, and compares
frames. A setting passes only if every compared frame does. The caller then
encodes the whole video once. The encode is a closure, so the same search
drives a hardware quality or an SVT-AV1 bitrate.

## Frame and animation inspection

`ImageInspector` answers "how many frames, does it play, and for how long" from
a file's headers, without decoding anything.

```swift
let info = try ImageInspector().inspect(url)
info.isAnimated      // true only if the frames carry timing
info.frameCount      // every frame, animated or not
info.duration        // seconds, ONE pass, nil for a still
info.frameDelays     // per frame, in order
info.loopCount       // 0 means forever; nil means the container does not say
```

**`isAnimated` is not `frameCount > 1`**, and that is the whole point. A
multi-page TIFF reports a count above one and does not play; so does a HEIC
burst. A one-frame GIF sits in an animated container and is a still. So the test
is *more than one frame **and** the frames carry per-frame delay metadata* —
each animated format keeps its delay under its own key, and a container with
none has no notion of when to show the next frame. A present-but-zero delay
still counts as timing: zero is a real GIF idiom meaning "as fast as possible".

Three things that produce a wrong *number* rather than an error, each handled:

- **A zero delay is not zero time.** Summing zeros reports 0.0 seconds for a file
  that visibly plays. Delays at or under 11 ms become 100 ms — the classic
  browser rule. The clamp is applied here rather than taken from ImageIO because
  ImageIO's own clamp is not uniform: its GIF and WebP floors are 100 ms and its
  APNG floor is 50 ms, so the same animation would change duration on transcode.
- **Loop count is not duration.** `duration` is one pass, which is what "how long
  is this clip" means and what `MediaProbe` means by a duration for video and
  audio. `totalPlaybackDuration` multiplies, and is nil for a forever loop.
- **Delays are per frame.** They are returned as an array, because dividing a
  total by a count assumes a uniform frame rate that animations do not have.

Nothing is decoded: `kCGImageSourceShouldCache: false` on every read, so asking
about a 200 MB file costs the price of its headers. And "not an image" is an
error, never `false` — a corrupt file and a still are different answers.

## Animations from stills

`AnimatedImageWriter` is the reverse of frame extraction: a directory of
numbered stills becomes one GIF, APNG, animated WebP or HEICS.

```swift
let frames = try FrameSequence.contentsOfDirectory(stills)
try AnimatedImageWriter().write(frames, to: out, format: .webp,
                                delays: .perFrame([0.1, 0.25, 0.1]), loopCount: 0,
                                quality: .lossless)
```

Delays are clamped exactly as `ImageInspector` clamps them on the way back, the
loop count is a file property (`0` is forever), and frames of different sizes
are fitted onto one canvas with transparent margins. Whether a format can be
written as an animation is `EncodeSupport.canEncodeAnimated(_:)`; AVIF is
refused because ImageIO gives it nowhere to keep a delay.

GIF, APNG and HEICS go through ImageIO. **WebP goes through the vendored
`WebPAnimEncoder`**, which stores only the rectangle that changed between frames
and so beats the GIF on size. Its differences are stated, not hidden: `.lossless`
is honoured; consecutive identical frames are merged into one longer frame, so
the result's `frameCount` is the file's, not the request's; a loop count above
65535 is refused; and when a smaller frame's transparent margin exists only
through disposal, the `VP8X` alpha flag is set so that ImageIO — which reads the
file back, delays and all — decodes the margin as transparent rather than black.

## The capability probe

**The capability probe is real, and it is the piece everything else depends on.**

```swift
if EncodeSupport.shared.canEncode(.avif) {
    // encode AVIF
} else if let fallback = EncodeSupport.shared.firstSupported(of: [.heic, .jpeg]) {
    // degrade
}
```

Two things make it worth reading the source of:

**It never branches on OS version.** Not once, and the rule is enforced by
convention rather than by hope — there is no `#available` anywhere in
`EncodeSupport.swift`. Which OS first shipped encode support for a given format
is hard to establish from documentation, differs between device and simulator,
and rots. AVIF is the sharp case: it has no `UTTypeAVIF` constant in any Apple
SDK, so it can only be named by the raw string `"public.avif"`, and its
availability floor is not discoverable from headers at all. Asking the system is
cheaper and cannot be wrong.

**It asks by attempting, not by reading a list.** The obvious implementation is
`CGImageDestinationCopyTypeIdentifiers()`. That list is advisory: it has been
observed to advertise types that then fail at destination creation. So the probe
calls `CGImageDestinationCreateWithData` against a scratch buffer for each
candidate — the same call the real encode path makes — and caches the result.
Where the advertised list and reality disagree, the gap is exposed as
`overReportedTypeIdentifiers` and printed by the test suite.

The other finished piece is **progress and cancellation** (`LatheCore`), built on
one primitive: a callback whose **return value is the cancellation signal**.

```swift
let result = try await LatheWork.run(reporting: sink) { progress in
    for (index, unit) in units.enumerated() {
        try progress.checkpoint(LatheProgress(stage: "encode",
                                              unitIndex: UInt64(index),
                                              unitCount: UInt64(units.count)))
        try encode(unit)
    }
    return output
}
```

No separate cancel token, no shared atomic at the call site — every progress tick
is automatically a cancellation checkpoint. `Task` cancellation is wired into it,
and the work body runs on a dedicated queue rather than the cooperative pool,
because a long blocking encode on a cooperative thread starves the pool and can
deadlock unrelated actors.

Cancel latency is **one work unit**, stated rather than hidden: most native media
libraries do not poll for cancellation internally, so a unit boundary is the
honest granularity.
