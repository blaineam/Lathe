# Changelog

## Unreleased

### Fixed
- A failed SWF thumbnail now says what the page's script threw, instead of only "A JavaScript exception occurred".

## 1.4.6 - 2026-12-17

### Security
- File names and extensions supplied by a remote server are made safe before anything is written, ZIP entries are size-capped, Python wheels are fetched over https only, and `.webloc` links are scheme-checked.
- The SVT-AV1 build verifies the pinned commit hash.
- `MP4InPlace`: an `ftyp` atom larger than 1 MiB is refused instead of being read into memory at whatever size the file declares.
- Second independent security audit (2026-12-09); see SECURITY-AUDIT.md. Previous fixes (safe file names, ZIP size caps, https-only wheels, SHA-pinned Actions) re-verified.
