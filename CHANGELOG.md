# Changelog

## Unreleased

### Security
- `MP4InPlace`: an `ftyp` atom larger than 1 MiB is refused instead of being read into memory at whatever size the file declares.
- Second independent security audit (2026-12-09); see SECURITY-AUDIT.md. Previous fixes (safe file names, ZIP size caps, https-only wheels, SHA-pinned Actions) re-verified.
