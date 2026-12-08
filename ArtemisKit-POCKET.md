# ArtemisKit in Pocket Floppy

Source: https://github.com/OWCramer/ArtemisKit, commit 2c626b385b8424a213c6be5d68255bf0d913acad (2026-11-01), MPL-2.0.

Left out: `Sources/artemis-cli` (a Mac tool) and `Tests`.

Files changed from the source (their changed versions are what MPL-2.0 asks to be published):
- `Package.swift`: the developer tool and test targets taken out.
- `Sources/ArtemisKit/Interpreter.swift` (2026-12-09): `script(_:)` also tries `.iet` and `.txt` when a game names a script without its extension (a player's game stopped at `no script system/macro`).
