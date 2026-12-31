# Audio

Listening before touching anything. Part of [the Lathe guide](README.md).

## Loudness and audibility

`LoudnessProbe` decodes PCM through `AVAssetReader` and answers two questions
that are easy to mistake for one:

```swift
let volume = try await LoudnessProbe().meanVolumeDB(url: url)      // a measurement
let audible = try await LoudnessProbe().hasAudibleAudio(url: url)  // a decision
```

`meanVolumeDB` reports `10·log₁₀(mean(s²))` — the same statistic the familiar
command-line volume filter prints, so existing thresholds keep working. **Do not
build new logic on it.** Whole-file mean volume has a false-negative cliff on
sparse audio: ten minutes containing two seconds of speech averages about
−45 dBFS and is indistinguishable, by that number, from a file with nothing in
it. That is not a corner case — it is an ordinary phone video with one spoken
sentence in it.

`hasAudibleAudio` therefore averages nothing. It walks short windows and returns
at the first one that clears both a peak and an RMS threshold, which makes it
correct on sparse audio *and* cheaper on ordinary audio: a file with sound near
its start is decided after a fraction of a second. Only genuinely silent files
pay for a full scan, and they must, because sound can begin at 9:58.

The result type is an enum, not a `Float`, because *no audio track*, *digital
silence* and *a measurement* are three different answers and a single number can
only carry one.

## Audio inspection

`AudioInspector` answers "how long is this?" for audio, alongside `MediaProbe`
for video and `ImageInspector.totalPlaybackDuration` for animation — and reports
the facts a compression decision is actually made from:

```swift
let info = try await AudioInspector().inspect(url)
info.duration                       // seconds, exact rather than extrapolated
info.stream?.codecName              // "aac", "alac", "pcm", "mp3", "flac", "opus"
info.stream?.isLossless             // the decision everything else turns on
info.stream?.bitsPerSecond          // what a saving has to be measured against
info.chapterCount                   // non-zero means an audiobook, and see below
info.hasArtwork
```

It reads container headers only, so a nine-hour audiobook costs what a ringtone
costs. `isLossless` is matched against the CoreAudio format constants rather than
against a list of strings, and anything unrecognised is treated as *lossy* —
which is the safe direction to be wrong in, because it makes the transcoder more
cautious rather than less.

Duration is loaded with `AVURLAssetPreferPreciseDurationAndTimingKey`, which is
not a parameter: an MP3's headline duration is extrapolated from the first
frame's bitrate and is wrong by seconds on any VBR file, and a type whose job is
to be right about duration cannot offer being wrong as an option.

## Audio transcoding

`AudioTranscoder` re-encodes one audio file to AAC or Apple Lossless in an MPEG-4
container — the sibling of `ImageEncoder` and `VideoTranscoder`, with the same
`QualityTarget`, `MetadataPolicy`, `ProgressHandle` and never-leave-a-partial-file
rule.

```swift
let result = try await AudioTranscoder().transcode(
    source: flac, to: m4a, codec: .aac, quality: .quality(0.5)
)
switch result.outcome {
case .transcoded:       print(result.source.codecName, "→", result.destination!.codecName)
case let .skipped(why): print("left alone:", why)
}
```

### It refuses to re-encode lossy audio for nothing

The headline, and the default. Transcoding a 128 kbit/s MP3 to 128 kbit/s AAC
stacks a second psychoacoustic model on the first one's artefacts and routinely
produces a *larger* file that sounds worse. An optimiser that does that across a
library has made every file worse, irreversibly.

So a **lossy** source is re-encoded only when the target bitrate is at most
three-quarters of the source's, and otherwise **nothing is written at all**: the
destination is untouched, `result.output` is `nil`, and `result.outcome` carries
both bitrates and the fraction it needed. A source whose bitrate cannot be
determined is skipped too — there is no proving a saving against an unknown
number. `LossySourceRule.allow` and `.never` are the two overrides, and
`AudioTranscoder.plan(for:)` gives the whole decision without touching the disk,
for a UI that wants to show it or a queue that wants to sort by it.

A **lossless** source is the opposite case and is never governed by that rule:
that is where re-encoding wins, and where it is defensible. Lossy → Apple
Lossless is refused by default in the same way, because ALAC cannot restore what
a lossy encoder discarded — it only buys a file three to five times larger that
sounds identical.

One last guard runs after the encode, because bitrate arithmetic is a prediction
and an encoder is entitled to disagree: an output that came out **larger than the
source** is discarded and the destination left alone.

### It never upsamples

Output sample rate is `min(requested, source)` and output channel count is
`min(requested, source)`. A 22 kHz mono voice memo cannot come back as 48 kHz
stereo, which is what a fixed "everything at 48/stereo" preset does to a library
of voice memos — twice the bytes for exactly the same information. The rule holds
even against the codec: if a source's rate is below anything AAC can encode, the
transcode is refused rather than resampled upward.

### Multi-channel is preserved, and any downmix is reported

`ChannelPolicy.preserve` is the default, so 5.1 stays 5.1 and keeps its channel
layout; `.downmixToStereo` and `.atMost(n)` are opt-in. Whatever happened comes
back as `result.channels`, and the case where preservation was impossible is its
own — a multi-channel source whose layout the encoder will not accept is
`downmixedForWantOfALayout`, not silently lumped in with a downmix somebody
asked for. (Reducing 7.1 to 5.1 is a mixing decision with no single right answer,
so `.atMost(6)` against an 8-channel source becomes the stereo downmix every
decoder agrees on, reported as one.)

**`AVAssetWriterInput` raises an Objective-C exception — not a Swift error — when
a channel layout is not one its encoder accepts**, and Swift cannot catch that:
it takes the host application down. AAC does not accept every
`kAudioChannelLayoutTag_*` that describes six channels, and the tag a WAV or CAF
carries for the same six speakers frequently is not one of them. So
`AudioEncodeSupport` asks CoreAudio which layouts, sample rates and bitrates the
encoder will take — `kAudioFormatProperty_AvailableEncode*`, the same tables the
encoder consults — and translates or clamps *before* anything reaches an output
settings dictionary. Runtime-probed, per format; there is no `#available` in it
and there must never be one.

### Metadata is translated, not copied — artwork included

An MP3 carries ID3 frames, an M4A carries iTunes atoms, and `AVAssetWriter`
writes only what the destination understands: hand it an `id3/TIT2` while writing
an `.m4a` and it is dropped without a word. That is how a library ends up
transcoded, smaller and anonymous. So items already in the destination's keyspace
are passed through and everything else is reached through AVFoundation's
*common* keyspace — the one place an ID3 title and an iTunes title are the same
fact — and re-emitted under the destination's own identifier, with the cover art's
data type sniffed from its magic number so a PNG sleeve is not tagged as a JPEG.
`result.carriedArtwork` is reported separately from the item count, because it is
the one loss a user sees instantly across a whole library.

Audio artwork classifies as `MetadataClass.thumbnails`, so `.strip([.thumbnails])`
is the one policy that removes a cover; `.preserveAll` and every targeted strip
keep it.

### Chapters are carried across, and losses are counted

An audiobook's chapters are a separate text track plus a track association, not
metadata items, so the transcoder muxes a second input to carry them.
`result.preservedChapterCount` says how many arrived. Where the destination
cannot hold a chapter track, the loss is reported as
`result.droppedChapterCount` with `result.chapterLossReason`, never silently.

### Opus is refused, not substituted

AVFoundation decodes Opus and has no encoder for it on any Apple platform. Naming
an `.opus` destination is refused **by name**, with a message saying why and what
to ask for instead. Quietly writing AAC into a file the caller asked to be Opus
would be worse than refusing — the request was made for a reason. MP3 and FLAC
destinations are refused the same way and for the same reason.

> **What AVFoundation does that a bitrate looks like it should predict:**
> `AVEncoderBitRateKey` is a target under AVFoundation's default *variable* rate
> strategy, not a promise. Asked for 128 kbit/s, its AAC encoder writes a 440 Hz
> sine wave at about 30 — which is correct behaviour and makes the request a
> ceiling. The lossy-source rule therefore compares the requested ceiling against
> the source's measured rate, which errs toward *not* re-encoding; what the file
> actually came out at is read back from it and reported as
> `result.destination`.
