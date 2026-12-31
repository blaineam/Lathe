# Licence policy

What Lathe may depend on, and what it never will. Part of [the Lathe guide](README.md).

**Lathe is Apache-2.0, and every dependency it will ever take is permissive:
BSD, MIT, Apache-2.0 or MPL-2.0. No GPL. No AGPL. Ever.**

This is not a preference, it is a constraint that shapes the design, and it is
worth being explicit about because several obvious implementation choices are
ruled out by it:

- The best-known GIF optimizer is GPL-2.0-only with no library API. Lathe adds a
  quantizer in front of the system GIF writer instead.
- Several widely used metadata and PDF libraries are GPL or AGPL. Lathe uses
  system frameworks plus permissive alternatives.
- Popular video encoders are GPL. Lathe uses VideoToolbox.

A permissively licensed library may be vendored or linked statically. An
LGPL component must be **dynamically linked, as its own framework containing
nothing but that component**, behind its own product and out of the umbrella.
There is exactly one:

**LAME** (LGPL-2.0-or-later), for `LatheMP3`, because Apple ships no MP3
encoder and there is no permissive one. Its source is kept in this repository —
`Vendor/LAME/upstream`, uncompiled by SwiftPM — because it is the corresponding
source for the `lame.framework` binary that `Scripts/build-lame-xcframework.sh`
builds from it, and which `Package.swift` consumes as a binary target.
`Vendor/LAME/VENDORING.md` says why dynamic, how a user replaces the framework,
and what an app shipping it has to include.

**SVT-AV1** (BSD-3-Clause-Clear, plus the Alliance for Open Media Patent
License 1.0), for `LatheAV1`, because no Apple device encodes AV1. It is a
static binary target — permissive, so nothing requires it to be replaceable —
built from a pinned upstream tag by `Scripts/build-svtav1-xcframework.sh` and
published as a release asset. `Sources/LatheAV1/VENDORING.md` has the tag,
commit, slices and the two notices an app must carry.

**What is actually linked today: libwebp** (BSD-3-Clause, plus a patent grant),
vendored as source under `Sources/CWebP/upstream/` and compiled by SwiftPM — no
binary artifact, no `.xcframework`, no release pipeline. `Sources/CWebP/VENDORING.md`
records the pinned tag and commit, exactly which files were taken and which were
not, and the script that refreshes them. Every vendored file is byte-for-byte
upstream. `LatheImage` is the only module that links it, so a consumer that
depends on `LatheCore` or `LatheAudio` alone ships none of it.

**What is bound but not linked: CPython.** `LatheFetch` embeds a Python
interpreter, and there is no CPython in this repository — fifteen stable-ABI
symbols are resolved at run time against a framework the *application* supplies.
CPython is PSF-2.0 and the Apple build scripts are BSD-3-Clause, both permissive
and GPL-compatible. An application that embeds the framework is distributing
CPython and inherits the notice obligation; one that uses the host's interpreter
on macOS is not. `Sources/LatheFetch/VENDORING.md` has the pinned release, the
checksum and the reasoning.

**Packages a user installs at run time are outside this policy, by
construction.** `PythonPackageInstaller` distributes nothing: no wheel is
bundled, mirrored, cached or defaulted, and every install is something a user
asked for from an index they chose. Their licences bind that user, not this
package — which is exactly why the installer exists rather than a `Resources/`
directory with some wheels in it, and why the no-GPL rule above survives contact
with an ecosystem this package has no control over.

**Anything that ingests media from a URL stays out of the `Lathe` umbrella.**
Downloaders bring both licence complexity and app-store policy problems, so the
boundary is the **product list**, and `Package.swift` enforces it: such modules
are separate `.library` products and never dependencies of the `Lathe` target, so
the line cannot be crossed by accident during a refactor. `LatheFetch` is the
first module on that side of it — it is the runtime a downloader would be
written in, and contains no downloader itself.
