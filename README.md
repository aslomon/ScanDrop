<p align="center">
  <img src="docs/icon.png" width="104" alt="">
</p>
<h1 align="center">ScanDrop</h1>
<p align="center"><strong>From the scanner to the right Finder folder.</strong></p>
<p align="center">
  <a href="https://aslomon.github.io/ScanDrop/">Try the web demo</a> ·
  <a href="#build-and-run">Build on macOS</a> ·
  <a href="docs/GUIDE.md">User guide</a> ·
  <a href="docs/MODELS.md">Local models</a>
</p>

ScanDrop is a SwiftUI menu bar app that turns incoming scans into searchable PDFs. It keeps the original, files a copy in a Finder folder you choose and shows you where it went. When the destination is unclear, a small preview appears in the corner of your screen.

**0.8.1 · Public preview · macOS 26+ · Apache 2.0**<br>
Available in English, German, French and Simplified Chinese.

## A bill comes in

1. **Scan.** Send a PDF to the watched inbox, drag in a file or use a scanner available through macOS Image Capture.
2. **File.** Pick your existing Household Bills folder. Choose whether to remember the decision. For future bills, preview a rule that matches the supplier and document type before you turn it on.
3. **Check.** The menu bar shows where the copy landed. History explains the decision. Send the same PDF again under another name and ScanDrop links the delivery to the first scan. Suspected rescans wait for review.
4. **Find.** Search for the invoice number and open the matching page. Your PDFs are ordinary files you can still open in Finder if you stop using ScanDrop.

Click the quick preview to zoom and focus the keyboard. **←** defers a decision. **→** files an eligible scan to the selected folder. Hide previews on shared screens in System.

## Build and run

Use a Mac with macOS 26 or later, Swift 6.2 or later and the Xcode command line tools. The app builds with Apple frameworks and system SQLite. No account, external packages or model downloads are required for the core workflow.

```sh
git clone https://github.com/aslomon/ScanDrop.git
cd ScanDrop
./scripts/run.sh
```

Open **Overview → Trial Run**. A temporary library receives one sample invoice under two filenames. The trial checks that the second arrival points to the first and shows the filed copy. It works without a scanner or access to personal folders.

For an optimized build, quit the running copy and run the following command.

```sh
SCANDROP_BUILD=release ./scripts/run.sh --build-only
```

Copy `.build/ScanDrop.app` to your Applications folder before enabling launch at login. The script signs the local build ad hoc. This preview is distributed as source and has no notarized installer.

## Scanner support

| Route | What to expect |
| --- | --- |
| Watched folder | Any workflow that delivers a complete PDF to a local folder can feed ScanDrop. Start with an empty inbox. Existing PDFs are processed too. |
| macOS Image Capture | Select a compatible device through the native scan dialog. Available controls depend on the driver and device. |
| ScanSnap iX1600 | A duplex PDF was received over Wi-Fi using a direct network-folder profile with the Home window and its resident receiver stopped. The Home-based route was tested separately. |
| iX2500 and other models | Setup guides include vendor-documented options. A catalog entry does not certify a particular device or firmware. |

The iX1600 lacks SMB encryption. Use a dedicated restricted inbox on a trusted network only. Keep the vendor setup utility available until you have verified your own device. Full removal of vendor software, a reboot without user intervention and iX2500 hardware still need verification.

[ScanSnap models](docs/SCANSNAP.md) · [Other manufacturers](docs/BRANDS.md) · [Direct network setup](docs/GUIDE.md#direct-scan-to-a-network-folder)

## Local processing and optional AI

Apple Vision handles OCR for image-only pages. Full-text search, naming templates, duplicate checks and filing rules work locally without a model. Optional models add summaries, semantic search and page-field suggestions. The [model guide](docs/MODELS.md) covers the hardware checks, measurements and failure cases.

Automatic intake has no cloud inference fallback. The optional OpenAI action previews the text from one page and asks before sending it. A sync provider can upload files you place in its folders. The inbox retains source files. Keep it separate from private archives and maintain independent backups.

## Contribute

See [CONTRIBUTING.md](CONTRIBUTING.md) to share a reproducible scanner result or improve a translation. Please use synthetic examples. Report vulnerabilities through [private security reporting](SECURITY.md).

ScanDrop is independent of scanner manufacturers. Original project code and artwork are available under the [Apache License 2.0](LICENSE). Third-party software, model weights and trademarks remain subject to their own terms.
