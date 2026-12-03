# FrogNotes

A small hand-writing application for note management, focusing on usability and customization.

## Features (planned/integrated)
- **Editor**: A document editor with support for various page types.
- **File Manager**: Organize your notes in folders and move them as you wish.
- **Localization**: Multi-language support (i18n). Currently only German and English.
- **Platforms**: Android and Linux are the main targets. Windows works; macOS and iOS build but get
  little testing. Web is not supported yet (`.bnf` files use 64-bit integers, which dart2js can't read).

## Downloads

Releases on the [Releases page](https://github.com/AgentLageos/frognotes/releases) contain:
- **Android**: `.apk`
- **Linux** (x64, glibc 2.39 or newer): `.tar.gz`; unpack it and run `frognotes/frognotes`
- **Windows** (x64): `.zip`; unzip it and run `frognotes\frognotes.exe`. Unsigned, so SmartScreen warns on the first start.

An unsigned iOS `.ipa` for sideloading can be built manually in GitHub Actions (**Actions > ios > Run workflow**).
It isn't attached to releases.

## Building from source

1. Install [Flutter](https://docs.flutter.dev/get-started/install) (CI uses the version in `FLUTTER_VERSION` in
   `.github/workflows/build.yml`) and [Rust](https://rustup.rs). The renderer in `rust/` is compiled by cargokit
   as part of every Flutter build.
   - Android: also add the Rust targets:
     `rustup target add aarch64-linux-android armv7-linux-androideabi x86_64-linux-android`
   - Linux: also install `clang cmake ninja-build pkg-config libgtk-3-dev liblzma-dev libstdc++-12-dev`
     (Debian/Ubuntu package names).
2. Clone the repository:
   ```bash
   git clone https://github.com/AgentLageos/frognotes.git
   ```
3. Download pdfium (prebuilt, pinned and checksummed; used for PDFs) and install dependencies.
   On macOS this also prepares pdfium for iOS and macOS builds (the app needs iOS 17 / macOS 13):
   ```bash
   tool/fetch_pdfium.sh
   flutter pub get
   ```
4. Run the app:
   ```bash
   flutter run
   ```

## Documentation
- [Architecture](docs/architecture/README.md): overview and diagrams of the Rust renderer, the Dart ↔ Rust bridge, documents and storage, the editor UI and the app shell.
- [`.bnf` file format](docs/bnf-format.md)
- [Renderer design history](docs/renderer-design.md): decisions, measurements, failed attempts.
- [Roadmap](ROADMAP.md)

## Libraries Used
This project utilizes several open-source packages, including:
- [Flutter Riverpod](https://pub.dev/packages/flutter_riverpod) - State Management
- [Shared Preferences](https://pub.dev/packages/shared_preferences) - Local data storage
- [Path Provider](https://pub.dev/packages/path_provider) - File path management
- [File Picker](https://pub.dev/packages/file_picker) - File selection
- [Permission Handler](https://pub.dev/packages/permission_handler) - Permission management
- [Intl](https://pub.dev/packages/intl) - Localization
- [flutter_rust_bridge](https://pub.dev/packages/flutter_rust_bridge) - Dart ↔ Rust bindings for the renderer
- [pdfium](https://pdfium.googlesource.com/pdfium/) via [pdfium-binaries](https://github.com/bblanchon/pdfium-binaries) - PDF rendering. pdfium (BSD-3-Clause) contains further libraries under permissive licenses (MIT, BSD, Apache-2.0, zlib, libpng, Boost, Unicode, FreeType License); all texts are in [`assets/licenses/pdfium/`](assets/licenses/pdfium) and on the app's license page (Settings → About).
  Portions of this software are copyright © The FreeType Project (www.freetype.org). All rights reserved.
  This software is based in part on the work of the Independent JPEG Group.
- [Image Picker](https://pub.dev/packages/image_picker) - Image import
- [archive](https://pub.dev/packages/archive) - Zip archives
- [flutter_colorpicker](https://pub.dev/packages/flutter_colorpicker) - Colour picker
- [Package Info Plus](https://pub.dev/packages/package_info_plus) - App version info

A full list of all licenses can be found within the app under **Settings > About > Open Source Licenses**.

## License
This project is licensed under the MIT License - see the [LICENSE](LICENSE) file for details.
