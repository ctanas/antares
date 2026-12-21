# antares.el — distraction-free writing mode for Emacs

Antares is a minor mode for focused, distraction-free writing in Emacs. It keeps the text body centered on screen, hides everything that isn't the words you're writing, and optionally scrolls the buffer like a typewriter and fades all paragraphs except the one you're in. Inspired by [Olivetti](https://github.com/rnkn/olivetti).

![Antares in action — the current paragraph stays in focus while earlier paragraphs fade out; mode line shows live character and word counts](images/antares.png)

## Features

- **Centered body** — text is kept to a fixed column width and centered horizontally using window margins, regardless of how wide the frame is. Clicking in a margin moves point to that line (start of line on the left, end on the right), and pop-up windows such as `*Help*` still open side by side on a wide frame
- **No fringes** — left and right fringes are hidden while the mode is active
- **Soft word wrap** — `visual-line-mode` is enabled so long lines wrap at the window edge without inserting hard newlines
- **Top breathing room** — a configurable number of blank lines is added above the buffer content via an overlay (never written to the file)
- **Typewriter scrolling** — the current line stays vertically centered at all times; as you write and press Enter, text scrolls upward, exactly like paper feeding through a typewriter
- **Paragraph focus** — all paragraphs except the one point is in are faded to a dimmer color, keeping your eye on what you are writing (paragraphs are separated by blank lines)
- **Margin notes** — notes are shown beside the text in the right margin, Tufte style, with a superscript number marking their place, or with no number at all
- **Word and character count** — current totals are shown in the mode line; set a word or character goal and the mode line appends progress as a percentage

All changes are fully restored when the mode is turned off, including when it is turned off by a change of major mode or by `revert-buffer`.

Antares also works in indirect buffers, such as those made by `clone-indirect-buffer` and `org-tree-to-indirect-buffer`; each buffer keeps its own dimming and counts.

## Installation

Copy `antares.el` to somewhere on your `load-path`, then:

```elisp
(require 'antares)
```

Or with `use-package`:

```elisp
(use-package antares
  :load-path "path/to/antares")
```

## Usage

```
M-x antares-mode          toggle in the current buffer
M-x global-antares-mode   toggle in all text-mode buffers (see antares-global-modes)
```

To enable automatically for a specific mode:

```elisp
(add-hook 'text-mode-hook #'antares-mode)
(add-hook 'org-mode-hook  #'antares-mode)
```

### Margin notes

```
M-x antares-insert-note       type a note in the minibuffer; it is inserted at point
C-u M-x antares-insert-note   the same, for an unnumbered note
M-x antares-edit-note         edit the note next to point in the minibuffer
M-x antares-toggle-notes      hide all notes in the buffer, or show them again
```

A note is stored in the text as an Org inline footnote, `[fn:: Your note.]`, so the file stays plain text and Org exports it as a real footnote. In `antares-mode` each note shows in the text as a small red superscript number, and its text is wrapped beside that line in the right margin.

An unnumbered note, `[fm:: Your note.]`, is what Tufte calls a margin note. Nothing marks it in the text, and its text sits in the margin with no number:

```
  The first line has a note¹ right here.            ¹ Tufte puts notes beside
                                                    the text they explain.
  This line has an unnumbered note.                 Margin notes need no
                                                    number.
```

- Notes already in a file are shown in the margin as soon as the mode is on. Labelled notes, `[fn:label: text]`, work too; ordinary references such as `[fn:1]` are left alone.
- Unnumbered notes don't take a number, so the numbered notes around them count 1, 2, 3 as if they weren't there. Org doesn't know the `[fm:: …]` syntax, so it exports an unnumbered note as plain text, brackets and all.
- In a graphical frame, notes are drawn as images by default, so their lines can sit closer together than the lines of text beside them (see `antares-note-style`). In a terminal they are drawn as text.
- When notes would overlap, a note starts below the previous one.
- Notes outside the current paragraph are dimmed along with the text; their numbers stay red.
- Click a note in the margin to edit that exact note, even when several notes are adjacent. Clearing its text deletes it. With the keyboard, `antares-edit-note` chooses the note at point or the closest one in the same paragraph. Notes can span lines within a paragraph. Brackets must balance and blank lines are rejected.
- Backspace after a number or `C-d` before it deletes the whole numbered note. Undo brings it back. Unnumbered notes take no room in the text, so these keys skip them and delete the adjacent visible character. Click an unnumbered note and clear it to delete it.
- Numeric prefixes count a visible note number as one character. Word deletion (`M-d` and `M-DEL`) and `C-k` treat a visible number as a unit. All of these preserve unnumbered and hidden notes. When notes are displayed inline, ordinary Emacs editing applies.
- If the right margin is too narrow (see `antares-note-min-width`), or in a second window on the same buffer, notes are shown inline as plain text.
- `antares-toggle-notes` hides every note in the buffer, numbers included, so the text reads as if the notes weren't there; run it again to show them. Hidden notes stay in the file, stay hidden across `revert-buffer`, and take no room: backspace or `C-d` next to one deletes the visible character beside it, not the note.

None of these commands is bound to a key by default. To bind them:

```elisp
(with-eval-after-load 'antares
  (define-key antares-mode-map (kbd "C-c n") #'antares-insert-note)
  (define-key antares-mode-map (kbd "C-c e") #'antares-edit-note)
  (define-key antares-mode-map (kbd "C-c h") #'antares-toggle-notes))
```

### Goals

Antares always shows `C:N W:M` (characters and words) in the mode line while the mode is active. The character count includes spaces but not line breaks, like the "characters with spaces" figure in word processors. The counts include the text of notes, but not their markup (`[fn::` and `]`). When the buffer is narrowed, both counts cover only the visible part. Set a goal to see progress as a percentage alongside:

```
M-x antares-target-words RET 1500 RET   set a 1500-word goal
M-x antares-target-chars RET 5000 RET   set a 5000-character goal
M-x antares-target-words RET 0    RET   clear the goal (same with antares-target-chars)
```

Goals are buffer-local and need `antares-mode` to be on. They survive `revert-buffer` and changes of major mode. Setting a word goal clears any active character goal and vice versa.

The counts are shown through `mode-line-misc-info`. If you use a custom mode line, make sure it displays that variable, or the counts won't appear.

## Customization

All variables belong to the `antares` customize group:

```
M-x customize-group RET antares RET
```

---

### `antares-body-width`

**Type:** non-negative integer
**Default:** `80`

The target width of the text body in columns. Antares computes the window margin as `(window-width - scroll-bar - divider - antares-body-width) / 2` and sets both the left and right margin to that value. If the window is narrower than `antares-body-width`, the margin is simply 0 and no centering is applied. Changing it through Customize or `setopt` re-lays out open buffers immediately; with plain `setq` it takes effect at the next window change.

```elisp
(setq antares-body-width 72)   ; narrower, more book-like
(setq antares-body-width 100)  ; wider
```

---

### `antares-top-lines`

**Type:** non-negative integer
**Default:** `2`

Number of blank lines inserted above the buffer content as visual breathing room. These lines are added via an overlay and are never written to the file. When the buffer is narrowed (for example with `org-narrow-to-subtree`), the padding sits above the narrowed text. Set to `0` to remove the top padding entirely.

```elisp
(setq antares-top-lines 0)   ; no top padding
(setq antares-top-lines 4)   ; more space at the top
```

---

### `antares-typewriter`

**Type:** boolean
**Default:** `t`

When non-nil, the current line is always kept vertically centered in the window. After every command that moves point or edits the text, including while a region is selected, Emacs scrolls the window so point sits at the middle row. As you type and lines accumulate, the earlier text scrolls upward — the same way paper moves through a typewriter.

Paging with `C-v` / `M-v` puts point on the middle line of the new page, so the next motion continues from there. Switching to another window (`C-x o`, clicking) never re-centers that window.

Set to `nil` to allow normal Emacs scrolling while keeping the other antares features active.

```elisp
(setq antares-typewriter nil)   ; disable typewriter scrolling
```

---

### `antares-typewriter-skip-commands`

**Type:** list of symbols
**Default:** `'(scroll-left scroll-right recenter-top-bottom scroll-bar-toolkit-scroll scroll-bar-drag scroll-bar-scroll-up scroll-bar-scroll-down mouse-drag-region mouse-set-point mouse-set-region mouse-save-then-kill antares-margin-click)`

Commands that do **not** trigger typewriter re-centering. Scroll bar and horizontal scroll commands are listed so you can freely scroll to read earlier text, mouse commands so the text doesn't jump under the mouse while you click or select, and `recenter-top-bottom` so `C-l` keeps cycling between top, middle and bottom.

Commands that carry the `scroll-command` symbol property — including `mwheel-scroll`, `pixel-scroll-precision`, `scroll-up-command` and `scroll-down-command` — are always skipped, so they don't need to be listed. Commands that neither move point nor change the text (saving, `C-g`, …) never re-center either, so the view stays where you scrolled it until you resume moving or editing.

Add any other scroll or navigation command that you want to exempt:

```elisp
(add-to-list 'antares-typewriter-skip-commands 'my-custom-scroll-fn)
```

---

### `antares-typewriter-page-commands`

**Type:** list of symbols
**Default:** `'(scroll-up-command scroll-down-command scroll-up scroll-down)`

Paging commands that keep point centered. After one of these scrolls the window, point moves to the middle line of the new view, so the next `C-n` or keystroke doesn't pull the view back half a page. Other scroll commands, such as mouse-wheel scrolling, leave point where it is so you can read elsewhere and come back.

```elisp
(add-to-list 'antares-typewriter-page-commands 'View-scroll-page-forward)
```

---

### `antares-dim-others`

**Type:** boolean
**Default:** `t`

When non-nil, all text outside the current paragraph is faded using the `antares-dim` face. Only the paragraph point is in is shown at full brightness. The dimmed regions are updated after every command, so focus follows the cursor as you move between paragraphs. Only the selected window is dimmed, so a second window on the same buffer stays fully readable for reference.

Paragraphs are runs of non-blank lines separated by blank lines. In a buffer with no blank lines (for example, one paragraph per line separated by single newlines) the whole buffer counts as one paragraph and nothing is faded.

Set to `nil` to keep all text at the same brightness.

```elisp
(setq antares-dim-others nil)   ; disable paragraph dimming
```

---

### `antares-global-modes`

**Type:** list of symbols
**Default:** `'(text-mode)`

Major modes (or their derivatives) in which `global-antares-mode` activates. Each entry is checked with `derived-mode-p`, so subclasses like `markdown-mode` and `org-mode` (both derived from `text-mode`) are picked up automatically. The minibuffer and internal buffers whose name begins with a space are always excluded.

```elisp
(setq antares-global-modes '(text-mode))             ; only text modes (default)
(setq antares-global-modes '(text-mode prog-mode))   ; also programming buffers
(setq antares-global-modes nil)                       ; everywhere
```

---

### `antares-notes`

**Type:** boolean
**Default:** `t`

When non-nil, inline notes (`[fn:: text]` and `[fm:: text]`) are shown in the right margin. Set to `nil` to leave them inline as plain text.

---

### `antares-note-min-width`

**Type:** non-negative integer
**Default:** `20`

The narrowest room, in columns, that notes are shown in. The room is the right margin minus 3 columns of spacing. At least one column must be available, even if the minimum is set to zero. With `antares-body-width` at 80, a frame about 130 columns wide or wider has enough room for the default.

---

### `antares-note-style`

**Type:** `svg` or `text`
**Default:** `svg`

How notes are drawn in the margin.

- `svg` draws each note as an image, so its lines are `antares-note-line-height` apart instead of one text line apart. It needs a graphical frame with SVG support; in a terminal notes are drawn as text. **While a buffer shows notes as images, its `line-spacing` is turned off** (and restored when the notes or the mode go away). Emacs leaves the `line-spacing` gap blank under every line, in the margins too, so it would cut a thin stripe through the images.
- `text` draws one line of a note beside each line of text, so note lines are exactly as far apart as the text lines. Your `line-spacing` is left alone.

```elisp
(setq antares-note-style 'text)   ; keep line-spacing; note lines follow the text lines
```

---

### `antares-note-line-height`

**Type:** number
**Default:** `1.15`

The distance between the lines of a note drawn as an image, as a multiple of the note's font size (like CSS `line-height`). The default makes notes about as dense as the body text. Only used when `antares-note-style` is `svg`.

---

### `antares-note` and `antares-note-marker` (faces)

`antares-note` is used for the note text in the margin (slightly smaller than the body text by default). `antares-note-marker` is used for the note numbers, both in the text and in the margin. It is Tufte red, `#a00000`, on light backgrounds and a lighter red on dark ones.

In a graphical frame the numbers in the text are drawn as small images in your text font, raised like superscripts. Many fonts have no superscript digits, and the fonts Emacs borrows them from usually have taller lines, which would make every line with a note number taller than the others.

---

### `antares-margin` (face)

The face of the margins (and the hidden fringes) in `antares-mode` buffers. It inherits `default`, so the space beside the text looks like the page, whatever background your theme or Emacs build gives the `margin` face (new in Emacs 31) or the `fringe` face. Other buffers keep their usual margins.

To color the space beside the text instead:

```elisp
(set-face-attribute 'antares-margin nil :background "#f2f2f2")
```

---

### `antares-dim` (face)

The face applied to all paragraphs except the current one when `antares-dim-others` is non-nil. Defaults to a dark grey on dark backgrounds and a light grey on light backgrounds; on terminals with fewer than 88 colors it inherits from the `shadow` face instead.

Customize it to match your theme:

```elisp
;; Example: slightly transparent feel on a dark theme
(set-face-attribute 'antares-dim nil :foreground "#555555")

;; Example: more aggressive fade on a light theme
(set-face-attribute 'antares-dim nil :foreground "#d8d8d8")
```

Or via `M-x customize-face RET antares-dim RET`.

---

## Example configuration

```elisp
(use-package antares
  :load-path "~/elisp/antares"
  :hook ((org-mode text-mode markdown-mode) . antares-mode)
  :custom
  (antares-body-width  80)
  (antares-top-lines    2)
  (antares-typewriter   t)
  (antares-dim-others   t))
```

To change only the dim color without touching other faces:

```elisp
(with-eval-after-load 'antares
  (set-face-attribute 'antares-dim nil :foreground "#3a3a3a"))
```

## Tests

From the repository root, run the ERT suite in a clean Emacs session.

```sh
emacs -Q --batch -l ./antares.el -l test/antares-tests.el -f ert-run-tests-batch-and-exit
```

## License

GPL-3.0-or-later. See [LICENSE](LICENSE).
