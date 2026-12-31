# Python on the device, and downloading with yt-dlp

A whole interpreter, and what it is allowed to do. Part of [the Lathe guide](README.md).

## Running Python on device

**`LatheFetch` embeds a real CPython interpreter, and installs pure-Python
packages the user asks for.** It is a separate product; see
[Linking contract](modules.md#linking-contract) for why.

The premise is narrow and worth stating: some ecosystems are too large to
reimplement. A site-extraction library carries a couple of thousand
site-specific extractors and rewrites them as the sites change; porting that to
Swift means inheriting the churn permanently. Running the real thing does not.
Nothing in this module knows anything about downloading — it is the runtime such
a thing would run *in*.

```swift
import LatheFetch

let runtime = try PythonRuntime.bootstrap(.discovered())
print(runtime.platform.diagnosticReport)      // what this interpreter is, and cannot do

try runtime.evaluate("sum(range(10))").value.int           // 45
try await runtime.executeDetached("print('hi')")           // off the cooperative pool

let packages = PythonPackageInstaller(runtime: runtime, root: applicationSupport)
try runtime.useTrustStore(try await packages.installTrustStore())   // Python's TLS anchors

let plan = try await packages.plan(for: "gallery-dl")      // six packages; show it to someone
try await packages.install(requirement: "gallery-dl")      // and its whole dependency graph
try await packages.activate()                              // on sys.path
try runtime.importModule("gallery_dl")
```

Eight things in it are not obvious, and each is a trap that was hit:

**There is one interpreter per process, and it is never torn down.**
`Py_Initialize` runs once and `Py_Finalize` is not reliably re-entrant, so
`PythonRuntime` has **no public initialiser and no `shutdown()`** — only a static
`bootstrap` returning a shared instance. Calling it again with a different
`PYTHONHOME` throws rather than pretending to honour it. The constraint is in the
API's shape instead of in a comment someone has to find.

**Every entry point takes the GIL, and calls may arrive from anywhere.** No Swift
lock guards execution — serialising in Swift as well would defeat the
interpreter's own concurrency, since Python drops the GIL around blocking I/O,
which is exactly when a second caller should run. Concurrent calls therefore
genuinely interleave, which is why **captured output is thread-local**: two
callers printing at once must not harvest each other's lines. Only the short
hand-off of a call's source and arguments is serialised, and the lock ordering
there (handoff before GIL, never the reverse) is what keeps it from deadlocking
against a caller already inside Python.

**`PYTHONHOME` is validated before initialisation, not after.** CPython's answer
to an unfindable standard library is `Py_FatalError` and `abort()` — on a device
that is a crash report rather than an error anyone can catch. `PythonLayout`
therefore checks for the actual landmark (`lib/pythonX.Y/os.py`, the file
CPython's own path calculation looks for) and throws a catchable
`PythonError.invalidLayout` first. An empty `lib/python3.13` passes a
directory-exists check and still aborts, which is why the check is for the file.

**`sys.stdout` and `sys.stderr` are captured, not left on file descriptors 1 and
2.** Those descriptors go nowhere on a device, and print output is most of what
makes an embedded interpreter debuggable. `execute` returns what the call
printed; `drainBackgroundOutput()` returns what Python's *own* threads printed,
from a bounded buffer.

**Errors arrive as Swift errors carrying the Python traceback**, with Lathe's own
driver frame trimmed off so the trace starts at the caller's first line.
`PythonException` has `type`, `message`, the formatted `traceback`, and whatever
the code printed before it raised.

**Dependencies are resolved transitively, and markers are honoured.** "Install
gallery-dl" is six packages: it needs `requests`, which needs `urllib3`,
`certifi`, `idna` and `charset-normalizer`. `PythonDependencyResolver` walks that
graph from each wheel's own `METADATA`, picks a version satisfying every
constraint collected for each package, detects cycles, and **skips what is
already installed at a satisfying version** — reading that package's own
requirements off disk rather than assuming its subtree is fine. Environment
markers decide inclusion, which is not a detail: `requests` declares `PySocks`
and `chardet` only under extras, and a resolver that ignores `; extra == "socks"`
installs packages nobody asked for. A plan is produced **before anything is
written**, so a graph that cannot be satisfied fails with nothing installed
rather than leaving a half-set that imports until it does not. It is not a
backtracking solver and does not pretend to be: a conflict fails by name, with
the path that reached it — `nothing satisfies urllib3>=2,<2.1 (via gallery-dl →
requests → urllib3)` — because the alternative to a clear failure is a silent
wrong install.

**A compiled dependency is named, not merely detected.** The refusal below
applies to the whole graph, and it says *which* package in it was the compiled
one and how the graph got there. "A wheel was compiled" cannot be acted on;
"gallery-dl needs X, which is compiled" can.

**Python's TLS has no anchors until something gives it some.** The OpenSSL inside
an embedded CPython was built against paths that do not exist in an application
sandbox, so every Python-side HTTPS request fails certificate verification — a
safe failure, and a total one. `PythonTrustStore` solves the apparent
chicken-and-egg (fetching a CA bundle needs TLS) by noting that there isn't one:
**Swift fetches it and Python never does.** `URLSession` uses the system trust
store, so the `certifi` wheel is downloaded and hash-verified by Swift, and the
interpreter is then pointed at the bundle through `SSL_CERT_FILE`. Nothing is
vendored — a CA bundle shipped inside a library would go stale on the library's
release schedule rather than on Mozilla's. The suite asserts the part that is
easy to fake: with the store configured, an **untrusted certificate is still
rejected**, against a TLS server the tests start themselves.

**There are two calling surfaces, and which to use is a real decision.**
`execute`/`evaluate` are synchronous and block the calling thread — right when
the caller is already on a thread of its own. `executeDetached`/`evaluateDetached`
run the interpreter on a dedicated queue and are right from anything `async`,
because a long Python call on a cooperative thread starves the pool exactly as a
long encode does. Cancelling the enclosing `Task` asks CPython to raise
`KeyboardInterrupt` in the thread running the call. That request is
**cooperative and lands at a bytecode boundary**, which is documented rather than
glossed: a pure-Python loop stops in milliseconds, a C extension blocked in a
syscall does not stop at all, and Python that catches `BaseException` broadly
swallows it exactly as it swallows a user's ^C.

### PEP 730: what does not work on iOS, and is not papered over

iOS does not let a process spawn another. `os.fork` and `subprocess` raise, and a
great deal of published Python shells out — to `ffmpeg`, to `curl`, to itself.
`LatheFetch` **does not shim any of that**. What it does is make the failure
legible: `PythonException.isPlatformRestriction` is true for those cases, and the
error text says the call site has to be replaced rather than retried. An
unadorned `OSError` reads like a bug in the Python being run, and it is not one.
`PythonRuntime.platform` reports `hasFork`, `subprocessIsImportable` and
`canSpawnProcesses`, read out of the live interpreter rather than inferred from a
version.

### The installer refuses compiled wheels, on purpose

A wheel containing a `.so` is rejected at install time with the offending members
named. This is not a missing feature: iOS cannot load a dynamic library that was
not inside the signed application bundle, so a compiled extension downloaded at
run time can never be imported, by any installer. Saying so at install time
beats an `ImportError` three screens later that reads like an application bug.

`install`, `installed()`, `update` and `remove` operate on a directory laid out
exactly like `pip install --target`, so the result is legible to anyone who knows
Python packaging and nothing about Lathe. Downloads are checked against the
index's published SHA-256 **at the transport boundary**, so unverified bytes
never reach the installer at all, and a file published without a hash is refused
rather than trusted.

**Nothing installed this way is distributed by Lathe.** No wheel, no mirror, no
default set, no install-on-first-use. The user, at run time, on their own device,
from an index they chose. That distinction is the whole reason the installer
exists rather than a `Resources/` directory with some wheels in it, and it is
what keeps the [licence policy](licence-policy.md) true whatever a user installs.

### Acquisition

There is no CPython in this repository and none is downloaded to build or test
it. `LatheFetch` resolves fifteen stable-ABI symbols with `dlsym` against
whatever CPython the process has — the `Python.framework` an iOS app embeds, or
the host's framework build on macOS. `Sources/LatheFetch/VENDORING.md` records
the pinned upstream release and its SHA-256, why this route rather than a SwiftPM
`binaryTarget` (the short version: the standard library lives *beside* the
xcframework's slices, and a binary target cannot deliver it), the refresh steps,
and exactly what a consumer has to do.

## Downloading media with yt-dlp

**`LatheFetch` runs `yt-dlp` on device.** Not a reimplementation and not a
bundled copy: the real project, installed at run time by the installer above,
driven through a Swift surface shaped like the rest of the package.

```swift
let fetcher = MediaFetcher(runtime: runtime, installer: packages)

try await fetcher.install()                       // yt-dlp + yt-dlp-ejs, two pure wheels
let readiness = try await fetcher.prepare()       // wires up the JS solver
print(readiness.report)                           // and says what works here

let listing = try await fetcher.listing(for: url) // every rendition the extractor found
let selection = try FormatSelector.select(from: listing, policy: .upTo(height: 1080))
let media = try await fetcher.download(selection, from: listing,
                                       to: destination, progress: handle)
media.wasMuxed          // whether two streams were joined to make this
```

Three things make this harder than running a gallery downloader, and each has a
specific answer.

### 1. `ffmpeg` cannot be called, so the merge happens in Swift

YouTube serves high-quality video and audio as separate streams. `yt-dlp` merges
them by shelling out to `ffmpeg`, and PEP 730 removes process spawning on iOS.

The cheap answer is to constrain format selection to renditions that are already
muxed. **It is a much worse answer than it sounds, and the measurement is worth
having:** against `yt-dlp` 2026.8.19, a 4K test video returned **53 renditions
from the default client set, not one of which carried both tracks**. Forcing an
older client shape surfaces exactly one — format `18`, 360p H.264/AAC — and that
is the entire pre-muxed catalogue. The 720p progressive format this fallback used
to be worth having is gone.

So it is the floor, not the answer. `FormatPolicy.preMuxedOnly` selects it, and
`MediaFetcher.preMuxedCapableYouTubeClients` names the clients that still publish
one, because against the *default* clients a pre-muxed policy finds nothing at
all.

The real path is `StreamMuxer`: `yt-dlp` downloads the two streams separately —
one concrete format id per call, never a `+` expression, which is what keeps
`yt-dlp`'s merger unreachable — and `AVAssetWriter` joins them. **Nothing is
re-encoded.** Reader and writer are both in passthrough (`outputSettings: nil`),
so the encoded samples are written through unchanged; re-encoding a stream that
was downloaded thirty seconds ago costs time and a generation of quality in
exchange for nothing. The test asserts the codec four-character code *and the
total encoded byte count* survive, because a transcode can land on the same codec
and cannot land on the same sample sizes.

Two hazards are worth naming. Driving a two-input `AVAssetWriter` by polling
`isReadyForMoreMediaData` **deadlocks silently** — one input goes not-ready and
never returns, the writer stays `.writing` and reports no error; the fix is one
`requestMediaDataWhenReady` pump per input, as in `LatheVideo`. And an MPEG-4
file will not hold VP9 or Opus, so the pair is chosen from codecs it will hold —
otherwise the failure arrives *after* both streams have been downloaded.

### 2. YouTube needs a JavaScript runtime, and gets JavaScriptCore

Since late 2025 `yt-dlp` solves YouTube's player challenges by running a
JavaScript program in `deno`, `node`, `bun` or `quickjs` — discovered on `PATH`
and started as a subprocess. All four are unavailable here.

`JavaScriptCore` is a system framework on both platforms, needs no subprocess and
no entitlement. `LatheFetch` registers a challenge provider backed by it, so the
solver runs in a `JSContext` with a `console.log` shim and nothing else — which
is all the program wants, since it stubs its own browser globals.

**The measurement, because the JIT is not available to an ordinary iOS app.** A
~3.0 MB YouTube player plus a batch of `n` and signature challenges, on an Apple
silicon Mac:

| | |
|---|---|
| JIT enabled | ≈0.24 s |
| interpreter only | ≈1.6 s |

Seven times slower and still fine: this runs once per player per session, and
`yt-dlp` batches every challenge for an item into a single solve.
`JavaScriptEngine.benchmark` exists so the claim can be re-checked on a real
device rather than inherited from this table.

**This is the most fragile joint in the feature, and it is pinned and named.**
The provider subclasses `EJSBaseJCP`, which lives under `yt_dlp.extractor.youtube
.jsc._builtin` — a **private** module; `yt-dlp`'s own `jsc/README.md` names only
`…jsc.provider` as public. Using solely public API would mean reimplementing
several hundred lines of script sourcing, version checking, hash verification and
caching, which would go stale *silently*; subclassing the private base goes stale
**loudly, at import**. `MediaFetcherDriver.developedAgainstVersion` records the
release it was written against, and when it breaks `readiness()` reports the
solver as unavailable with the reason while everything except
signature-protected YouTube keeps working.

### 3. `pycryptodomex` is a C extension, and is never installed

`yt-dlp` prefers it for AES and falls back to its own pure-Python implementation
when it is absent — `yt_dlp/aes.py` branches on `Cryptodome.AES` and nothing hard
-requires the C module. Since iOS can never load a run-time-installed extension,
the fallback is the permanent state, and `Readiness.cryptographyBackend` reports
it so a slow AES-128 HLS decrypt is a known property rather than a mystery. The
cost beyond speed is the handful of extractors that want RSA or CMAC rather than
AES.

Note that `yt-dlp`'s own packaging already excludes `brotli` on
`sys_platform == "ios"`, and that its base `dependencies` array is **empty** —
everything is an extra. So the install is two pure-Python wheels with no
transitive graph at all.

### Installed, not bundled — and the reason is maintenance, not licence

`yt-dlp` is public domain (the Unlicense), so bundling it would be legally
unencumbered. It is installed anyway because **`yt-dlp` breaks weekly**: sites
change their players and their token schemes, and a copy inside an application is
stale the day it ships and staler every day after — with an App Store review
cycle standing between a user and a fix that was not the application's.
Installing it means the fix is thirty seconds away, through the same code path
that installed it.

Bundling remains legitimate for an offline-first consumer, and is supported:
`PythonPackageInstaller.install(wheel:named:verifying:)` takes bytes already in
memory, so an application can ship a wheel in its bundle and install it with no
network. What it buys is a first launch that works on a plane; what it costs is
that the copy goes stale, and on these sites stale means broken. **This is the one
place the treatment differs from `gallery-dl`, and the difference is maintenance,
not licence.**

### What a download guarantees

Every byte goes into a working directory beside the destination, and the
destination is written exactly once — by a move, or by the muxer. A cancellation,
a network failure or a crashed extractor leaves the destination as it was found:
absent, or, when retrying over an existing file, intact rather than truncated.
Cancellation is carried on the progress callback's return value, the same
contract `ProgressSink` already has, which makes `yt-dlp` raise its own
`DownloadCancelled` and unwind through the paths it already has for a user
pressing `^C`.
