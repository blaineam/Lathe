# Security Audit

- **Last audit:** 2026-12-09 (AI-assisted, Claude, iterative loop)
- **Audited commit:** 4eeb18a64a0a4dc70e2e550f13d0a53eacae3348
- **Result:** clean with accepted risks
- **Method:** see AUDIT-PROMPT.md template (checklist + fix-until-clean loop)

## Findings fixed
| # | Severity | Area | Summary | Fix commit |
|---|----------|------|---------|------------|
| 1 | Medium | Path traversal | The macOS app built download file and folder names from remote page/playlist titles replacing only `/`, and from the last URL path component, which Foundation percent-decodes (so `%2F..%2F` could become a separator). Names now go through `String.safeFileName` (no separators, `:`, control characters or leading dots, length-capped). | 4eeb18a |
| 2 | Low | Path traversal | The container extension of a format (supplied by the yt-dlp extractor, i.e. the remote site) was used to name temporary files. `MediaFormat` now keeps only short alphanumeric extensions; callers fall back to `mp4`/`bin`. Test added. | 4eeb18a |
| 3 | Low | DoS | `ZIPDirectory.extract`/`rawPayload` allocated whatever size an archive entry declared (comic/PDF inputs are untrusted). Entry sizes are capped at 1 GiB and a declared inflated size that deflate cannot produce (more than ~1032:1) is refused before allocating. Test added. | 4eeb18a |
| 4 | Low | Supply chain | A Python wheel URL supplied by the package index is now refused unless it is https (the SHA-256 check was already enforced). | 4eeb18a |
| 5 | Low | Injection | Inbox `.webloc` files accepted any URL scheme; now http/https only, like text inboxes. | 4eeb18a |
| 6 | Low | CI | All GitHub Actions (including third-party softprops/action-gh-release, used in the signing/release job) pinned to commit SHAs. | 4eeb18a |

| 7 | Low | DoS | `MP4InPlace` read an `ftyp` atom at whatever size the file declared (bounded only by file size); now refused above 1 MiB. Found by the second pass. | see git log |

Verified locally: `swift build` of the library targets and the macOS App package, plus the Doc, Wheel, installer, format-selection and fetcher test suites. gitleaks over full history reported 4 findings, all fake fixtures in Tests/LatheLookupTests/ProviderTests.swift (a dummy JWT and a sequential hex key): false positives.

## Accepted risks (do not re-raise)
- The macOS app ships `allow-jit`, `allow-unsigned-executable-memory` and `disable-library-validation` entitlements: required for the bundled CPython and user-installed pure-Python packages (documented in App/Lathe.entitlements).
- User-installed Python packages are trusted code once installed (hash-verified against the index, pure-Python only, unsafe archive members rejected); `.pth`/import-time code in a package the user chose to install is expected.
- The SOCKS proxy host is user-editable; fail-closed behavior and `socks5h` name resolution are in place.
- SvtAv1 build script clones a pinned upstream tag, not a commit hash (developer tooling, not shipped code; binaries are shipped as checksum-pinned release assets).

- LAME 3.100 (vendored, frontend/decoder parts not shipped) has old public CVEs aimed at the lame CLI and the mpglib decoder, neither of which is built; encoder only.
- SVT-AV1 v4.2.0 and Ruffle 0.6.0 are pinned (Ruffle zip SHA-256 enforced by fetch-upstream.sh, SVT binary checksum pinned in Package.swift); no advisories known to the auditor offline.

## Owner action required
- None.

## History
| Date | Commit | Passes | Result |
|------|--------|--------|--------|
| 2026-12-09 | 4eeb18a | 2 | clean with accepted risks |
| 2026-12-09 | eb1c623 | 2 (independent) | clean with accepted risks; 1 Low fixed (cheap checks only, no builds) |
