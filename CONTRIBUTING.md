# Contributing to ScanDrop

A useful scanner report describes the model, firmware, macOS version, delivery route and what happened. Distinguish a device discovered in settings from a PDF received in the inbox. Please omit serial numbers, addresses, real scans, file paths and network credentials.

## Try a change

1. Build with `./scripts/run.sh` and use **Overview → Trial Run**.
2. For work involving files, use a separate empty library and synthetic PDFs. Quit other copies first. Create an isolated library with `SCANDROP_HOME="$(mktemp -d)" .build/ScanDrop.app/Contents/MacOS/ScanDrop`. The library persists until you remove it. macOS preferences and installed model files are shared.
3. Keep the original unchanged. Check the searchable copy, page order, duplicate handling and the action recorded in History as applicable.
4. Run `swift format lint --strict --recursive Sources` and `SCANDROP_BUILD=release ./scripts/run.sh --build-only`. Include the actual checks and any unavailable hardware in your pull request.

Keep changes focused. Document user-visible strings in all four language folders. Follow [the design guide](DESIGN.md) and use only redistributable assets. Never attach a real document or library database to an issue.
