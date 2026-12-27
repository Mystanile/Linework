# Linework: build plan

A fresh session continues from this file. Read the Handoff first. The milestone detail is in `Docs/PROJECT_PLAN.md`. Work that is not in the current task goes in `Docs/BACKLOG.md`. Older handoffs are in the git history of this file.

Every item ends with how it was checked:

- [iPad]: someone used or measured it on the physical iPad.
- [Mac]: it was checked in the Mac app (the `.agenttest` copy).
- [sim]: a UI test drove it in the iPad simulator.
- [tests only]: automated tests pass, but nobody used it on a device.
- [not tested]: no test and no device check.

## Handoff: Dec 26, 2026 (branch `linework-fixes`)

The branch starts from `linework-main`, which holds the overhaul: AI, nodes, Page Map, Library Map, transclusion, Present and the ruler are gone. Old libraries can still hold node and transclusion links. The app keeps and syncs them, but cannot make new ones.

Done on this branch:

- [x] Ink safety. A page turn, a failed save and a delete during a background save no longer lose or resurrect ink. [tests only] (`PendingSaveTests`)
- [x] Undo after a scratch-out brings the ink back. Before, undo erased it again at once. [sim] (`ScribbleUITests`)
- [x] Map: the third library view. Folders are hubs, notebooks sit around them, and links between notebooks are lines. Tap a folder to go in, drag a notebook onto a folder to move it. [sim] (`MapUITests`)
- [x] Related Pages is back, in the More menu. [sim] for the empty state, [tests only] for the ranking.
- [x] A link into a locked notebook asks to unlock it. [not tested]
- [x] Portrait: Record, Zoom Window and All Pages moved into the More menu, so the drawing toolbar is not cut off. [sim]
- [x] Battery Saver (on by default): handwriting is read when search opens, and the hang monitor is off. [tests only]
- [x] Save, import and copy failures show an alert. Before, most were silent. [not tested]
- [x] A page that sync brought in wins over an old failed save of the same page. The unsaved ink goes to the trash folder, and Restore Pages lists it. A page copy without its ink is refused. [tests only]
- [x] Sync sends a transcript that was made after its recording, refuses a notebook file from a newer format, and a rebuild keeps the index if the folder has no library, a notebook file is still downloading, or a file is from a newer format. [tests only] (`SyncReviewTests`)
- [x] Audio and photos added on one device stay on the page if the other device edited the same page. Before, they were dropped and the audio went to the trash. Deleting a photo or recording now records the deletion (`Tombstone.attachment`), so sync drops one only if somebody deleted it. [tests only] (`SyncReviewTests`)
- [x] A failed save is tried again after the next good save and when the app goes to the background, also for pages that are not open. [tests only]
- [x] A failed Duplicate Page changes nothing in the notebook. [tests only]
- [x] Search drops text that is gone from a page. A folder named `..` cannot put an export outside its folder. [tests only]
- [x] The Mac build works again: `Info.plist` now allows opening documents in place. [Mac] for the build and the launch.
- [x] A Map drag follows its notebook if a sync changes the library, and a cancelled drag resets. [sim] for the normal drag, [not tested] for the two failures.
- [x] The sidebar drag hang from Nov 9 does not happen now. [sim] (`SidebarReorderUITests`)

Next:

1. Install on the iPad and go through the list below. The free account's build stops after 7 days.
2. Sync format is 6, because the check for changed notebooks now includes transcripts. A build with format 5 or older refuses the folder, so install the same build on every device before you sync. Notebooks with transcripts are sent once more after the update.

Known limits:

- Moving a page in the sidebar has no undo. Drag it back.
- Smart folders do not show on the Map.
- A deleted photo or recording comes back if another device edited the same page later without knowing of the deletion. Pages follow the same rule. It also comes back if an older build deleted it and the other device did not sync since.
- If the storage stays full, two failed saves of one page keep only the newest ink in memory.

## Owed on the iPad

- [ ] Sticker pinch and rotate. Simulator: a pinched and turned sticker draws at its scale and angle about its centre, at every zoom, and keeps them after a reload. Not shown: the two-finger gesture.
- [ ] Lasso corner handles and the lasso toolbar, on the iPad and the Mac. Simulator: the handles sit on the corners at zoom 1, zoom 2 and after a resize. The three toolbar bugs it found are fixed (Oct 24).
- [ ] Convert to Text on real handwriting. Simulator: generated slanted, joined cursive read as "lunch time / until then", 4 of 4 words. The flow removes exactly the read ink, and undo brings it back.
- [ ] Rotate Page, and Delete Page undo. Simulator: both ran from the page strip's real menu. Rotate turned the ink, text box, sticker and PDF together, saved, and undo turned them back. Delete then Undo brought back the page, its ink file, its place and its links.
- [ ] Note lock with Face ID. Simulator: the real `LAContext` path with simulated Face ID. A match opens the notebook, a non-match does not, and with no enrollment it refuses calmly.
- [ ] Scanning with the real camera. Simulator: Scan Document is offered. Choosing it could not be driven.
- [ ] A backup to a real Dropbox or Drive folder. Simulator: a local folder chosen through the same bookmark path gets the zip, and it restores.
- [ ] Imported PDF pages zoomed to 5x stay sharp. Simulator: at 8.5x (13-inch fit times 5) the PDF tiles draw at the 32x level, and vector edges stay sharp where a bitmap control blurs.
- [ ] The Pencil lasso on a zoomed whiteboard. Simulator: at 2.5x, scrolled far out, a loop in screen points selects only the ink under it, and a drag moves it by the right distance. The board's pan takes direct touches only. Not shown: a real Pencil touch.
- [ ] The Pencil lasso on a normal page: the host recognizer gets the Pencil, and the Pencil does not pan the canvas. Simulator: the lasso recognizer takes the Pencil and nothing blocks it; the page's pan takes direct touches only. Not shown: a real Pencil touch.
- [ ] The shape hold-to-snap recognizer gets the Pencil touch during a PencilKit stroke. Simulator: it is on both canvases, takes the Pencil and shares the touch with PencilKit. A snap in the same event as its stroke undoes in one step. Not shown: a real stroke, or how PencilKit groups its own undo.
- [ ] Notebook covers in dark mode. Simulator: all six covers, title contrast 12.1:1 in light and in dark.
- [ ] Map: pinch and drag with a real library, and the Pencil on it.
- [ ] Battery and heat over a full lecture with Battery Saver on.
- [ ] Spotlight hits, Shortcuts phrases, and transcription of a real lecture.
- [ ] Zoom window, tape and Review with the Pencil.

Open reports from the iPad, cause not known:

- Launch hang of 6 to 8 s, last seen around Sept 25. If it comes back, turn Battery Saver off and read the `[hang]` line in the log.
- Two stalls of about 1 s under `saveCurrentPage` (Sept 19).

## Status

### M1, Parity Floor: done except the iPad checks
- [x] Fill tool. [iPad]
- [x] Real PDF annotation: PDF pages are sharp at every zoom. [tests only]
- [x] The rest of the Sept 25 batch: lasso actions, templates, favourites and outline, stickers, pen on Mac, exports, note lock, backup, scanning. [tests only]. Pen on Mac: [Mac]
- [x] Blank pages and thumbnails fixed: off-screen ink renders on one serial queue (`70c97e6`). [iPad]
- [x] Squeeze, page swipe and the freeze (`d7c7a3a`). [tests only]
- [x] A failed move to the trash is logged and reported (`44371ad`). [tests only]. No move failed on the iPad, so this path never ran there.
- [x] The Oct 7 "save" hangs were the share sheet. No code change was needed (`2817d90`). [iPad]
- [x] Fixed a lost save: two first saves of a new page at once made the second fail (`34cfc2c`). [tests only]
- [x] Sync says what is still downloading (`eef81a3`). [tests only]
- [x] Whiteboards use our lasso (`b91461b`). [tests only]
- [x] `NotebookDetailView.swift` split into 7 files, with no change in behavior. [tests only]
- [x] An older background save of a page can no longer overwrite newer ink. Each save takes a ticket when it is asked for, and a load cannot put an older record's stroke ids over a newer save's (Oct 22). [tests only]
- [x] Imported PDF and image pages go in after the page you are on, not at the end (Oct 22). [tests only]
- [x] Import from the library: "Import PDF or Image" in the + menu makes a notebook named after the file, several files at once. Dropping a PDF or image on the library does the same. "Open in Linework" from Files or another app's share sheet. Notebook Import > From Files takes several files (Oct 22). [tests only] for the notebook from a file. Not tried: the picker, the drop and Open In on a device.
- [x] Shape tool fixes (Oct 22): the eraser and lasso no longer snap; a snap only replaces the held stroke, never one added by an undo or paste; size limits follow the zoom; snapped pencil strokes keep their tilt and opacity; whiteboards show the snap preview; tilted ellipses snap as themselves. [tests only] for the recognizer. Not tried with the Pencil.
- [x] Zoom fixes (Oct 22): text boxes, stickers, PDF and lasso layers no longer stay off the ink after a layout pass during a pinch (the queued viewport update read old values). Imported PDFs stay sharp at full zoom on a 13" iPad. A zoomed whiteboard keeps its whole board reachable after a tool or colour change (the update reset its scrollable size to 3000 at any zoom), and zoomed out it fills the view. The whiteboard fix has a hosted test, and `SimProbePagesTests` plays a pinch with layout passes in the notebook screen (Oct 24). [tests only]
- [x] Empty library shows New Notebook and Import PDF or Image buttons (Oct 22). [tests only] (`SimProbeElementsTests`, Oct 24)
- [x] Bug-hunt fixes (Oct 22): exports and Copy Pages wait for the open page's save, so they never take the previous ink; copied pages keep their tags; whole-library export keeps notebooks whose titles differ only in case; import, reorder and new pages first finish a pending Delete Page, so no two pages share an index; "Linked from" hides a page being deleted. [tests only] for the export name clash.
- [x] Text box fixes (Oct 22): deleting a text box is undoable and undo brings back its formatting and `[[` mentions; its mentions go with it, so "Linked from" and the Page Map stop showing them; new text boxes and stickers land in the middle of the screen and never exactly on another one; cancelling a link's destination picker removes the unfinished link. [tests only] for placement and the snapshot. Not tried: undo and Cancel on a device.
- [x] Lasso fixes (Oct 22): a rotated selection keeps its rotation on the next drag; undoing a paste or duplicate clears the empty selection box, and undoing a move puts the box back on the ink; Paste lights up straight after Copy; repeated pastes step apart, and a paste that would land off screen comes to the middle of it. [tests only] for rotation, undo and paste placement.
- [x] Search and Markdown (Oct 22): the handwriting indexing pass stops when the search screen closes and skips pages deleted mid-pass; results refresh when pages come or go; Markdown export (one notebook or the library) reads handwriting on pages search never indexed. [not tested] by a test of its own; the suite passes.
- [x] Notebook toolbar from the UI review (Oct 24): one Insert menu holds text box, photo, sticker, link, paste image, PDF or image file, and the new-page imports and scan (the nav-bar Import menu is gone); Save is now a Share menu; Outline, Present and New Page are in a More menu; the page-strip toggle is a sidebar icon; the pen and highlighter show their colour; every toolbar icon has a VoiceOver label. [tests only] (`NotebookToolbarTests`). Not tried: choosing a menu row with a real touch, the Mac.
- [x] Page sidebar (Oct 25): the bottom page strip is now a left sidebar. Drag its edge to make it 96 to 220 pt wide, and the thumbnails grow with it. It scrolls to the open page. [tests only] (`PageSidebarTests`). Not tried: the drag with a real touch.
- [x] Library covers (Oct 24): "Edited today / yesterday / Tuesday / Oct 3" under each notebook, and a small preview of its last inked page on the cover (none when locked). [tests only] (`NotebookCoverTests`)
- [x] Lasso toolbar (Oct 24): the floating drawing toolbar hides while ink is selected, so it no longer covers the lasso toolbar in compact width. Under about 461 pt the lasso toolbar becomes Cut, Copy, Delete, More and Done. It moves to the bottom when the selection's top would be under it. [tests only] (`SimProbeElementsTests`). Not tried: the More menu on a device, the Mac.
- [x] Page layers after a page change (Oct 24): if the canvas never reports the page's fit, the viewport asks again after 1 s and shows the paper, images and text after 2 s, with a `viewport` log line. Before, they stayed hidden with no timeout. [tests only] (`ViewportRevealTests`)
- [x] A lost notebook file is no longer pending forever (Oct 24). If `notebooks/<id>.json` is absent (no file, no iCloud placeholder) for an hour and this device has pages of that notebook, the next push publishes this device's copy. A file that is still downloading stays pending, as before. The push that republishes skips the orphan pass, so pages only the other device had keep their ink files and come back on its next push. [tests only] (five tests in `SyncTests`). Not tried: a real provider losing a file.
- [x] Convert to Text: if the selection moves while it is read, the text box goes where the ink is now, not where it was (Oct 24). [tests only]
- [x] Editing a text box: a drag in the text selects it instead of moving the box; a move handle at the top right moves it (Oct 22). [tests only] for the handle showing while editing (`SimProbeElementsTests`, Oct 24); the drag itself is not tested.

### M2, The Graph

- [x] Links between pages and notebooks, "Linked from", `[[` mentions, lasso "Link This To", tags, smart folders. [tests only]
- [x] The Map replaces the Page Map and Library Map.
- Dropped by the user: nodes, transclusion, the Connections panel.

### M3 to M5, built out of order on Nov 2

- [x] Recording, on-device transcription, Replay Page, tape and Review, semantic search, Spotlight, Shortcuts. [tests only]
