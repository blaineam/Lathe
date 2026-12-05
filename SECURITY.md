# Security

Lathe opens files other people made, such as images, video, audio, PDFs and comic archives, so careless parsing matters here.

## How to report a problem

Please report it privately, so it can be fixed before anyone can misuse it:

1. Open this repository's **Security** tab.
2. Choose **Report a vulnerability**.
3. Tell us what you found, how to reproduce it, and which version or commit you tested.

Please do not open a public issue or share details elsewhere until a fix is out. Please leave real
personal data, passwords and keys out of the report; made-up examples are plenty.

## What to expect

- A reply within a few days.
- A fix as quickly as we can make a safe one.
- Credit in the release notes, unless you would rather stay unnamed.

## What is in scope

- **Parsing untrusted files:** crashes, runaway memory or time, or bad output from images, video, audio, PDFs and archives. A comic archive with strange paths is a good example.
- **LatheFetch:** the installer that fetches Python packages. It deliberately refuses compiled code and unsafe archive members; a way around those refusals is exactly what we want to hear about.
- **Vendored and bound dependencies:** anything in `Vendor/` or in `THIRD-PARTY-NOTICES.md` with a known problem.
- **The Lathe Mac app and the release path:** signing, notarization, and what is attached to a release.
- **Privacy:** Lathe works on the device, with no subprocesses and no server. Anything that breaks that promise is a bug.

## What is not in scope

- Someone who already has full control of the device.
- Output differences between versions; the output is not part of the compatibility promise.

## Supported versions

Only the latest release gets security fixes. Please update before reporting, if you can.

Thank you for helping keep people's files safe.
