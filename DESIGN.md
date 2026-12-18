# ScanDrop design language · 0.6

An unobtrusive macOS filing assistant for a person at a scanner. The menu bar is home. When no decision is needed, show the watched folder, where documents are filed and a short receipt history. Give the owner one focused question at a time when a scan needs help. A compact, optional window holds an overview, one document at a time, searchable history and settings. Avoid permanent sidebars, dashboard tiles, chat decoration and generic AI branding.

## Surface hierarchy

- Use native SwiftUI for macOS 26+. MenuBarExtra uses the window style, about 350 pt wide. Lead with the actual state, include one clear next action and end with quiet shortcuts. Never claim a scanner connection or paper completeness based on folder availability.
- The compact window is 640 × 610 pt by default, resizable, with a minimum content width of 560 pt. A quiet toolbar holds back navigation and secondary commands. The overview uses a hand-drawn paper or folder motif, an action-oriented headline, rows for sources and destinations, and a short recent list with the actual folder. Hide long paths until requested, distinguish folders with identical names. Show state using a symbol and words.
- Review focuses on the page and the destination, with a single primary action. Keep duplicate, failure and count warnings visible. Progressive disclosure for file naming, OCR, counts, analysis and undo. Optional settings group folders, rules, integrations and system preferences. Never widen a grant or activate automation by accepting a suggestion.
- Native adaptive window colors and grouped form surfaces. Deep teal #087B72 (light) and mint #59D9C0 (dark) are Color.scan. Use light tints of the accent for the folder illustration. Amber marks review, system red marks errors. Use SF Symbols. No gradients on text. Use system Liquid Glass selectively on interactive controls, never behind body copy. Honor Reduce Transparency, Reduce Motion and increased contrast.
- Typography is SF Pro. Use 24 pt semibold for the main window headline, 17 pt semibold for popover or section titles, 13 pt body, 11 pt medium secondary metadata and monospaced digits for counts. Speak German in short plain sentences. Distinguish automatic filing, proposals and manual review.
- Use 4 pt increments. Prefer 12 pt row insets, 16 pt groups and 24 pt outer margins. Use 8 pt corners on rows, 12 pt for inset surfaces, 6 pt for paper. Native capsule commands use the system radius. Reserve shadows for paper at 10% black, 8 pt blur, 3 pt vertical offset. Native transitions, no perpetual animation. Show progress only during real work.
- The app icon uses a teal field, overlapping paper, dark text strokes and a mint scanner line. The menu icon is a monochrome document viewfinder with an optional count or warning. Omit document names in unattended notifications and on the menu bar itself.

The optional floating panel reuses the 352 pt menu bar content. Support pinning from the overview or the menu. A single prominent action leads to review. Only show private names in user-opened surfaces.

## 0.3 · Proof of filing

Lead with the latest successful filing directly below the current decision. Use small real page thumbnails, the actual destination, filing method, page count, time and a Finder shortcut. In the compact surface show just one. Keep repeat notices separate from the archive and link to the first scan. For onboarding distinguish the isolated local trial from the real scanner. The trial shows evidence of a single archive file after two deliveries. It cannot certify hardware or a network share.

## 0.4 · Setup and everyday use

In the overview keep the last result or open decision above setup. Place Scanner, Zielordner and Regeln together in one native list with teal symbols, short summaries and a next action. Give folder creation and reuse separate names. Keep the device picker, optional network discovery, and the watched source together. Mark a chosen device as a preference. Show an actual received PDF as evidence for the inbox only. Use legible 13 pt body text, 11–12 pt secondary hints, a 24 pt semibold headline and native forms with 12 pt group corners. Keep external configuration advice specific to the selected model. Use progressive disclosure for secondary help only.

## Registered ScanSnap models

Use the existing Scanner row and native settings section for known models. Indicate the source of a registration. Reserve receipt time for an actual watched input. Explain local delivery through Home separately from direct network-folder delivery. Avoid a disconnected warning based on an empty USB list.


For duplex documents with a textless front page, prefer the first recognized text page in previews. Keep the original page numbers and both images. Use labelled buttons for folder details and keep folder management available even with the description collapsed.

## Scan modes

Use a native Scanart picker in Scanner settings and in the existing menu of secondary actions. Default to Dokumente. Show one short explanation of the selected processing policy. Keep capture advice separate from settings applied locally. In the reader, show original page position for a reordered copy and the source of searchable text in Details. The default preserves every page. Never imply that model selection pairs a scanner.

When exactly one registered model is available, lead with its name and a selection button. Keep other devices reachable. Offer a matching WLAN inbox beside the existing folder actions and require a switch confirmation that mentions current PDFs and active rules. State what is watched independently of device registration. Do not equate switching the watcher with disabling SMB.

## 0.6 · Adding a scanner

Keep the active scanner at the top. Use a single native sheet for adding devices with automatic suggestions first and a brand/model fallback. Give the owner a short setup path tied to the selected model, a copyable destination, a receiving check and access to native Mac scanners. Keep detailed instructions and rarely changed folder controls behind secondary actions when practical. The reception check describes observed page counts, duplicates and failures. Avoid showing a green device connection based on detection, an installed app or an old scan.

Show the selected guide after adding a device. Make the entire help label clickable. A waiting test remains visible in Scanner settings until its receipt or cancellation. Offer common models beside an editable field.

## 0.7 · Language and models

Show a dedicated Models tab and a menu shortcut. Lead with the two tasks and the selected local model for each. Show a separate, optional local API check and distinguish saved selections from availability. Use short German, English, French and Simplified Chinese labels, preserve device names and original document text. In System, identify each language by its own name. Apply the language choice to the main window, floating panel and menu without closing the app. Follow macOS by default.

## 0.7 · Scan alerts

Show one nonactivating ScanDrop panel in the top right of the usable screen. Show the page and destination menu immediately unless the owner disables previews. Keep the redacted view generic until interaction. Keep the active receipt stable across arrivals. Show the next queued receipt after dismissal. Explicit confirmation files once without teaching a rule. Send ambiguous, duplicate, incomplete or failed items to the reader. A quieter system notification mode is optional. Do not send both alerts for one scan.

## 0.7 · Automatic filing and originals

Prioritize existing folder discovery in Folders and learning in Rules. Keep the separately chosen original archive distinct from searchable destinations. Offer remembering a confirmed choice by default with a visible opt-out. Learning from examples for automatic publication is an independent switch. Show how each copy was filed, where, and when. A correction starts with undo on the verified copy. Keep past actions visible and never move the original.

## 0.7 · Names

Keep naming in Rules, with a working filename preview and a clearly marked default or per-kind layout. The reader shows the proposed filename, included fields and supporting excerpts. Mark missing values and distinguish receipt time from document date. Expose manual correction before filing. Keep private filenames and excerpts off the panel when previews are disabled.

## 0.8 · A filing tray and model choices

Show the number of open decisions on arrival. Use a real paper preview, a compact destination menu and paired left (later) and right (file) actions. Allow redaction of the preview on unattended screens. Keep pending scans reachable from the menu. Use the same teal symbols, calm section hierarchy, short secondary labels and native controls across Folders and System. Group suggestions by their purpose and show enough of the parent path to tell duplicates apart. Show local disk and memory, installed state, runtime and intended task alongside model choices. Keep optional OpenAI use visibly separate from automatic local processing. Retire the agent tab and all client grants.

## Public project page

Use a warm white paper background (#FAFAF6), dark ink (#122C29), the native teal accent, and a single mint folder illustration with a small amber invoice mark. A large system sans headline (48–88 px, weight 650) and a Georgia italic second line echo print. System type at 16–20 px and compact monospaced references keep the sample bill distinct. Use a 4 px grid, generous margins and a reading width of 1120 px. Use 12 px corners for controls and 24 px on the sample folder. Reserve layered shadows for physical paper. Only a deliberate action moves the bill. Respect reduced motion. Show a clearly labeled illustrative example, short build instructions and explicit privacy boundaries. Reuse the app icon. No third-party font, script or analytics requests.
