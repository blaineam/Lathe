# Flash movies

The web of 2003, in a jar. Part of [the Lathe guide](README.md).

## SWF capture, and what it honestly cannot do

`SWFCapture` recovers the standard media embedded in an Adobe Flash `.swf`.

```swift
let report = try SWFCapture().extract(movie, to: outputDirectory)
print(report.summary)
// intro.swf: SWF 6, zlib (CWS), 550×400, 240 frames at 12.00 fps —
// recovered 14 images, 2 sounds. 612 tag(s) were left behind; see omissions.

report.verdict        // .mediaRecovered / .vectorOrScriptOnly / …
report.omissions      // what was found and not written, and why
report.tagCensus      // every tag code seen, named where the spec names it
```

**It does not play, render or convert a Flash movie, and no amount of further
work on this module would get there.** That is the first thing to say, because
it is the thing people want from a `.swf`. A SWF's animation is vector artwork
driven by a display list: rendering one frame means shape records in four tag
versions, morph shapes interpolated between two definitions, a depth-ordered
display list with transforms, colour transforms, clipping, blend modes and
filters, and a rasteriser with a non-zero winding rule. That is a renderer, and a
renderer is a project measured in person-years — Ruffle does it, and Ruffle is
very large. Much Flash content has no fixed timeline to render at all, because it
is *driven by ActionScript* in one of two unrelated virtual machines; executing
untrusted bytecode from a dead platform inside somebody's photo application is
not a feature with a defensible risk story at any price.

So this does the tractable thing, which is also most of what anybody actually
wants out of an old SWF: **the art and the audio somebody put into it.** Those
are stored as ordinary files inside a tag stream that can be walked without
understanding one thing about Flash.

| Tag | Result |
|---|---|
| `DefineBits` + `JPEGTables` | `.jpg`, reassembled from the two halves |
| `DefineBitsJPEG2` | `.jpg`, `.png` or `.gif` — whatever it really held |
| `DefineBitsJPEG3` / `JPEG4` | `.png`, the JPEG composed with its alpha channel |
| `DefineBitsLossless` / `2` | `.png`, decoded from five possible pixel layouts |
| `DefineSound` (MP3 / PCM) | `.mp3` / `.wav` |
| `SoundStreamBlock` (MP3) | one `.mp3` **per timeline**, sprites included |
| `DefineBinaryData` | the embedded file, named by what its bytes actually are |

Each of those has a trap, and the traps are the work. `DefineBits` holds JPEG
scan data whose Huffman tables live in a *different tag*, and the join that works
drops the tables' `EOI` and the image's `SOI` — concatenating them gives a
two-image stream ImageIO refuses. Flash's own authoring tool wrote a bogus
`FFD9 FFD8` pair at the **front** of JPEG payloads, so a naive extractor produces
`.jpg` files that will not open. `DefineBitsJPEG3` carries its transparency in a
separate zlib block, and writing the JPEG alone yields a correct-looking
rectangle where a cut-out sprite belongs — the worst available failure, because
nothing about it looks broken. `PIX24` is **four** bytes per pixel, not three.
Lossless rows are padded to a 32-bit boundary, which is invisible at widths that
are multiples of four and shears the image at every other width. A `DefineSound`
MP3 is preceded by two bytes; a `SoundStreamBlock` MP3 by four.

**What it will not do is guess.** `ZWS` (LZMA) files are refused *by name*, with
the reason: a SWF's LZMA body is a raw LZMA1 stream, Apple's `COMPRESSION_LZMA`
is the xz container — a buffer it produces begins `FD 37 7A 58 5A 00` — and there
is no way to present one to the other. Adding an LZMA library would breach the
licence policy, and hand-writing a range decoder would add exactly the class of
bug this module is otherwise arranged to avoid, so the error tells you to
decompress the file elsewhere and hand back an `FWS`. Adobe ADPCM, Nellymoser and
Speex audio, and Sorenson H.263, VP6 and Screen video, are reported with their
codec named and not written: a hand-rolled decoder that is subtly wrong produces
a file full of noise that still opens, which looks like success. Tag codes
outside the published specification are reported **by number** and never given a
name on a guess.

**The verdict is the point of the report.** An empty asset list has three
completely different meanings, and only one of them is a dead end:

```swift
switch report.verdict {
case .mediaRecovered:             // files are in the folder
case .mediaFoundButUnrecoverable: // it has audio; it is ADPCM
case .vectorOrScriptOnly:         // it is a cartoon. You need a renderer.
case .unrecognisedContent:        // tags outside the specification
case .empty:                      // valid, and has nothing in it
}
```

`inspect` does all of the same work and writes nothing, so a file of unknown
provenance can be vetted before it is allowed to create anything.

**Hostile input is the design assumption**, because a `.swf` is a binary file
from a platform nobody patches any more. Every length in the file is a claim that
is checked before it is acted on, every read is bounds-checked, the cursor cannot
move backwards, sprite recursion is depth-bounded (stack exhaustion is not a
catchable error in Swift — it is a crash in the host app), and `SWFLimits` caps
every allocation the file could otherwise size: a bitmap's dimensions are two
`UInt16`s, so a malformed tag can ask for 65535 × 65535, which is sixteen
gigabytes. A malformed file produces a thrown `LatheError`, never a crash and
never a loop. One distinction inside that: **broken framing is fatal and broken
contents are not** — once a declared length does not fit, everything after it is
noise presented as data, but a single bitmap that fails to inflate says nothing
about the next tag, so it is recorded as a malformed omission and the file still
gives up its other eleven images.

## Rendering a Flash movie, with Ruffle

The section above says a renderer is out of scope, and it is — **writing** one
is. `LatheSWFRender` does not write one. It bundles
[Ruffle](https://github.com/ruffle-rs/ruffle), which is a mature Flash Player
compiled to WebAssembly, runs it in an offscreen `WKWebView`, and captures the
frames it draws.

```swift
let render = try await SWFRenderer().render(movie, to: frames)

try AnimatedImageWriter().write(              // → GIF, APNG, HEICS
    render.frames, to: gif, format: .gif,
    delays: .framesPerSecond(render.framesPerSecond))

try await FrameVideoWriter().write(           // → H.264 / HEVC
    render.frames, to: mp4, frameRate: render.framesPerSecond)
```

**Thumbnails, in bulk.** For a library of movies where one picture each is all
that is wanted, `SWFThumbnailer` plays each movie only as far as a chosen
position, keeps the latest frame that is not a flat colour (a preloader's blank
first frame is skipped), and writes it in any format `ImageEncoder` can — WebP
by default:

```swift
let outcomes = try await SWFThumbnailer().thumbnails(
    of: movies, into: folder,
    options: SWFThumbnailOptions(format: .webp, longestSide: 480,
                                 position: .seconds(1.5)))
```

A movie Ruffle cannot play comes back as `.failed` with a sentence saying why;
it never stops the rest of the batch. The cost of a thumbnail is its position,
because capture is real time (below).

**It stops at frames on purpose.** The output is a `FrameSequence` and a frame
rate, which is exactly what `AnimatedImageWriter`, `FrameVideoWriter` and
`FrameDocumentWriter` already take — so this module writes no encoder of its own
and gains GIF, APNG, HEICS, H.264, HEVC, PDF and CBZ for free.

This does **not** replace `SWFCapture`. Extraction pulls out the embedded JPEGs
and MP3s at original quality with no WebView, no WebAssembly and nothing
executed, and works on files Ruffle refuses. Rendering re-rasterises the movie
as pixels and works on files with no embedded media at all — which is to say, on
exactly the files extraction reports as `.vectorOrScriptOnly`. Neither answers
the other's question.

**Capture is real time. A thirty-second movie takes about thirty seconds.**
Ruffle is an emulator playing at wall-clock speed and there is no public way to
step its clock, so frames are *sampled* from a live performance rather than
rendered on demand. If the machine cannot keep up, the recording is **decimated,
not slowed** — playback carries on regardless, so the missed frames are content
that is simply gone and the result plays back fast.
`SWFRenderResult.achievedFramesPerSecond` and `.keptUp` report that rather than
hiding it.

Frames are read from Ruffle's `<canvas>` rather than with
`WKWebView.takeSnapshot(with:)`. Snapshotting photographs the *view*: it wants
the view onscreen, returns images in the display's scale factor rather than the
movie's, and goes through the window server every frame. Reading the canvas —
copied through a 2D canvas and scaled from device pixels back to the movie's
size — gives the pixels Ruffle drew, with no compositor round trip.

**The thing to know about hosting it:** WebKit suspends rendering updates for
content it considers not visible — which includes the offscreen window this
renders in — and `requestAnimationFrame` is the casualty. Ruffle's own player
loop runs on that callback, so left alone the movie would not advance. The
render host page races every frame request against its own 60 Hz clock, and
creates WebGL contexts that keep their picture between draws, so an invisible
render still plays and still reads back.
`SWFRenderResult.renderingUpdatesObserved` says which clock carried it.

Ruffle **is committed to this repository** — five files from the pinned v0.6.0
release, byte-identical to upstream's, 14.8 MB — and it is the one binary
artifact in the package. It has to be: SwiftPM gives an application only the
resources in the package, so anything fetched at development time would reach
no application at all. `Sources/LatheSWFRender/fetch-upstream.sh --verify`
checks every file against its recorded SHA-256. The suite plays a synthesised
movie through it and checks every captured frame. Ruffle is dual-licensed Apache-2.0 or MIT — the same licence as Lathe, with nothing to
reconcile — and it is a clean-room implementation containing no Adobe code. See
`Sources/LatheSWFRender/VENDORING.md` and `THIRD-PARTY-NOTICES.md`.
