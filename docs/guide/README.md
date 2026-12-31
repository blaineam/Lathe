# The Lathe guide

These are the notes behind the Lathe Swift package: what each part does, why it does it that way, and the traps that were found along the way. Read them in any order.

| Page | What's in it |
|---|---|
| [Why Lathe exists](why.md) | What it covers, what it doesn't, and why porting the C tools was the wrong answer |
| [Modules](modules.md) | Every module, and exactly what each one links into your app |
| [Pictures and animations](images.md) | HEIC, AVIF, JPEG, PNG and WebP, [visually lossless](images.md#visually-lossless) quality, the `lathe-image` command, animations, and [the capability probe](images.md#the-capability-probe) with progress and cancellation |
| [Video](video.md) | Probing, frame extraction and transcoding |
| [Audio](audio.md) | Loudness, inspection, transcoding, chapters and artwork |
| [PDFs and comic archives](documents.md) | Page counting and searchable PDFs |
| [Python on the device, and yt-dlp](python-and-downloads.md) | The embedded interpreter, installing packages, and downloading |
| [Flash movies](flash.md) | Recovering what's inside a `.swf`, and rendering one with Ruffle |
| [Licence policy](licence-policy.md) | What Lathe may depend on, and what it never will |
| [Building, testing and changing Lathe](building.md) | [Toolchain](building.md#toolchain), tests, CI, versioning and the house rules |

There are samples for every module in [the documentation on the website](https://wemiller.com/apps/lathe/documentation.html), and measurements in [Benchmarks](../../Benchmarks/RESULTS.md).
