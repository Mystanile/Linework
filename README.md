# Linework

A handwritten notes app for iPad and Mac. I built it because GoodNotes keeps notes in a closed format. Linework keeps them in a folder that you choose, and it works offline without an account.

Swift, SwiftUI, PencilKit, SwiftData, Vision and PDFKit. No third-party packages.

## What it does

- Pens, highlighter, erasers, lasso, fill, and rough shapes that snap into clean ones
- Folders, notebooks, whiteboard pages, tags, and links between pages with backlinks
- A map of the library: folders with their notebooks around them, and lines between notebooks that link to each other
- PDF import, image import and document scans, with ink on top
- Search in typed text, PDFs, photos, handwriting and recordings
- Audio recording with a transcript
- Tape that hides part of a page, with spaced repetition to review it
- Sync between devices through a shared folder, such as one in iCloud Drive

## Design decisions

- **Sync merges pages, not notebooks.** The first version kept the newer copy of a notebook. If I edited page 3 on the iPad and page 7 on the Mac while both were offline, one of the edits was lost. Now both survive.
- **A conflict never deletes ink.** If two devices change the same page, the newer version is shown and the older one stays in a trash folder for 30 days.
- **Synced files are named by the hash of their content.** A half-downloaded file does not match its name, so the app waits for the rest and does not overwrite good ink.
- **The folder is the real copy of the notes.** The database is only an index, and the app can rebuild it from the folder. This also avoids CloudKit, which needs a paid developer account.
- **Ink has its own documented format.** Apple's `PKDrawing` is only a cache, so another program can read the notes without PencilKit.
- **Handwriting search runs on the device.** Reading ink is slow, so it skips pages that did not change. With Battery Saver on (the default), it runs only when you open search.
- **Heavy work stays off the main thread.** The project runs code on the main thread by default, and at first that included all of sync. It froze the iPad app until iPadOS closed it. A test now checks which thread sync uses.
- **Ink images are drawn one at a time.** Drawing many page previews at once made PencilKit lock up on a real iPad, but never in the simulator. They now share one queue.

The sync tests act as two devices that share one folder, and they run the page 3 and page 7 case in both orders.

## Run it

You need a Mac with Xcode and the iOS 26.5 SDK or newer. Open `Linework.xcodeproj`, choose an iPad simulator or "My Mac (Mac Catalyst)", and press Run. Press Command-U to run the tests on an iPad simulator.

## Where to look

| Path | Contents |
|---|---|
| `Linework/SyncEngine.swift` | Sync and merging |
| `Linework/StrokeCodec.swift` | The ink format |
| `Linework/DrawingStore.swift` | Reading and writing ink |
| `LineworkTests/SyncTests.swift` | The two-device tests |
| `Docs/PROJECT_PLAN.md` | The full plan and reasoning |

## Limits

Handwriting search is English only. There is no sharing or live collaboration.
