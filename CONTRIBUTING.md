# Development

Use macOS and the Swift compiler supplied by Xcode or Command Line Tools. The build uses system frameworks and SQLite. No package download is required.

- `bash build.sh` compiles, signs, archives and verifies the app. Reusing the build number replaces the previous ZIP.
- `bash build.sh --test` exercises storage, clipboard handling and UI with temporary data and a named pasteboard.
- `bash build.sh --test --look` adds foreground window and Quick Look checks. Run in an interactive session when a focus change is acceptable.
- For certificate signing, set `CLIPSHELF_SIGN_IDENTITY` to the SHA-1 fingerprint of an installed signing identity. The default is `-` (ad hoc). Changing the signature may require granting Accessibility again.

Normal launches share history and shortcuts with other builds of ClipShelf. Use a separate macOS account for manual testing. Never attach a real clipboard database to a report.

Include the macOS version, architecture, test command and results with your change. Use synthetic examples for screenshots.

For repeat local builds, an optional `~/.config/ClipShelf/signing.conf` contains one line with the bundle ID and certificate SHA-1 separated by a space. This takes precedence over the environment. A missing configured identity stops signing. Before replacing an installation, verify the new app against the installed designated requirement.

Use `bash build.sh --release` for a separate ad hoc build in `build/Archives.noindex/Release/`. This ignores local signing configuration and the signing environment variable.
