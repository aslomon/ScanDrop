# ScanDrop user guide

[Build and install](../README.md#build-and-run) · [Scanner setup](#adding-a-scanner) · [Local models](MODELS.md)

## Try it locally

Click **Trial Run** in the overview. A temporary library receives one sample invoice under two different names. The preview shows the filed document. ScanDrop verifies the file identity and SHA-256 digest and checks that the second arrival points to the first. Close the sheet to remove the sample library. This exercises the local pipeline without a scanner, network share, model or access to personal folders.

For your own PDF, choose a local destination, then use **Import**. Open the latest filing from its thumbnail or reveal it in Finder. The overview lists up to three recent filings. The menu and floating panel show the latest one.

## Use it

1. In the overview choose **Neuer Ordner** to create a Finder destination with a name, location and optional description. **Bestehenden wählen** uses an existing folder. Click the folder to open it. **Manage** lets you change a description. Open **Scanner** to create or choose a separate watched inbox. Existing PDFs in a selected inbox are processed too.
2. Once a destination exists, a normal launch starts in the menu bar without a Dock icon or a large window. Click the document viewfinder to see exceptions, folders and the latest filing. Open **Overview** for the compact window. The pin opens the same panel above other windows. Closing a window leaves monitoring active. Quitting the app stops processing.
3. Drop PDFs on the main window or use **Import**. A batch considers up to 500 new PDFs and 50,000 entries at a time. Review the counts and select subfolders explicitly. The watched inbox checks every four seconds and waits for two stable observations.
4. **Review Now** opens a single page viewer. Choose the destination, leave **Remember This Choice** selected to remember a safe example, or clear it for a one-time decision, and press **File** to publish a searchable copy. Use **Details** for naming, expected page count, original, OCR, local analysis and guarded undo. No count means completeness is unknown.
5. For unattended filing, open **Filing Rules** directly in the overview. Enter a sender and document type, or use **Use an Example**. Both phrases must occur as whole phrases on the first page. Check the destination, click **Check Preview**, then explicitly activate the rule. Zero historical matches are allowed. The preview never moves existing documents. Only new watched PDFs qualify. Matching recognized text in a different PDF, conflicting destinations and failed exports require review. Verification of a suggested folder never activates a rule.
6. Find a number through **History** or use **Ask the Library** for a short factual question with source links. Verify important values in the original. Summaries are suggestions. For selected conditional expressions in German and English, ScanDrop substitutes a contiguous OCR excerpt for the generated summary. This heuristic does not verify every statement. Quoted OCR may itself contain recognition errors.

**System** controls language, login launch and alerts. An always-on Mac needs an active logged-in session. Use **Models** for local inference and optional OpenAI settings.

## Guided filing

- **Folders → Find Existing Filing Folders** checks folder names and PDF filenames on request. Approve a destination and edit its description before first use. The default search looks at Documents, local Dropbox and cloud folders and accessible portions of the user home. Select a smaller folder or a mounted local drive for a targeted pass. The search skips hidden and protected areas, packages, links and items marked offline. It returns at most 12 candidates and stops at 512 entries per directory, 8,000 entries total, seven levels or a cooperative four-second limit. macOS controls access. A sync provider may independently upload copies filed into one of its folders.
- **Rules → File similar scans automatically** is a separate switch. A remembered example can help with a suggestion. The first-page matcher needs two distinct confirmed examples in the same folder, the same first five normalized lines, a distinctive heading and strong word overlap. A competing match, a warning or more than 512 learned examples prevents learned filing. This favors review for changing layouts. Only new watched PDFs and native scanner captures qualify. Explicit watched-folder rules take precedence. Historical imports and receipt checks stay manual.
- **Rules → Filenames** lets you preview, enable and reorder filename fields. A specific document kind can override the default order. Omitted values, supporting text and the chosen name are visible in **Details**. The extractor looks for explicit labels in a bounded first-page excerpt. It skips uncertain fields. Receipt date substitutes for a missing document date. If only a date remains in a multi-field template, the original filename distinguishes the copy. Templates apply to searchable copies. Check sensitive names before filing to shared destinations. A name collision requires review.
- **Folders → Original Archive** optionally writes a verified, byte-identical copy of each new distinct processed original under its receipt ID in a separate local folder. Existing documents, exact repeats and inbox setup checks are excluded. A failed archive copy prevents unattended filing. Retry in the reader or disable the optional archive. The source and private library remain intact. This is not a backup on a separate device unless you choose one.
- The default **Quick filing** is a ScanDrop panel in the top-right corner, separate from Notification Center. The panel shows a page preview and the number of open decisions. Disable the preview in System on shared screens. Click the preview to zoom and focus the arrow keys. Left defers a decision and right files to the selected destination when eligible. The overflow menu offers **Skip Filing**. Restore that decision in history. An unattended alert expires after 30 seconds with room for 20 additional alerts. Reopen pending work from the menu bar. You can instead choose standard macOS alerts or disable alerts in System. Standard alerts require system permission.
- **History → Details** records the destination, time, filing decision and reversals. Undo sends only the verified searchable copy to Trash. It forgets the corresponding example, removes matching explicit rules for that filing or pauses learned filing after a learned decision. The scan returns to review for a new choice.

## What counts as one filing

Within a library an exact repeat of a retained original or searchable PDF is linked to the first scan. It gets an arrival record only. A different file with the same normalized text across all pages waits for review. Choose **Skip Filing** to set it aside in **History**. ScanDrop also flags similar OCR samples across the 512 most recent earlier jobs with equal page counts. The sample uses up to 2,400 characters from the first three pages and needs 30 distinct adjacent word pairs and 78% Jaccard similarity. This warning only stops automatic filing. Similar forms can differ and short or noisy scans can evade matching. Keep automatic rules off until you have checked representative scans.

One filing means one PDF in the destination. The source remains in the inbox. The private library retains the original, searchable PDF and index for distinct scans. Keep the inbox separate from destinations and use only one delivery profile per scan.

## Local shortcuts

In macOS Shortcuts, use Open URLs with one of these destinations. The links only navigate. They do not import files, modify rules or return private document text.

| URL | Destination |
| --- | --- |
| `scandrop://compact` | Floating panel |
| `scandrop://overview` | Folder overview |
| `scandrop://review` | Next pending scan or overview |
| `scandrop://history` | Searchable history |
| `scandrop://folders` | Folder setup |
| `scandrop://scanner` | Scanner preferences and inbox |
| `scandrop://rules` | Rules, learned filing and filename preferences |
| `scandrop://models` | Local models and optional API |
| `scandrop://system` | Language and alert settings |

## Adding a scanner

Open **Scanner → Add Scanner**. Pick a registered ScanSnap, a USB or Bonjour suggestion, a scanner published by macOS, or use **Brand and model**. The [ScanSnap catalog](SCANSNAP.md) distinguishes direct network profiles, compatible versions of Home and older models. The [other manufacturer guide](BRANDS.md) lists common models and vendor references. Use the editable model field for unlisted hardware. Name similar devices separately. The app remembers up to 32 choices and accepts the previous single-profile preference. These labels help with setup. They do not authenticate a device, edit a hardware profile, install drivers or create accounts. All folder profiles use one watched inbox. Removing a choice leaves hardware, files and shares untouched.

- **Scan with Your Mac** uses [Image Capture](https://developer.apple.com/documentation/imagecapturecore/icdevicebrowser) while Scanner settings are visible. With network discovery enabled, macOS may also provide a scanner that does not advertise any of the three Bonjour services watched directly. Use **Scan** next to the live device for the [native dialog](https://developer.apple.com/documentation/quartz/ikscannerdeviceview). Verify the device, paper source and format. The app receives individual completed files. A multi-file job can produce more than one receipt. Prefer PDF for multipage jobs. A device listed by macOS may still require power, authorization or compatible software.
- Native scans enter a private per-session MacScans folder in the library. Source files and converted PDFs are retained in addition to receipt storage. JPEG, PNG, HEIC and TIFF inputs are limited to 100 MB, 20 images, 8,000 pixels per edge, 24 megapixels per page and 48 megapixels total. PDF intake retains existing limits. These arrivals bypass explicit folder rules. Opt-in learned filing can handle a clear match.
- **Check Test Scan** checks the watched folder. Wait for the prompt, then send one PDF from the device under test. Existing arrivals must be processed before starting. The next newly enqueued PDF is held for review even if the sheet closes, the two-minute wait expires or the app restarts. Cancel explicitly to resume normal automatic filing without a test. Any sender can supply the next file. An identical arrival links to an existing receipt. This check is independent of native Mac capture.
- **Change Inbox** opens the existing creation, selection and switching controls. A share check can display a copyable local SMB address for eligible shares on private IPv4 Ethernet or Wi-Fi interfaces. The address reflects current Mac settings. Verify it against the destination configured on the scanner, particularly after router changes.

## Local ScanSnap Home handoff

For the tested iX1600 path, use the ScanSnap Home scan window to connect the existing scanner to this Mac. If another Mac is selected, switch the active connection. Create a separate **ScanDrop** profile with **Mac (Scan zu Datei)**, **Keine (Scan zu Datei)** as the application, and the watched inbox as the destination. Select **PDF (Einzel)** for one PDF per job, duplex and **Am besten**. Turn off blank-page deletion to retain faint backs. Leave vendor OCR disabled. The vendor receiver must run on the signing-in Mac for this route. Never share the internal library over SMB.

ScanDrop can show a recognized ScanSnap model and firmware via the local ScanSnap Home Devices preference. This indication survives an offline scanner. It neither reads profile credentials nor proves a connection. Confirm incoming files via the receipt time in **Scanner**. If the front side has no recognized text the preview can show the first text-bearing page. Filing rules still require page 1.

## Processing new scans

Choose **Scan Mode** under **Scanner** or in the compact menu. The selection is recorded at enqueue. Existing scans keep their earlier processing. Configure physical capture separately on the device. Scan one document per job.

- **Documents** retains every delivered page in order. Embedded text takes precedence. Image-only pages receive local Vision OCR at a target of 300 dpi with a limit of 4,096 pixels on the long edge and 12 megapixels.
- **Fine Print** raises the rendering target to 600 dpi, capped at 6,144 pixels and 24 megapixels. It cannot restore information missing from the capture.
- **Numbered Pages** sorts the searchable copy and index together only when every page has exactly one supported edge line, with the same format, a complete sequence and the actual total. Supported examples include “Seite 2 von 3”, “Seite 2/3” and English equivalents. A blank side, duplicate or missing number leaves the order intact and requests review. Reordered jobs also pause for review. The reader shows the original position. Original files stay unchanged.

## Direct scan to a network folder

Open **Scanner → Change Inbox → Neuer Eingang** for a separate local folder. The app can also watch an existing folder outside its private library and destinations.

USB device names are matched locally on attachment and removal. Opt in to **Search the Local Network** for continuous Bonjour discovery of _uscan, _uscans and _scanner services. Not all devices advertise these services. Device names are unverified. Network search defaults to off. For a selected ScanSnap with an external inbox, ScanDrop checks the exact folder against local SMB records when the scanner view becomes active. This read-only check does not verify connectivity or scanner credentials. Last receipt time refers to any PDF received through the watched folder.

For Wi-Fi use a dedicated empty local folder outside the private library and archive. Share only this inbox over SMB with a restricted scanner account on a trusted LAN. Check Mac access, time synchronization, firmware and the device's profile display settings. Avoid guest access. Never share the library directory. The iX1600 lacks SMB encryption, so skip this route on networks requiring it.

If the owner controls a private local directory at `/Users/Shared/ScanDrop` with a matching writable, guest-disabled **ScanDrop** share, the private inbox offers a shortcut. Confirm the change only after checking existing PDFs and automatic rules. One folder is watched at a time. Returning to the local inbox leaves the SMB service active. The direct path is reserved even when it is inactive. The app preserves source files, including those in the shared inbox. The scanner identity can still access these files. Keep private archives outside the share and manage inbox retention after confirming backup.

Create a direct network-folder PDF profile once using ScanSnap Home over Wi-Fi. On macOS enter `smb://HOST/ScanDrop` and the restricted account. Keep the host reachable at the same address. For the iX1600 use **Am besten**, automatic color, duplex, low compression, no blank-side removal and PDF. This profile does not perform device OCR or automatic rotation. Set duplex, resolution and color in the scanner profile. Subsequent scans should go directly to the shared folder from the touch panel. ScanDrop neither drives the feeder nor edits firmware. Keep the setup tool available until the scanner has passed a direct test with a non-sensitive page and the vendor receiver closed. See [Ricoh instructions](https://www.pfu.ricoh.com/imaging/downloads/manual/scansnap_help/de/pc/topic/ope_scan_nwfolder.html) and [SMB capabilities](https://www.pfu.ricoh.com/scansnap/products/networkfolder_spec/).

## Optional local inference

Apple Vision uses language detection for pages without embedded text. The recognition preferences include German, English, French or Simplified Chinese depending on the selected app language and supported languages. New summaries request that language. Quotations stay in the document language. SQLite FTS5 handles text search. Both work independently of model services. New libraries preselect detected direct models and enable local analysis when available. Change this under **Settings → Models**.

- Direct mode runs a temporary authenticated llama.cpp process on loopback. It looks for a compatible Apple silicon LM Studio runtime or `/opt/homebrew/bin/llama-server`.
- Open **Model catalog** for file sizes, estimated RAM, runtime, installation state and checked downloads. Select **Automatic** for summaries or pick a specific model. After changing the search model, save and select **Update Search Index** to include earlier scans. Optional image extraction reads a single page for review. See [model selection and local measurements](MODELS.md).
- An optional OpenAI key is session-only unless explicitly saved in Keychain. A separate action sends the selected page text after review. Automatic intake stays local. A request can incur charges.
- For server mode select trusted local models on loopback and disable LM Link. Server paths need separate validation. The app contains no model weights. Check the license of each model and runtime before downloading or distributing them.

Analysis uses bounded excerpts. A single page containing an embedded text fragment may still need manual OCR review. Questions use up to five retrieved passages and prefer abstention. Large collections, handwriting, complex tables and adversarial files require more evaluation.

## Library ownership

One macOS account owns one local library by default under `~/Library/Application Support/ScanDrop`. Use a separate absolute `SCANDROP_HOME` to isolate a pilot. Keep libraries on local storage. A writer lock protects against two ScanDrop instances processing the same library. Imported originals, derived files, index and previews remain on disk. Keep an independent backup and retain the paper until checked. Files must be under 1 GB with at most 1,000 pages. Searchable derivatives do not preserve interactive forms or signatures as originals.

Files remain subject to normal macOS access controls. ScanDrop includes no external agent service.
