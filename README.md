<p align="center">
  <a href="https://wemiller.com/apps/lathe/"><img src="docs/readme/icon.png" width="128" height="128" alt="Lathe's app icon"></a>
</p>

<h1 align="center">Lathe</h1>

<p align="center"><b>Paste a hundred links. Walk away.</b></p>

<p align="center">
  <a href="https://github.com/blaineam/Lathe/releases/latest/download/Lathe.dmg"><img src="docs/readme/download.png" height="44" alt="Download Lathe for Mac"></a>&nbsp;
  <a href="https://wemiller.com/apps/lathe/"><img src="docs/readme/website.png" height="44" alt="See more on the website"></a>
</p>

<p align="center">
  <img src="docs/readme/hero.webp" width="100%" alt="A drawing of the Lathe window with three downloads: one at 68 percent, one done, and one still working">
</p>

You have a column of links in a spreadsheet and a cup of coffee. Only one of those needs you. Paste the whole column into Lathe, and it fetches everything in the background while you deal with the coffee.

Lathe is two things that share one name: a free downloader for the Mac, and the open-source media engine it runs on, which you can put in your own app.

## What the Mac app does

- **Takes them all at once.** One link or a hundred. Each gets its own row and its own progress.
- **Signs in like you do.** Browse to a page in a tab, sign in, and download from there. Only that site's cookies go along.
- **Listens to your phone.** Share a link to the Lathe shortcut on your iPhone, and the download starts on your Mac.
- **Keeps its word about Tor.** Tor is built in. If you turn it on and it isn't there, the download stops. It never quietly goes around it.
- **Passes things on.** If you have [Sami](https://wemiller.com/apps/sami/), Lathe can hand over each finished file to be made smaller.

On first run, Lathe offers to install yt-dlp and gallery-dl, the two open-source tools that know their way around websites. Please use it for things you have the right to keep.

## Get it

[Download Lathe.dmg](https://github.com/blaineam/Lathe/releases/latest/download/Lathe.dmg). It's free, needs no account, and Apple has notarized it. You need a Mac with Apple silicon and macOS 26 or later.

## For developers

Lathe the Swift package makes pictures, video, animations and audio smaller or turns them into something else, right on the device. It also edits PDFs and comic archives. There's no ffmpeg to launch and no server to call, so it works on an iPhone too. It needs iOS 17 or macOS 14.

```swift
.package(url: "https://github.com/blaineam/Lathe.git", from: "1.4.6")
```

Then add only the parts you use, such as `LatheImage` or `LatheVideo`. Good places to start:

- [The Lathe guide](docs/guide/README.md), with every module and the reasons behind it
- [Documentation with samples](https://wemiller.com/apps/lathe/documentation.html) and [benchmarks](https://wemiller.com/apps/lathe/benchmarks.html), including the rows where Lathe loses
- The notes that the source code points to: [licence policy](docs/guide/licence-policy.md), [toolchain](docs/guide/building.md#toolchain) and [visually lossless](docs/guide/images.md#visually-lossless)

## Build it yourself

You need Xcode 26 or later for the app.

```sh
git clone https://github.com/blaineam/Lathe.git
cd Lathe
swift build            # the package
./App/make-app.sh      # the Mac app, in App/build/Lathe.app
```

An app you build yourself isn't signed, so right-click it and choose Open the first time.

## Lend a hand

Bugs, ideas and pull requests are all welcome. [Open an issue](https://github.com/blaineam/Lathe/issues), or read [how to contribute](CONTRIBUTING.md) first. We keep things friendly here, and the [code of conduct](CODE_OF_CONDUCT.md) says how. For a security problem, please use **Report a vulnerability** on the Security tab.

## License

Lathe is free software under the [Apache License 2.0](LICENSE). Use it at home, at work or in an app you sell, and keep the notices with it.

The parts made by other people have [their own licenses](THIRD-PARTY-NOTICES.md). One of them, the MP3 encoder, asks for a little more, so it's a separate piece that you only get if you ask for it.

<p align="center"><sub>Made by <a href="https://wemiller.com">Blaine Miller</a>, along with <a href="https://wemiller.com/apps/">a whole family of apps</a>.</sub></p>
