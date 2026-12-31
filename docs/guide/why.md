# Why Lathe exists

The short answer: you can't run ffmpeg on a phone. Part of [the Lathe guide](README.md).

**An on-device media processing engine for Apple platforms.**

A lathe takes raw stock and turns it down to a target spec. That is the job here:
images, video, animation and audio, resized, recompressed and re-encoded to a
requested quality, and PDFs and comic archives edited page by page — entirely
on the device, with no subprocesses and no server round-trip.

> **Version 1.0.** The public API of every product is stable and follows
> [semantic versioning](building.md#versioning): nothing public is removed or renamed
> before 2.0. It covers media probing and an ffprobe-compatible JSON shim,
> loudness and audibility analysis, frame extraction, still and animated image
> encoding (WebP included), hardware video transcoding, CPU AV1 encoding, audio
> transcoding, MP3 encoding, tags, chapters and subtitles, PDF and comic-archive
> page editing, searchable-PDF OCR, online title and subtitle lookup, Flash
> salvage and rendering, and an embedded Python runtime for downloaders.
>
> Not in 1.0: recompressing the images *inside* a PDF or a comic archive,
> palette-optimising animations, and rewriting a still's metadata without
> re-encoding it. Each can arrive in a 1.x release without breaking anything.

## The long answer

Most media tooling on Apple platforms is a command-line binary wrapped in a
process spawn. That is fine on a desktop and impossible on iOS, where `fork`/
`exec` is not available at all. The usual answer is to port the C tools. That
answer is mostly wrong: the system frameworks already do most of the work, in
hardware, with no licence exposure — ImageIO encodes HEIC, AVIF, JPEG, PNG, GIF,
TIFF, JPEG 2000 and PDF; AVFoundation probes and thumbnails; VideoToolbox encodes
H.264 and HEVC with constant-quality control; Vision does OCR.

Lathe is the thin, well-tested layer over those frameworks, plus a small number
of permissively licensed native libraries for the gaps they leave — of which the
significant one is **WebP encode**, which ImageIO genuinely cannot do. That gap
is closed: `LatheImage` vendors libwebp as C source and writes WebP itself —
lossy and lossless, still and animated, with its metadata. It is the only third-party code compiled into
Lathe's own modules — LAME, for MP3, is a separate dynamic framework behind its own product; see
[THIRD-PARTY-NOTICES.md](../../THIRD-PARTY-NOTICES.md).

It is designed for two kinds of consumer:

- **A media-processing app** — batch recompression and format conversion over a
  large personal library, running unattended.
- **A media-archival app** — user-facing, one file at a time, where the result is
  inspected immediately and quality matters more than throughput.

Neither is assumed. Lathe knows nothing about libraries, sync, downloads or
storage; it takes a file and a target and gives you a file back.
