# SayLess

**Say less, do more.**

SayLess is a tiny macOS menu-bar app for drawing on your screen. Point at the thing with an arrow, box it, number the steps, add a label, then take a screenshot the way you already do. Paste it into Slack, a bug report, or a chat with Claude, and skip the paragraph of explanation.

![Marking up a broken web page with SayLess: circles, an arrow, a box and a highlight, each with a short label](docs/demo-webpage.gif)

- **Draw on anything, live.** Arrows, lines, rectangles, ellipses, pen, highlighter, text, numbered markers and an eraser, on top of whatever app is open, across all your displays.
- **Label any mark.** Double-click an arrow or box (or press Return) to attach a short label.
- **Copy your notes.** One click on the toolbar copies every label as a list: numbered markers become numbered steps, and other labels follow as bullets. You can paste the screenshot and its notes together into Claude, Slack or an issue.
- **Everything stays editable.** Select, move, reshape, nudge, duplicate, undo and redo. Your marks stay put until you clear them, even across restarts.
- **Pin reference images.** Float an image above your windows, then fade, scale, rotate, flip or click through it to trace over.
- **Capture the macOS way.** No new screenshot tool: ⌃⇧⌘4 / ⇧⌘4 / ⇧⌘5 capture your marks along with everything else.
- **No permissions, no account, no network.** See [Privacy](#privacy).

## See it in action

**On top of any app.** Circle a problem in Blender, clear it, turn the model, and mark the next one. SayLess draws over the window, so it works in 3D tools, design apps and anything else on screen.

![Labeling a hole in a 3D mug in Blender, then rotating the mug and labeling the detached handle](docs/demo-blender.gif)

**Screenshot plus notes, straight into Claude.** Take a screenshot with ⌃⇧⌘4, paste it into Claude Code, then click **Copy Notes** and paste your labels as a list underneath.

![Pasting a marked-up screenshot and the copied notes into a Claude Code prompt](docs/demo-claude-code.gif)

## Install

Requires a Mac with Apple silicon and macOS 14 (Sonoma) or later.

1. Download `SayLess.zip` from the [releases page](https://github.com/benkimo6i/SayLess/releases) and unzip it.
2. Drag **SayLess.app** into your **Applications** folder.
3. Open it. SayLess isn't notarized by Apple yet, so macOS will block it the first time:
   - Click **Done** on the warning.
   - Open **System Settings → Privacy & Security**, scroll down, and click **Open Anyway** next to the SayLess message.
   - Confirm with your password or Touch ID.

   Or, from Terminal: `xattr -dr com.apple.quarantine /Applications/SayLess.app`

SayLess lives in your menu bar (the pencil icon) and shows a small floating toolbar at the top of your screen. There's no Dock icon.

## How to use it

1. Click **Draw** on the toolbar (or choose **Draw** from the menu bar icon).
2. Pick a tool and mark up the screen. Press **?** for every shortcut.
3. Take a screenshot as usual. **⌃⇧⌘4** copies an area straight to the clipboard, ready to paste.
4. Paste the screenshot first, then click **Copy Notes** on the toolbar (the numbered-list button, or **⇧⌘C** while drawing). It copies your labels as a list, replacing the screenshot on the clipboard. Paste the list next to the screenshot:

   ```
   1. Click Settings
   2. Toggle Dark Mode
   - Button is too wide
   - Use the brand font here
   ```

   Captions on numbered markers come first, under the number on their dot, so they match the screenshot. Every other label follows as a bullet, in the order you wrote it. A label that runs over several lines is copied as one line.
5. Click **Done** (or press **Esc**) to use your mouse normally again. Your marks stay on screen until you clear them or hide them from the menu.

### Shortcuts

**Tools (while drawing)**

| Key | Tool |
| --- | --- |
| A | Arrow: click the tip, drag out the tail |
| L | Line |
| R | Rectangle |
| O | Ellipse |
| P | Pen |
| H | Highlighter |
| T | Text |
| N | Numbered marker |
| E | Eraser: rubs out part of any line, arrow, shape or stroke; removes text and markers whole |
| 1 2 3 | Red · yellow · blue |
| ⇧ drag | 45° lines, squares, circles, straight strokes |

**Editing (while drawing)**

| Key | Action |
| --- | --- |
| Click | Select a mark |
| Drag | Move the selection, or draw a new mark |
| Drag a handle | Reshape |
| Return or double-click | Label the selection |
| ⇧Return | New line in a label |
| Delete | Delete the selection |
| ← → ↑ ↓ | Nudge (⇧ for 10pt) |
| ⌘C / ⌘V | Copy / paste the selection |
| ⌘D | Duplicate the selection |
| ⇧⌘C | Copy every label: marker steps, then bullets |
| ⌘Z / ⇧⌘Z | Undo / redo |
| Esc | Cancel · deselect · finish drawing |
| ? | Show or hide the shortcut sheet |

**Reference images (click one first)**

| Key | Action |
| --- | --- |
| Drag, ← → ↑ ↓ | Move (⇧ for 10pt) |
| 1 … 9, 0 | Opacity 10–100% |
| ⌘↑ / ⌘↓ | Opacity ±5% |
| = / − | Scale (⇧ faster), or pinch / ⌘-scroll |
| [ / ] | Rotate (⇧ for 15°), or twist |
| H / V | Flip horizontally / vertically |
| G / E | Grayscale / edges only |
| R | Reset size and rotation |
| L | Lock all images in place |
| Delete | Close the image |
| ⌘V / ⌘O | Paste / open an image |

**Optional:** in **Settings** you can turn on **⌃⌥⌘D** to start and finish drawing from any app. It's off by default so it can't clash with other apps.

## Privacy

SayLess doesn't ask for any permissions (not even Screen Recording), doesn't connect to the internet, and has no analytics. Screenshots are taken by macOS, not by SayLess.

Your marks and pinned images are saved only on your Mac, in `~/Library/Application Support/SayLess/`. Clear them from the menu, or delete that folder.

## Build from source

You need the Xcode command-line tools (Swift 6) on an Apple silicon Mac.

```sh
git clone https://github.com/benkimo6i/SayLess.git
cd SayLess
./build.sh          # release build → build/SayLess.app
open build/SayLess.app
swift test          # run the tests
```

`./build.sh debug` makes a debug build. The app is ad-hoc signed, so the copy you build yourself opens without the Gatekeeper step.

## License

[MIT](LICENSE)
