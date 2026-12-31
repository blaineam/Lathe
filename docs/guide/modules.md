# Modules, and what each one links

Take only the pieces you need. Part of [the Lathe guide](README.md).

## Module map

| Module | Contents |
|---|---|
| **`LatheCore`** | Shared vocabulary: error taxonomy, progress and cancellation, job identity, resize arithmetic, metadata policy, quality targets, logging. No codecs, no I/O. `BulkRun` runs many jobs at once inside a `ResourcePool` whose lanes are **per workload class**, not one number — a machine with 24 cores has no more video encoders than one with 4. *Reads a plain URL as well as a file.* `MediaSource` accepts `file`, `http` and `https`. Video and audio are **streamed** — AVFoundation reads a remote container by range request, so probing a two-hour film costs kilobytes — and a remote comic archive is counted from its index with two range requests. Formats whose readers need a file (ImageIO, PDFKit) are staged to a bounded temporary download. This reads the URL it is given and never goes looking for one; discovering media inside a web page is `LatheFetch`, which a store build can leave out. |
| **`LatheImage`** | Still images. The runtime capability probe lives here. Encode (including WebP, via vendored libwebp) with aspect-fit downscale and a metadata policy, animated images from stills, frame/animation inspection. |
| **`LatheVideo`** | Probe, thumbnail and frame extraction, hardware transcode with a quality target. Chapters are preserved, on the video track. |
| **`LatheDoc`** | Documents. Page counting for PDF and CBZ, searchable-PDF OCR (Vision), page editing — reorder, remove, insert, merge — for both formats, PDFs and comic archives built from frames, and its own ZIP reader and writer. Builds on `LatheImage`. |
| **`LatheAudio`** | Audio. Inspection (duration, codec, bitrate, lossless-or-not), loudness and audibility analysis, and transcoding to AAC or Apple Lossless with a rule against pointless re-encoding. Chapters are preserved through a transcode: a chapter list is a separate text track plus a track association, not metadata, so carrying it needs a second muxed input. |
| **`LatheMeta`** | Metadata: reading and editing what a file *says about itself* — iTunes-style atoms (MP4/M4V/M4A/MOV), EXIF/IPTC/XMP stills, PDF document attributes — in one normalised model. Injection never re-encodes the media, and on an MP4-family file it can be done **in place**: `MetadataWriter.write(_:inPlaceAt:)` rewrites the `moov` atom alone, crash-safe at every step, so a tag change on a film is a few megabytes written rather than the film copied; `canWriteInPlace(at:)` says in advance whether a file takes that path, and anything else falls back to the passthrough export. ID3v2 is read (v2.2/2.3/2.4) and written (v2.4) by this module's own parser, so an MP3 tag edit copies the audio rather than re-muxing it. **Subtitles:** SubRip and WebVTT parsed from hostile input (BOM, CRLF, legacy encodings, bad timings), written into MP4/M4V/MOV as selectable `tx3g` tracks with language, title, forced and SDH flags — several languages per file, video and audio copied untouched — and extracted back to SubRip. **Chapters:** `ChapterWriter` writes, replaces or removes a chapter list in MP4/M4V/MOV/M4A — audio-only included — by the same sample-for-sample remux, and a tag edit keeps the chapters a passthrough export would drop. Depends on `LatheCore` alone. |
| **`LatheLookup`** | Online metadata: TMDb for film and television, OpenSubtitles for subtitles, each with the **user's own API key** — none ships here. `SubtitleInstaller` searches for a film's subtitles, downloads the best per language, and writes them into the file. Includes the filename parser that turns a release name into a searchable title and year, which needs no key at all. Separate from `LatheFetch`: this fetches a synopsis for a file you already have, not the file. |
| **`LatheMP3`** | MP3 encoding, via LAME. **LGPL — the only non-permissive code in Lathe**, which is why it is its own product and is not in the umbrella: naming it takes on the obligation, and not naming it proves you have not. LAME is linked as its own **dynamic** `lame.framework` (the `LAME` binary target, built from the source in `Vendor/LAME` by `Scripts/build-lame-xcframework.sh`) so an app can let it be replaced; `LatheMP3` itself stays static, so its errors are the same `LatheError` as everyone else's. Apple ships no MP3 encoder on any platform, so there is no permissive alternative. See `Vendor/LAME/VENDORING.md` for what an app shipping it must include. |
| **`LatheAV1`** | AV1 encoding into MP4, via SVT-AV1 (BSD-3-Clause-Clear, with the AOMedia patent licence). **Its own product and not in the umbrella**: no Apple device encodes AV1 in hardware, so this is a CPU encoder several megabytes large that only an app offering AV1 should carry. Scales to a maximum displayed size, carries rotation and colour, keeps HDR at 10 bits, passes audio through, and writes atomically. SVT-AV1 is a static binary target built by `Scripts/build-svtav1-xcframework.sh` and published as a release asset; see `Sources/LatheAV1/VENDORING.md`. |
| **`Lathe`** | Umbrella. `import Lathe` re-exports `LatheCore`, `LatheImage`, `LatheVideo`, `LatheDoc`, `LatheAudio` and `LatheMeta` — and none of the products below it, nor `LatheLookup`, `LatheMP3` or `LatheAV1`. |
| **`LatheSWF`** | **Not in the umbrella.** Salvage for Adobe Flash `.swf`: walks the tag stream and recovers the embedded JPEG, PNG, GIF, MP3 and PCM, with a manifest naming what was found *and what was left behind*. It does not render vector art and does not execute ActionScript, and says so. A hand-written parser for hostile input, which is why it is opt-in by product. |
| **`LatheSWFRender`** | **Not in the umbrella.** The other half of Flash: plays a `.swf` with a bundled WebAssembly build of **Ruffle** inside a `WKWebView` and captures the frames — vector art, timeline and ActionScript included — handing back a `FrameSequence` the composers assemble. Capture is real time. It interprets untrusted bytecode, so it is opt-in by product. |
| **`LatheFetch`** | **Not in the umbrella.** An embedded CPython interpreter — lifecycle, the GIL, captured output, tracebacks as Swift errors — an installer for pure-Python packages the *user* acquires at run time, and a `yt-dlp` surface on top of both: format listing and selection, download with progress and cancellation, and an `AVAssetWriter` mux that stands in for the `ffmpeg` call iOS forbids. Network ingest, so it is opt-in by product. |

Import the umbrella for convenience, or a single module to keep your binary
small: `import LatheImage` links no PDF or video code. `import Lathe` links no
Python at all, and that is a standing guarantee rather than today's arrangement.

```swift
import Lathe

print(Lathe.capabilityReport)   // what this system can actually encode
```

### Linking contract

**Every module is its own product.** Depend on the ones you use:

```swift
.product(name: "LatheImage", package: "Lathe")   // stills only
.product(name: "LatheVideo", package: "Lathe")   // probing, thumbnails, transcode
.product(name: "Lathe",      package: "Lathe")   // the six media modules, via one import

.product(name: "LatheFetch", package: "Lathe")   // embedded CPython — NOT in the umbrella
.product(name: "LatheSWF",   package: "Lathe")   // Flash salvage — NOT in the umbrella
.product(name: "LatheSWFRender", package: "Lathe") // Flash *rendering* — NOT in the umbrella
```

The `Lathe` umbrella product is **media processing only, permanently**. Modules
that ingest media from the network — downloaders, in-app browsers — will ship as
separate products and are deliberately excluded from it, so an app that wants
none of that code can guarantee it has none by choosing a product, rather than by
auditing a transitive import graph after every version bump.

**`LatheFetch` is the first of those, and it is the case the rule was written
for.** It is a `.library` product of its own; it is *not* among the `Lathe`
target's dependencies, and adding it there would hand an embedded interpreter to
every existing consumer of the umbrella in a routine version bump. The
consequences of depending on it are real and worth choosing deliberately:

- it binds a CPython interpreter, which your application supplies and embeds;
- it fetches from a package index on the user's behalf, which is network
  activity an App Store reviewer will ask about;
- it makes third-party Python code executable in your process.

None of that belongs to an app that recompresses photographs, and the product
list is how such an app proves it has none of it.

`LatheFetch` depends on `LatheCore` — for the logging subsystem, so one predicate
still filters the whole package out of a host's logs — and on nothing else in
this package. The dependency runs in that direction only: `import LatheCore`
links no Python.

**`LatheSWF` is the second, and it is kept out for a different reason.** Not
licence, and not network: it is the only module in this package that walks an
untrusted binary container **by hand**. Everything else here hands bytes to
Apple's own frameworks, which are hardened and patched by somebody else; this
one parses tag codes, declared lengths, bit-packed fields and recursive sprites
belonging to a format whose last security update was a very long time ago, in
files that come from wherever surviving Flash files come from. That is real
attack surface, and an application that never opens a `.swf` should be able to
prove it links none of it by naming its products. It is also not media
*processing*: it is one-way salvage, and what it produces — a folder of JPEGs and
MP3s — is an input to the other modules rather than an output of one.

**`LatheSWFRender` is the third, and the one to weigh hardest.** It bundles
Ruffle — a Flash Player compiled to WebAssembly — and runs it over a
user-supplied file inside a `WKWebView`. That means **interpreting untrusted
ActionScript on the user's device**. It happens inside WebKit, which is the
sanctioned place for exactly that; nothing is fetched at run time; and the host
WebView refuses navigation to any scheme but its own, so a movie calling `getURL`
cannot make it fetch anything. It is still a judgement an App Store submission
should make deliberately rather than inherit, and this page is not the place
that judgement gets made. It also costs about 15 MB of bundled resource (about
5 MB of an App Store download) and needs WebKit, neither of which `LatheSWF` does. Depending on `LatheSWF` alone
ships none of it.
