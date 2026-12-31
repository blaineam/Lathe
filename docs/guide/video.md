# Video

Reading, cutting stills from, and re-encoding video. Part of [the Lathe guide](README.md).

## Media probing

`MediaProbe` reads a file's container headers through `AVURLAsset` and returns a
structured `MediaInfo` — duration, per-track codec, coded *and* display
dimensions, frame rate, bit rate, sample rate, channel count — with no
subprocess and no decoding, so probing a four-hour film costs what probing a
four-second clip costs.

```swift
let info = try await MediaProbe().probe(url: url)
if info.hasVideoTrack, !info.isEmptyAsset { … }
```

Two things it refuses to do: guess a frame count (counting frames is not free,
and an estimate presented as a measurement is worse than nothing), and treat
"the asset opened" as "this is media". A still image or an empty container comes
back as a `MediaInfo` with `isEmptyAsset` set, which is a fact to branch on
rather than an error to catch.

`MediaInfo.ffprobeJSON()` re-emits the same facts in the shape
`ffprobe -show_format -show_streams -of json` produces. It is a **compatibility
shim**, for replacing a subprocess prober as one reviewable change without also
rewriting whatever already parses its output. The numeric-looking fields that
ffprobe emits as JSON *strings* — `duration`, `bit_rate`, `size`, `sample_rate` —
are strings here too, because every parser written against ffprobe expects them
to be, and "helpfully" emitting numbers is a breaking change in somebody else's
decoder.

## Frame extraction

`FrameExtractor` pulls one frame out for a person to look at, or as numbers for
an algorithm:

```swift
try await FrameExtractor().thumbnail(from: video, to: jpeg, atSeconds: 5, maxWidth: 512)
let hashInput = try await FrameExtractor().grayscaleFrame(from: video, atSeconds: 5, size: 32)
```

The thumbnail path applies the track's rotation, never upsamples, picks its
format from the destination's extension and checks that format against the
capability probe **before** creating anything — so an unwritable format fails as
`encodeUnavailable` instead of leaving a 0-byte file that looks like a success.

The grayscale path returns exactly `size * size` bytes with no row padding,
verified before it returns. That check is there because a `vImage_Buffer`'s
`rowBytes` is padded more often than not, and an extractor that copies
`rowBytes × height` looks correct, passes a smoke test on a conveniently-sized
frame, and returns garbage on everything else.

## Video transcoding

`VideoTranscoder` re-encodes one video: codec, quality target, aspect-fit
downscale, metadata policy and audio disposition, in a single pass.

```swift
let result = try await VideoTranscoder().transcode(
    source: clip, to: smaller,
    codec: .hevc, quality: .quality(0.55),
    resize: .longestSide(1080), metadata: .stripLocation
)
print(result.usedHardwareAcceleration, result.rateControl, result.audio)
```

`AVAssetReader` decodes, VideoToolbox encodes, `AVAssetWriter` muxes — and the
encoder is driven **directly** rather than through `AVAssetWriterInput`'s output
settings. That is the decision the rest follows from: an
`AVVideoCompressionProperties` dictionary cannot set a constant quality on every
codec, cannot reach a property newer than AVFoundation's convenience keys, and —
the decisive one — offers no way to read back whether a hardware encoder was
actually used. Owning the `VTCompressionSession` makes all three available, and
the result type reports them instead of asserting them.

**Quality is a quality, not a bitrate.** `QualityTarget.quality(0...1)` maps to
`kVTCompressionPropertyKey_Quality`, which is `API_AVAILABLE(macos(10.8),
ios(8.0))` — constant-quality video encoding is reachable at this package's
deployment floor and needs no recent OS.
`QualityTarget.constantQualityFactor(_:)` maps to the newer
`kVTCompressionPropertyKey_ConstantQualityFactor`, which is **probed rather than
version-gated**: the session is asked, through
`VTSessionCopySupportedPropertyDictionary`, whether it knows the key, and where
it does not the same number is applied to `Quality` instead. Either way
`VideoTranscodeResult.rateControl` says which one ran, so a fallback is visible
rather than silent. `QualityTarget.lossless` is refused outright — VideoToolbox
has no lossless H.264 or HEVC mode, and quietly re-reading "do not re-encode" as
"re-encode at maximum quality" would be the worst possible answer.

**B-frames stay on.** `kVTCompressionPropertyKey_AllowFrameReordering` is true by
Apple's default and is set explicitly here anyway, in both directions, because
the well-known failure is a transcoder that turns it off and never mentions it —
a double-digit bitrate cost at equal quality that reads as "VideoToolbox is just
worse". What the session actually negotiated is read back and reported.

**No `AVVideoComposition`, for anything.** Not for rotation and not for
resizing. A composition is the obvious way to scale through a reader/writer pair
and it routes every frame through the compositor, which flattens the source and
drops Dolby Vision's per-frame metadata before the encoder is ever reached. A
`VTPixelTransferSession` between decode and encode does the scale instead, and
the track's rotation is *carried* as the writer input's `transform` rather than
baked into pixels — so a portrait video stays portrait without a pixel moving.
Colour primaries, transfer function and matrix travel from the source's format
description onto the encoder, and an HDR source is decoded into a 10-bit buffer
rather than an 8-bit one. None of that makes this a Dolby Vision-preserving
transcode; a re-encode regenerates the bitstream. The claim is narrower and
checkable: nothing in this path throws the colour information away before the
encoder sees it.

**It never enlarges, and it never leaves a partial file.** The size comes from
`ResizeTarget.resolve(from:)` — clamped to the source, resolved against the
*displayed* size and mapped back onto the stored axes — and is then rounded down
to even dimensions, because 4:2:0 chroma cannot represent an odd one. The whole
transcode is written to a sibling temporary file that is moved into place only
after the writer reports `.completed` and the file is non-empty, so a
cancellation or a codec failure leaves the destination exactly as it was.

**Audio is passed through, not re-encoded.** Where the destination container
accepts the source's audio as it stands — asked of the writer, not looked up in
a table — the encoded samples are copied across untouched. Re-encoding AAC to
AAC is a second generation of loss bought for nothing when what was asked for is
a smaller *video* track. Where the container refuses it, the track is decoded and
re-encoded to AAC rather than dropped, and `VideoTranscodeResult.audio` says
which happened.

Progress is measured rather than animated: the fraction is the current frame's
presentation time over the asset's duration, reported from the pump that reads
the frames, so cancel latency is one frame rather than one file.

Two platform findings the suite pins:

- **`ConstantQualityFactor` is not CRF.** The name suggests the inverted 0–51
  scale of the familiar command-line encoders; Apple's key is `0.0...1.0` with
  1.0 the *best* quality, per its own header. Lathe's `QualityTarget` documents
  it as CRF semantics and that wording is now wrong; the mapping here follows
  the header, not the name.
- **Driving two writer inputs by polling `isReadyForMoreMediaData` deadlocks.**
  The video input goes not-ready part way through and never recovers, while the
  writer's status stays `.writing` and reports no error at all. One
  `requestMediaDataWhenReady` pump per input is the shape that works, and the
  failure it replaces is worth naming because it is completely silent.
