;;; antares.el --- Distraction-free writing mode  -*- lexical-binding: t; -*-

;; Copyright (C) 2026 Claudiu

;; Author: Claudiu
;; Version: 0.6.0
;; Package-Requires: ((emacs "27.1"))
;; Keywords: convenience, writing, wp
;; URL: https://github.com/ctanas/antares

;; This file is not part of GNU Emacs.

;; This program is free software; you can redistribute it and/or modify
;; it under the terms of the GNU General Public License as published by
;; the Free Software Foundation, either version 3 of the License, or
;; (at your option) any later version.

;; This program is distributed in the hope that it will be useful,
;; but WITHOUT ANY WARRANTY; without even the implied warranty of
;; MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
;; GNU General Public License for more details.

;; You should have received a copy of the GNU General Public License
;; along with this program.  If not, see <https://www.gnu.org/licenses/>.

;;; Commentary:

;; Antares is a distraction-free minor mode for focused writing.
;;
;; It centers the buffer body at ~80 characters (configurable), removes
;; fringes, enables soft word-wrap via `visual-line-mode', and adds a
;; small top margin so text doesn't start at the very top of the window.
;;
;; Typewriter scrolling keeps the current line vertically centered at all
;; times — as you write and lines accumulate, text scrolls upward, just
;; like paper feeding through a typewriter.
;;
;; Dimming fades every paragraph except the one point is in, keeping your
;; eye on exactly what you are writing.  Paragraphs are separated by
;; blank lines.
;;
;; Margin notes show Org inline footnotes, [fn:: text], Tufte style: a
;; superscript number in the text and the note beside it in the right
;; margin.  Unnumbered notes, [fm:: text], show only in the margin.
;;
;; Usage:
;;   M-x antares-mode          toggle in current buffer
;;   M-x global-antares-mode   toggle in buffers matching `antares-global-modes'
;;   M-x antares-insert-note   insert a margin note at point (C-u: unnumbered)
;;   M-x antares-edit-note     edit (or, by clearing it, delete) a note
;;   M-x antares-toggle-notes  hide all notes, or show them again
;;   M-x antares-target-words  set a word goal, shown in the mode line
;;   M-x antares-target-chars  set a character goal, shown in the mode line
;;
;; Customization:
;;   antares-body-width               - target text column width (default 80)
;;   antares-top-lines                - blank lines added above text (default 2)
;;   antares-typewriter               - keep current line vertically centered
;;   antares-typewriter-skip-commands - commands that never re-center
;;   antares-typewriter-page-commands - paging commands that keep point centered
;;   antares-dim-others               - fade all paragraphs except current
;;   antares-notes                    - show inline notes in the margin
;;   antares-note-min-width           - narrowest margin that shows notes
;;   antares-note-style               - draw notes as images or as text
;;   antares-note-line-height         - line spacing of notes drawn as images
;;   antares-global-modes             - major modes `global-antares-mode' uses

;;; Code:

(require 'seq)

;; Defined in face-remap.el, which is loaded whenever `text-scale-mode' is on.
(defvar text-scale-mode-step)
(defvar text-scale-mode-amount)
;; Also in face-remap.el, loaded by the autoloaded `face-remap-add-relative'
;; before antares has anything to remove.
(declare-function face-remap-remove-relative "face-remap" (cookie))

(defgroup antares nil
  "Distraction-free writing mode."
  :group 'convenience
  :prefix "antares-")

(defcustom antares-body-width 80
  "Target width in columns for the centered text body."
  :type 'natnum
  :initialize #'custom-initialize-default
  :set #'antares--set-and-refresh
  :group 'antares)

(defcustom antares-top-lines 2
  "Number of blank lines added above the buffer content when focused."
  :type 'natnum
  :initialize #'custom-initialize-default
  :set #'antares--set-and-refresh
  :group 'antares)

(defcustom antares-typewriter t
  "When non-nil, keep the current line vertically centered (typewriter scrolling).
As new lines are added the text scrolls upward, like paper through a typewriter."
  :type 'boolean
  :group 'antares)

(defcustom antares-dim-others t
  "When non-nil, fade every paragraph except the one point is in.
Paragraphs are runs of non-blank lines separated by blank lines, so in
a buffer without blank lines the whole buffer is one paragraph and
nothing is faded.  Only the selected window is faded, so other windows
showing the same buffer stay fully readable."
  :type 'boolean
  :group 'antares)

(defcustom antares-global-modes '(text-mode)
  "Major modes (or their derivatives) in which `global-antares-mode' activates.
Each element is checked against the current buffer with `derived-mode-p'.
Defaults to `(text-mode)' so writing-oriented buffers opt in and
special / programming buffers do not.  Set to nil to enable everywhere
except the minibuffer and internal whitespace-prefixed buffers."
  :type '(repeat symbol)
  :group 'antares)

(defcustom antares-typewriter-skip-commands
  '(scroll-left scroll-right
    recenter-top-bottom
    scroll-bar-toolkit-scroll scroll-bar-drag
    scroll-bar-scroll-up scroll-bar-scroll-down
    mouse-drag-region mouse-set-point mouse-set-region
    mouse-save-then-kill antares-margin-click)
  "Commands that do not trigger typewriter re-centering.
Scroll bar and horizontal scroll commands are listed so the user can
scroll freely to read earlier text; mouse commands are listed so text
does not jump under the mouse while clicking or selecting;
`recenter-top-bottom' is listed so its top/middle/bottom cycling keeps
working.
Commands with the `scroll-command' symbol property, such as
`mwheel-scroll', `pixel-scroll-precision' and `scroll-up-command', are
always skipped and need not be listed.
Independently of this list, re-centering only happens after commands
that move point or change the buffer text, so a scrolled view is kept
until the user resumes moving or editing.  Switching to another window
never re-centers it."
  :type '(repeat symbol)
  :group 'antares)

(defcustom antares-typewriter-page-commands
  '(scroll-up-command scroll-down-command scroll-up scroll-down)
  "Paging commands that keep point centered under typewriter scrolling.
After one of these scrolls the window, point moves to the middle line
of the new view, so the next motion does not pull the view back half a
page.  Other scroll commands, such as mouse-wheel scrolling, leave
point where it is so you can read elsewhere and return."
  :type '(repeat symbol)
  :group 'antares)

(defcustom antares-notes t
  "When non-nil, show inline notes in the right margin, Tufte style.
A note is an Org inline footnote, [fn:: TEXT] or [fn:LABEL: TEXT].  In
the text it shows as a superscript number, and its TEXT is shown beside
that line in the right margin.  An unnumbered note, [fm:: TEXT], shows
nothing in the text and its TEXT without a number.  Insert notes with
`antares-insert-note' and change them with `antares-edit-note'."
  :type 'boolean
  :group 'antares)

(defcustom antares-note-min-width 20
  "Narrowest note width, in columns, for showing notes in the margin.
When the right margin leaves less room than this, notes are shown
inline as plain text."
  :type 'natnum
  :group 'antares)

(defcustom antares-note-style 'svg
  "How notes are drawn in the margin.
`svg' draws each note as an image, so its lines can be closer together
than the lines of text beside it (see `antares-note-line-height').
This needs a graphical display with SVG support; elsewhere notes are
drawn as text.  While a buffer shows notes as images, its
`line-spacing' is turned off, because Emacs leaves that spacing blank
in the margin too and it would cut through the images.
`text' draws one line of a note beside each line of text."
  :type '(choice (const :tag "Images, with tight line spacing" svg)
                 (const :tag "Text, one note line per text line" text))
  :group 'antares)

(defcustom antares-note-line-height 1.15
  "Distance between the lines of a note drawn as an image.
It is a multiple of the note's font size, like CSS line-height.  Only
used when `antares-note-style' is `svg'."
  :type 'number
  :group 'antares)

;;; Faces

(defface antares-dim
  '((((class color) (min-colors 88) (background dark))  :foreground "#4a4a4a")
    (((class color) (min-colors 88) (background light)) :foreground "#c0c0c0")
    (t :inherit shadow))
  "Face applied to every paragraph except the current one in `antares-mode'."
  :group 'antares)

(defface antares-margin
  '((t :inherit default))
  "Face for the margins and fringes of windows in `antares-mode'.
It inherits `default', so the space beside the text looks like the
page, whatever background the theme or the Emacs build gives the
`margin' face (Emacs 31 and later) or the `fringe' face.  Give it a
background to color that space."
  :group 'antares)

(defface antares-note
  '((t :height 0.9))
  "Face for the text of notes shown in the margin."
  :group 'antares)

(defface antares-note-marker
  '((((class color) (min-colors 88) (background light)) :foreground "#a00000")
    (((class color) (min-colors 88) (background dark))  :foreground "#e05a5a")
    (((class color)) :foreground "red")
    (t :inherit shadow))
  "Face for note numbers, in the text and in the margin.
Tufte red, #a00000, on light backgrounds; a lighter red on dark ones."
  :group 'antares)

;;; Keymap

(defvar antares-mode-map
  (let ((map (make-sparse-keymap)))
    ;; Clicks in the wide centering margins are otherwise undefined.
    ;; A left-margin click goes to the start of that line, a
    ;; right-margin click to its end, or edits the note clicked on.
    (define-key map [left-margin mouse-1] #'mouse-set-point)
    (define-key map [right-margin mouse-1] #'antares-margin-click)
    ;; A note shows as one number in the text, so delete it as a unit
    ;; rather than its hidden closing or opening bracket.
    (dolist (cmd '(delete-backward-char backward-delete-char-untabify
                   org-delete-backward-char))
      (define-key map (vector 'remap cmd) #'antares-delete-backward-char))
    (dolist (cmd '(delete-char delete-forward-char org-delete-char))
      (define-key map (vector 'remap cmd) #'antares-delete-char))
    (define-key map [remap kill-word] #'antares-kill-word)
    (define-key map [remap backward-kill-word] #'antares-backward-kill-word)
    (dolist (cmd '(kill-line kill-visual-line org-kill-line))
      (define-key map (vector 'remap cmd) #'antares-kill-line))
    ;; Emacs 28 and later scroll with the wheel over margins by themselves.
    (when (and (< emacs-major-version 28) (boundp 'mouse-wheel-down-event))
      (with-no-warnings
        (dolist (event (list mouse-wheel-down-event mouse-wheel-up-event))
          (define-key map (vector 'left-margin event) #'mwheel-scroll)
          (define-key map (vector 'right-margin event) #'mwheel-scroll))))
    map)
  "Keymap for `antares-mode'.")

;;; Internal state (all buffer-local)

(defvar-local antares--active nil
  "Non-nil while the settings applied by `antares--enable' are in effect.
The body of `antares-mode' runs on every call, even when the mode is
already on (e.g. when both `text-mode-hook' and `org-mode-hook' call
it), so this flag keeps setup and teardown from running twice.")

(defvar-local antares--owner nil
  "Buffer whose `antares--enable' created the state in this buffer.
Cloning a buffer copies its local variables, so a clone starts out
pointing at the original's overlays and timer.  Comparing this with
the current buffer detects such a clone even when no clone hook ran.")

(defvar-local antares--face-cookies nil
  "Cookies of the face remappings made by `antares--enable'.")

(defvar-local antares--enabled-visual-line nil
  "Non-nil if `antares-mode' turned on `visual-line-mode' in this buffer.")

(defvar-local antares--disabled-line-numbers nil
  "Non-nil if `antares-mode' turned off `display-line-numbers-mode'.")

(defvar-local antares--stats-timer nil
  "Idle timer used to defer stats recomputation off the keystroke path.")

(defvar-local antares--stats-state nil
  "Buffer state that `antares--stats' was last computed for.
A list (CHARS-MODIFIED-TICK POINT-MIN POINT-MAX), used to skip
recounting when nothing that affects the counts has changed.")

(defvar-local antares--typewriter-state nil
  "Window, point, text and view state before the current command.
A list (WINDOW POINT CHARS-MODIFIED-TICK WINDOW-START), recorded by
`antares--pre-command' and again after each command.  Typewriter
re-centering compares it with the state after the command.")

(defvar-local antares--top nil
  "Overlay holding the top padding.")

(defvar-local antares--dim-before nil
  "Overlay covering text before the current paragraph (dimmed).")

(defvar-local antares--dim-after nil
  "Overlay covering text after the current paragraph (dimmed).")

(defvar-local antares--note-body nil
  "Overlays replacing each note in the text by its number.")

(defvar-local antares--note-lines nil
  "Overlays showing note text in the right margin.")

(defvar-local antares--top-note nil
  "Margin string for the first line, shown at the end of the top padding.
The first padding row starts at the same buffer position as the first
line, so a line prefix there would show on it as well.")

(defvar-local antares--notes-hidden nil
  "Non-nil while `antares-toggle-notes' hides the notes in this buffer.")

;; Keep notes hidden across `revert-buffer' and major mode changes.
(put 'antares--notes-hidden 'permanent-local t)

(defvar-local antares--note-signature nil
  "Inputs of the last note layout, or nil when notes are shown inline.
See `antares--render-notes'.")

(defvar-local antares--note-areas nil
  "Parts of the buffer whose notes are laid out in the margin.
A list of (OUTER-BEG INNER-BEG INNER-END OUTER-END).  Notes between the
outer bounds are laid out.  While point and the window start stay
between inner bounds, no other text can be on screen.")

(defvar-local antares--note-folds nil
  "Visibility of the text in `antares--note-areas' at the last layout.
See `antares--folds'.")

(defvar-local antares--stats ""
  "Mode-line string showing character and word counts.")

(defvar-local antares--target-chars nil
  "Character count goal set by `antares-target-chars', or nil for no goal.")

(defvar-local antares--target-words nil
  "Word count goal set by `antares-target-words', or nil for no goal.")

;; Keep goals across `revert-buffer' and major mode changes, which
;; call `kill-all-local-variables'.
(put 'antares--target-chars 'permanent-local t)
(put 'antares--target-words 'permanent-local t)

;;; Horizontal centering

(defun antares--windows ()
  "Return the live windows showing the current buffer, on all frames."
  (get-buffer-window-list (current-buffer) nil t))

(defun antares--scaled-body-width ()
  "Return `antares-body-width' adjusted for the current text scale factor.
When text is scaled up the characters are wider, so the body occupies
more frame columns; this compensates so the visible line width stays
at `antares-body-width' characters."
  (if (bound-and-true-p text-scale-mode)
      (round (* antares-body-width
                (expt text-scale-mode-step text-scale-mode-amount)))
    antares-body-width))

(defun antares--margin-for-window (win)
  "Compute the left/right margin that centers the text body in WIN.
Scroll bars and window dividers are excluded from the available width,
so the text area itself comes out `antares-body-width' columns wide."
  (let* ((char-width (frame-char-width (window-frame win)))
         (decorations (ceiling (+ (window-scroll-bar-width win)
                                  (window-right-divider-width win))
                               char-width))
         (available (- (window-total-width win) decorations)))
    (max 0 (/ (- available (antares--scaled-body-width)) 2))))

(defvar antares--min-margins (cons 0 0)
  "Unique value inherited by windows split while Antares is active.")

(defun antares--saved-window (win)
  "Return WIN's original settings, including inherited Antares margins."
  (let ((saved (window-parameter win 'antares)))
    (cond
     ((consp saved) saved)
     ;; Splitting copies margins, fringes and the min-margins parameter
     ;; but not our saved settings.  Older versions only recorded t.
     ((or saved (eq (window-parameter win 'min-margins) antares--min-margins))
      (with-current-buffer (window-buffer win)
        (list (current-buffer) (cons left-margin-width right-margin-width)
              (list left-fringe-width right-fringe-width fringes-outside-margins)
              nil))))))

(defun antares--apply-to-window (win)
  "Center the text body in WIN and hide its fringes."
  ;; Save the window's settings once.  Switching buffers resets margins
  ;; and nonpersistent fringes, but leaves parameters in place.
  (let ((saved (window-parameter win 'antares)))
    (unless (eq (car-safe saved) (current-buffer))
      (when (consp saved) (antares--restore-window win))
      (set-window-parameter
       win 'antares
       (or (antares--saved-window win)
           (list (current-buffer) (window-margins win) (window-fringes win)
                 (window-parameter win 'min-margins))))))
  (let ((m (antares--margin-for-window win)))
    (set-window-margins win m m))
  (set-window-fringes win 0 0)
  ;; Margins count toward a window's minimum width, so without this the
  ;; wide centering margins make `split-window' refuse side-by-side
  ;; splits ("Window too small for splitting") and block resizing.
  (set-window-parameter win 'min-margins antares--min-margins))

(defun antares--restore-window (win)
  "Restore the settings Antares replaced in WIN.
Keep the new buffer's margins and fringes after a buffer switch,
except for fringes that were explicitly persistent."
  (let* ((saved (antares--saved-window win))
         (same (eq (car saved) (window-buffer win)))
         (margins (nth 1 saved))
         (fringes (nth 2 saved)))
    (when saved
      (when same
        (set-window-margins win (car margins) (cdr margins)))
      (when (or same (nth 3 fringes))
        (apply #'set-window-fringes win fringes))
      (set-window-parameter win 'min-margins (nth 3 saved))
      (set-window-parameter win 'antares nil))))

(defun antares--reapply ()
  "Reapply antares settings to all windows showing the current buffer."
  (when antares--active
    (dolist (win (antares--windows))
      (antares--apply-to-window win))
    (antares--render-notes)))

(defun antares--on-size-change (win)
  "Recenter the text body in WIN after its size changed.
Buffer-local `window-size-change-functions' receive the window."
  (when antares--active
    (antares--apply-to-window win)
    (antares--render-notes)))

(defun antares--forget-windows (frame)
  "Clear antares window parameters from windows on FRAME that left antares.
`set-window-buffer' resets a window's margins and fringes but keeps its
parameters, so a window that switched to another buffer would keep the
`min-margins' setting made by `antares--apply-to-window'.  Runs from
the global `window-buffer-change-functions'."
  (dolist (win (window-list frame 'never))
    (let ((saved (window-parameter win 'antares)))
      (cond
       ((and (consp saved) (not (eq (car saved) (window-buffer win))))
        (antares--restore-window win))
       ((and (not saved)
             (eq (window-parameter win 'min-margins) antares--min-margins)
             (not (buffer-local-value 'antares--active (window-buffer win))))
        (set-window-parameter win 'min-margins nil))))))

(defun antares--window-splittable-p (orig window &optional horizontal)
  "Call ORIG, `window-splittable-p', on WINDOW ignoring antares margins.
`window-splittable-p' compares the text-area width with
`split-width-threshold', so the wide centering margins would otherwise
stop `display-buffer' from ever placing a window beside an antares
window, however wide the frame.  HORIZONTAL is passed to ORIG."
  (if (and horizontal
           (window-live-p window)
           (buffer-local-value 'antares--active (window-buffer window)))
      (let ((margins (window-margins window)))
        (set-window-margins window nil nil)
        (unwind-protect
            (funcall orig window horizontal)
          (set-window-margins window (car margins) (cdr margins))))
    (funcall orig window horizontal)))

(advice-add 'window-splittable-p :around #'antares--window-splittable-p)

;;; Top padding overlay

(defun antares--update-top ()
  "Keep the top-padding overlay at the start of the accessible text.
Following `point-min' keeps the padding visible above a narrowed region
\(e.g. `org-narrow-to-subtree') and returns it to the real buffer start
after widening."
  (if (> antares-top-lines 0)
      ;; The padding rows start at the same buffer position as the first
      ;; line, so without empty prefixes of their own they would repeat
      ;; that line's prefix, such as a margin note.
      (let ((pad (concat (propertize (make-string antares-top-lines ?\n)
                                     'line-prefix "" 'wrap-prefix "")
                         antares--top-note)))
        (if (and antares--top
                 (eq (overlay-buffer antares--top) (current-buffer)))
            (unless (= (overlay-start antares--top) (point-min))
              (move-overlay antares--top (point-min) (point-min)))
          (setq antares--top (make-overlay (point-min) (point-min)))
          (overlay-put antares--top 'antares t))
        (unless (equal-including-properties
                 (overlay-get antares--top 'before-string) pad)
          (overlay-put antares--top 'before-string pad)))
    (when antares--top
      (delete-overlay antares--top)
      (setq antares--top nil))))

(defun antares--set-and-refresh (symbol value)
  "Set SYMBOL to VALUE and re-lay out every buffer in `antares-mode'.
This is the `:set' function of options that are otherwise only read
when the layout is recomputed."
  (set-default symbol value)
  (dolist (buf (buffer-list))
    (with-current-buffer buf
      (when antares--active
        (antares--check-owner)
        (antares--update-top)
        (antares--reapply)))))

;;; Typewriter scrolling

(defun antares--typewriter-scroll ()
  "Center the current line in the selected window.
Does nothing when the current buffer is not the one shown in the
selected window (e.g. when toggled from a hook against an off-screen
buffer), since `recenter' would error in that case."
  (when (eq (current-buffer) (window-buffer (selected-window)))
    (recenter)))

(defun antares--typewriter-state-now ()
  "Return the current state, in the form of `antares--typewriter-state'."
  (list (selected-window) (point) (buffer-chars-modified-tick) (window-start)))

(defun antares--pre-command ()
  "Record the typewriter state before a command runs.
Recording it here, not only after the previous command, keeps point
moves made by redisplay in between (e.g. after dragging the scroll
bar) from counting as movement by this command."
  (when antares--active
    (setq antares--typewriter-state (antares--typewriter-state-now))))

(defun antares--maybe-typewriter-scroll ()
  "Recenter if the last command moved point or changed the text.
Switching windows is not movement, so it never re-centers.  After a
command in `antares-typewriter-page-commands' scrolls the window,
point moves to the middle line of the new view instead.  Commands that
leave point and text as they were, such as saving or quitting, do not
re-center, so a view the user scrolled to is kept until they resume
moving or editing."
  (let ((old antares--typewriter-state)
        (new (antares--typewriter-state-now)))
    (when (and (eq (car new) (car old))
               (eq (current-buffer) (window-buffer (car new))))
      (cond
       ((and (memq this-command antares-typewriter-page-commands)
             (not (eql (nth 3 new) (nth 3 old))))
        (move-to-window-line nil))
       ((or (and (eql (nth 1 new) (nth 1 old))
                 (eql (nth 2 new) (nth 2 old)))
            (memq this-command antares-typewriter-skip-commands)
            (and (symbolp this-command)
                 (get this-command 'scroll-command))))
       (t
        (recenter))))
    (setq antares--typewriter-state (antares--typewriter-state-now))))

;;; Dimming

(defconst antares--blank-line-regexp "^[ \t\f\r]*$"
  "Regexp matching a blank line, which separates paragraphs.")

(defun antares--make-dim-overlay (beg end)
  "Create a dim overlay from BEG to END."
  (let ((ov (make-overlay beg end nil t nil)))
    (overlay-put ov 'face 'antares-dim)
    (overlay-put ov 'priority 50)
    (overlay-put ov 'antares t)
    ov))

(defun antares--place-dim-overlay (ov beg end win)
  "Make dim overlay OV cover BEG to END in window WIN and return it.
Creates a new overlay when OV is nil or does not belong to the current
buffer.  WIN nil means every window.  When the range is empty, deletes
OV and returns nil.  The overlay is only moved when its bounds change,
since moving an overlay makes redisplay reconsider the text it covers."
  (cond
   ((>= beg end)
    (when ov
      (delete-overlay ov))
    nil)
   (t
    (if (and ov (eq (overlay-buffer ov) (current-buffer)))
        (unless (and (= (overlay-start ov) beg)
                     (= (overlay-end ov) end))
          (move-overlay ov beg end))
      (setq ov (antares--make-dim-overlay beg end)))
    (unless (eq (overlay-get ov 'window) win)
      (overlay-put ov 'window win))
    ov)))

(defun antares--paragraph-bounds ()
  "Return (START . END) of the paragraph around point.
A paragraph is a contiguous run of non-blank lines.  When point is on
a blank line, the range is empty so nothing is highlighted."
  (save-excursion
    (save-match-data
      (beginning-of-line)
      (if (looking-at-p antares--blank-line-regexp)
          (cons (point) (point))
        (let ((bol (point)))
          (cons (if (re-search-backward antares--blank-line-regexp nil t)
                    (line-beginning-position 2)
                  (point-min))
                (progn
                  (goto-char bol)
                  (if (re-search-forward antares--blank-line-regexp nil t)
                      (match-beginning 0)
                    (point-max)))))))))

(defun antares--update-dim ()
  "Reposition dim overlays around the current paragraph.
When a region is active the unshaded zone is expanded to include the
selection so that selected text is never hidden by the dim overlay.
Dimming is limited to the selected window, so other windows showing
this buffer stay fully readable."
  (let* ((bounds (antares--paragraph-bounds))
         (lo (car bounds))
         (hi (cdr bounds))
         (win (and (eq (window-buffer) (current-buffer))
                   (selected-window))))
    ;; Expand the clear zone to cover the active selection so selected
    ;; text is always readable regardless of the dim face.
    (when (use-region-p)
      (setq lo (min lo (region-beginning))
            hi (max hi (region-end))))
    (setq antares--dim-before
          (antares--place-dim-overlay antares--dim-before (point-min) lo win)
          antares--dim-after
          (antares--place-dim-overlay antares--dim-after hi (point-max) win))))

(defun antares--remove-dim-overlays ()
  "Delete both dim overlays."
  (when antares--dim-before
    (delete-overlay antares--dim-before)
    (setq antares--dim-before nil))
  (when antares--dim-after
    (delete-overlay antares--dim-after)
    (setq antares--dim-after nil)))

;;; Margin notes

(defconst antares--note-open-regexp "\\[\\(?:fn:[-_[:alnum:]]*\\|\\(fm:\\)\\):"
  "Regexp matching the start of an inline note, [fn:: or [fn:LABEL:.
It also matches [fm::, the start of an unnumbered note, and then
group 1 matches.")

(defconst antares--note-gap 2
  "Columns left blank between the text body and margin notes.")

(defun antares--note-close (start)
  "Return the position of the `]' closing the note text that begins at START.
Brackets inside the note must balance.  Return nil when the note is
not closed before the end of its paragraph."
  (save-excursion
    (save-match-data
      (goto-char start)
      ;; Stop at the first closing bracket or paragraph break.  Looking
      ;; for the paragraph end separately rescans it for every note.
      (let ((depth 0))
        (catch 'done
          (while (re-search-forward
                  (concat "[][]\\|" antares--blank-line-regexp) nil t)
            (pcase (char-after (match-beginning 0))
              (?\[ (setq depth (1+ depth)))
              (?\] (if (zerop depth)
                       (throw 'done (match-beginning 0))
                     (setq depth (1- depth))))
              (_ (throw 'done nil)))))))))

(defun antares--notes-in (beg end)
  "Return the inline notes that start between BEG and END, in order.
Each note is a list (OPEN START CLOSE NUMBERED): the positions of its
opening `[', of the start of its text, and of its closing `]', and
whether it is a numbered note, [fn:: TEXT], rather than an unnumbered
one, [fm:: TEXT]."
  (save-excursion
    (save-match-data
      (goto-char beg)
      (let (notes)
        (while (re-search-forward antares--note-open-regexp end t)
          (let* ((open (match-beginning 0))
                 (start (match-end 0))
                 (numbered (not (match-beginning 1)))
                 (close (antares--note-close start)))
            (when close
              (push (list open start close numbered) notes)
              (goto-char (1+ close)))))
        (nreverse notes)))))

(defun antares--paragraph-notes (pos)
  "Return the notes in the paragraph containing POS."
  (let ((bounds (save-excursion (goto-char pos) (antares--paragraph-bounds))))
    (antares--notes-in (car bounds) (cdr bounds))))

(defun antares--trim (text)
  "Return TEXT without leading and trailing whitespace."
  (replace-regexp-in-string "\\`[ \t\n]+\\|[ \t\n]+\\'" "" text))

(defun antares--note-text (note)
  "Return the text of NOTE, with runs of whitespace collapsed."
  (antares--trim
   (replace-regexp-in-string
    "[ \t\n]+" " " (buffer-substring-no-properties (nth 1 note) (nth 2 note)))))

(defun antares--superscript (n)
  "Return the number N written in superscript digits."
  (mapconcat (lambda (digit) (string (aref "⁰¹²³⁴⁵⁶⁷⁸⁹" (- digit ?0))))
             (number-to-string n) ""))

(defun antares--wrap (text width)
  "Break TEXT into lines WIDTH display columns wide, preserving properties.
Prefer spaces.  Keep an overwide character intact even if it cannot fit."
  (let ((len (length text))
        (start 0)
        lines)
    (while (< start len)
      (let ((end start) (columns 0) space)
        (while (and (< end len)
                    (<= (+ columns (char-width (aref text end))) width))
          (when (eq (aref text end) ?\s) (setq space end))
          (setq columns (+ columns (char-width (aref text end)))
                end (1+ end)))
        (when (and (< end len) (/= (aref text end) ?\s) space)
          (setq end space))
        (setq end (max (1+ start) end))
        (push (substring text start end) lines)
        (setq start end)
        (while (and (< start len) (eq (aref text start) ?\s))
          (setq start (1+ start)))))
    (nreverse lines)))

(defun antares--sync-overlays (overlays specs)
  "Make OVERLAYS match SPECS, reusing them in order, and return them.
Each spec is (BEG END PROPS).  Only bounds and properties that differ
are changed, so a layout that changes little causes little redisplay."
  (let (result)
    (dolist (spec specs)
      (let ((ov (pop overlays))
            (beg (nth 0 spec))
            (end (nth 1 spec))
            (props (nth 2 spec)))
        ;; A deleted overlay (no buffer) is revived in this buffer.
        (if (and ov (memq (overlay-buffer ov) (list nil (current-buffer))))
            (unless (and (overlay-buffer ov)
                         (= (overlay-start ov) beg)
                         (= (overlay-end ov) end))
              (move-overlay ov beg end (current-buffer)))
          (setq ov (make-overlay beg end nil t nil)))
        (while props
          (unless (equal-including-properties (overlay-get ov (car props))
                                              (cadr props))
            (overlay-put ov (car props) (cadr props)))
          (setq props (cddr props)))
        (push ov result)))
    (dolist (ov overlays)
      (when (eq (overlay-buffer ov) (current-buffer))
        (delete-overlay ov)))
    (nreverse result)))

(defun antares--notes-window ()
  "Return the window to show margin notes in, or nil.
That is the selected window if it shows this buffer, else any window
that does.  Other windows show the notes inline."
  (if (eq (window-buffer) (current-buffer))
      (selected-window)
    (get-buffer-window (current-buffer) t)))

(defun antares--note-width (win)
  "Return the room for note text in WIN's right margin, or nil if too narrow."
  (let ((width (- (or (cdr (window-margins win)) 0) antares--note-gap 1)))
    (and (> width 0) (>= width antares-note-min-width) width)))

(defun antares--note-columns (width win)
  "Return how many characters of buffer text fit in WIDTH columns in WIN.
WIDTH counts columns of the frame's font, but text in the margin follows
the buffer's text scale."
  (if (and (display-graphic-p (window-frame win))
           (assq 'default face-remapping-alist))
      (let ((pixels (* (+ width antares--note-gap)
                       (frame-char-width (window-frame win))))
            (char-width (max 1
                             (aref (query-font (antares--font-in 'default win)) 7)
                             (aref (query-font (antares--font-in 'antares-note win))
                                   7))))
        (max 1 (- (/ pixels char-width) antares--note-gap)))
    width))

(defun antares--next-screen-line (pos win)
  "Return the start of the screen line after the one starting at POS.
Lines are counted as displayed in WIN; return nil at the last line."
  (save-excursion
    (goto-char pos)
    (and (= (vertical-motion 1 win) 1) (point))))

(defun antares--margin-string (row)
  "Return a string that displays ROW in the right margin."
  (propertize " " 'display `((margin right-margin) ,row)))

(defun antares--note-text-cells (note n width dim win)
  "Return the margin cells of NOTE, numbered N, as text WIDTH columns wide.
Each cell is a string showing one line of the note in WIN's margin.
N nil means an unnumbered note.  DIM non-nil fades the text like text
outside the current paragraph; the number keeps its color so notes
stay easy to find."
  (let* ((number (if n (concat (antares--number-string n win) " ") ""))
         (text (concat number
                       (propertize (antares--note-text note) 'face 'antares-note)))
         (gap (make-string antares--note-gap ?\s)))
    (when dim
      (add-face-text-property (length number) (length text) 'antares-dim nil text))
    (mapcar (lambda (row)
              ;; `antares-margin-click' finds the note from this.
              (antares--margin-string
               (propertize (concat gap row) 'antares-note (car note))))
            (antares--wrap text width))))

;;;; Notes drawn as SVG images

(defvar-local antares--saved-line-spacing nil
  "The `line-spacing' setting replaced while notes are drawn as images.
A cons (LOCAL . VALUE), where LOCAL says whether the variable was
buffer-local; nil when `line-spacing' has not been changed.")

(defvar antares--svg-widths (make-hash-table :test #'equal)
  "Cache of text widths in pixels, keyed by (FONT-KEY . TEXT).")

(defconst antares--css-weights
  '((thin . 100) (ultralight . 200) (ultra-light . 200) (extralight . 200)
    (extra-light . 200) (light . 300) (semilight . 350) (semi-light . 350)
    (normal . 400) (regular . 400) (book . 400) (medium . 500)
    (semibold . 600) (semi-bold . 600) (demibold . 600) (demi-bold . 600)
    (bold . 700) (extrabold . 800) (extra-bold . 800) (ultrabold . 800)
    (ultra-bold . 800) (black . 900) (heavy . 900) (ultra-heavy . 900))
  "CSS font weights for Emacs face weights.")

(defconst antares--marker-scale 0.65
  "Size of note numbers drawn as images, relative to the text beside them.")

(defun antares--images-p (win)
  "Return non-nil if WIN can show notes and their numbers as SVG images."
  (and (display-images-p (window-frame win))
       (image-type-available-p 'svg)))

(defun antares--svg-notes-p (win)
  "Return non-nil if margin notes in WIN are drawn as SVG images."
  (and (eq antares-note-style 'svg)
       (antares--images-p win)))

(defun antares--set-line-spacing (zero)
  "Set `line-spacing' to 0 if ZERO is non-nil, else restore it.
Emacs leaves the `line-spacing' gap blank under every screen line, in
the margins too, and an image cannot fill it without making the line
taller.  Notes drawn as images therefore need it gone to be continuous.
The value nil would not do: it means the frame's `line-spacing'."
  (cond
   ((and zero (not antares--saved-line-spacing))
    (setq antares--saved-line-spacing
          (cons (local-variable-p 'line-spacing) line-spacing))
    (setq-local line-spacing 0))
   ((and (not zero) antares--saved-line-spacing)
    (if (car antares--saved-line-spacing)
        (setq-local line-spacing (cdr antares--saved-line-spacing))
      (kill-local-variable 'line-spacing))
    (setq antares--saved-line-spacing nil))))

(defun antares--hex (color frame)
  "Return COLOR, as shown on FRAME, in #RRGGBB form."
  (let ((values (color-values color frame)))
    (if values
        (apply #'format "#%02x%02x%02x"
               (mapcar (lambda (value) (ash value -8)) values))
      "#000000")))

(defun antares--remapped-face (face)
  "Return FACE as a list of faces that spells out this buffer's text scale.
The list ends with the `default' face as remapped in this buffer, e.g.
by `text-scale-mode', for functions that ignore the remapping."
  (let ((remap (cdr (assq 'default face-remapping-alist))))
    (append (unless (eq face 'default) (list face))
            (cond ((null remap) nil)
                  ((and (consp remap) (not (keywordp (car remap)))) remap)
                  (t (list remap)))
            (list 'default))))

(defun antares--font-in (face win)
  "Return the font object of FACE in WIN at this buffer's text scale."
  (let ((faces (antares--remapped-face face))
        ;; The remapping is spelled out in FACES; don't apply it twice.
        (face-remapping-alist nil))
    (font-at 0 win (propertize " " 'face faces))))

(defun antares--font-attributes (font)
  "Return the family, weight, width and slant of FONT as a list."
  (let ((family (font-get font :family)))
    (list (and family (format "%s" family))
          (font-get font :weight)
          (font-get font :width)
          (font-get font :slant))))

(defun antares--svg-key (win)
  "Return the inputs of `antares--svg-metrics' for WIN.
They are cheap to compute, so a change in them can be checked after
every command."
  (let* ((frame (window-frame win))
         (body (antares--font-in 'default win))
         (note (antares--font-in 'antares-note win)))
    (list body
          note
          (antares--font-attributes body)
          (antares--font-attributes note)
          (face-foreground 'antares-note frame 'default)
          (face-foreground 'antares-dim frame 'default)
          (face-foreground 'antares-note-marker frame 'default)
          (window-margins win)
          (frame-char-width frame)
          antares-note-line-height)))

(defun antares--svg-font (family weight width slant)
  "Return SVG attributes selecting the font of a face.
FAMILY, WEIGHT, WIDTH and SLANT are the face's attributes."
  (format "font-family=\"%s\" font-weight=\"%d\" font-stretch=\"%s\" font-style=\"%s\""
          (antares--xml-escape (if (stringp family) family "monospace"))
          (or (cdr (assq weight antares--css-weights)) 400)
          (if (memq width '(ultra-condensed extra-condensed condensed
                            semi-condensed semi-expanded expanded
                            extra-expanded ultra-expanded))
              width
            'normal)
          (if (memq slant '(italic oblique)) slant 'normal)))

(defun antares--svg-metrics (win)
  "Return what drawing notes as images in WIN needs to know, as a plist."
  (pcase-let* ((frame (window-frame win))
               (`(,body-font ,note-font ,body-face ,note-face
                  ,fg ,dim ,marker ,margins ,char-width ,line-height)
                (antares--svg-key win))
               (body (query-font body-font))
               (note (query-font note-font))
               ;; Screen lines are as tall as the body font once
               ;; `line-spacing' is gone.
               (row (+ (aref body 4) (aref body 5)))
               (size (aref note 2)))
    (list :row row
          :ascent (aref body 4)
          :body-size (aref body 2)
          :body-char-width (aref body 7)
          :body-font (apply #'antares--svg-font body-face)
          :size size
          :line (* size line-height)
          :width (* char-width (1- (or (cdr margins) 0)))
          :gap (* char-width antares--note-gap)
          :font-key (aref note 0)
          :char-width (aref note 7)
          :font (apply #'antares--svg-font note-face)
          :fg (antares--hex fg frame)
          :dim (antares--hex dim frame)
          :marker (antares--hex marker frame))))

(defun antares--marker-image (n metrics)
  "Return an image of note number N, raised like a superscript.
It is drawn in the text's own font and is no taller than the text above
the baseline, so it never makes its screen line taller, as superscript
digits taken from another font can.  METRICS comes from
`antares--svg-metrics'."
  (let* ((digits (number-to-string n))
         (ascent (plist-get metrics :ascent))
         (size (* antares--marker-scale (plist-get metrics :body-size)))
         (width (ceiling (+ 2 (* antares--marker-scale (length digits)
                                 (plist-get metrics :body-char-width))))))
    (create-image
     (format "<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"%d\" height=\"%d\"><text x=\"1\" y=\"%.2f\" %s font-size=\"%.2f\" fill=\"%s\">%s</text></svg>"
             width ascent (* 0.55 ascent) (plist-get metrics :body-font)
             size (plist-get metrics :marker) digits)
     'svg t :scale 1.0 :ascent 100)))

(defun antares--number-string (n win)
  "Return note number N as text for WIN.
On a text terminal that is superscript digits.  On a graphical display
it is small ordinary digits: the fonts holding superscript digits often
have taller lines than the text font, which would make the screen line
taller."
  (if (display-graphic-p (window-frame win))
      (propertize (number-to-string n)
                  'face '((:height 0.7) antares-note-marker))
    (propertize (antares--superscript n) 'face 'antares-note-marker)))

(defun antares--svg-text-width (text metrics)
  "Return the width in pixels of TEXT in the note font of METRICS."
  (let ((key (cons (plist-get metrics :font-key) text)))
    (or (gethash key antares--svg-widths)
        (progn
          (when (> (hash-table-count antares--svg-widths) 20000)
            (clrhash antares--svg-widths))
          (puthash key
                   (let ((string (propertize
                                  text 'face
                                  (if (>= emacs-major-version 30)
                                      'antares-note
                                    (antares--remapped-face 'antares-note)))))
                     (cond
                      ;; Since Emacs 30 the width can follow this
                      ;; buffer's face remapping, e.g. `text-scale-mode'.
                      ((>= emacs-major-version 30)
                       (funcall #'string-pixel-width string (current-buffer)))
                      ((fboundp 'string-pixel-width)
                       (string-pixel-width string))
                      (t (* (length text) (plist-get metrics :char-width)))))
                   antares--svg-widths)))))

(defun antares--svg-lines (text indent limit metrics)
  "Break TEXT into lines at most LIMIT pixels wide.
The first line starts INDENT pixels in.  Measure with METRICS and
split long words at the longest prefix that fits."
  (let ((space (antares--svg-text-width " " metrics))
        (available (- limit indent))
        line lines)
    (dolist (word (split-string text " " t))
      (let ((width (antares--svg-text-width word metrics)))
        (when (and line (> (+ space width) available))
          (push (mapconcat #'identity (nreverse line) " ") lines)
          (setq line nil available limit))
        (while (and (> width available) (> (length word) 0))
          ;; The number may leave too little room for even one glyph.
          (let ((lo 0) (hi (length word)))
            (while (> (- hi lo) 1)
              (let ((mid (/ (+ lo hi) 2)))
                (if (<= (antares--svg-text-width (substring word 0 mid) metrics)
                        available)
                    (setq lo mid)
                  (setq hi mid))))
            (when (and (zerop lo) (= available limit)) (setq lo 1))
            (push (substring word 0 lo) lines)
            (setq word (substring word lo)
                  width (antares--svg-text-width word metrics)
                  available limit)))
        (unless (equal word "")
          (setq available (- available width (if line space 0)))
          (push word line))))
    (when line
      (push (mapconcat #'identity (nreverse line) " ") lines))
    (or (nreverse lines) (list ""))))

(defun antares--xml-escape (text)
  "Return TEXT with the characters special in XML escaped."
  (replace-regexp-in-string
   "[&<>\"']"
   (lambda (char)
     (cdr (assoc char '(("&" . "&amp;") ("<" . "&lt;") (">" . "&gt;")
                        ("\"" . "&quot;") ("'" . "&apos;")))))
   text t t))

(defun antares--note-svg-cells (note n dim metrics)
  "Return the margin cells of NOTE, numbered N, drawn as one SVG image.
The lines of the note are `antares-note-line-height' apart, closer than
the screen lines beside them, and the image is cut into one slice per
screen line.  N nil means an unnumbered note.  DIM non-nil fades the
text but not the number.  METRICS comes from `antares--svg-metrics'."
  (let* ((row (plist-get metrics :row))
         (size (plist-get metrics :size))
         (step (plist-get metrics :line))
         (gap (plist-get metrics :gap))
         (width (max 1 (plist-get metrics :width)))
         (digits (and n (number-to-string n)))
         ;; The number is smaller and raised, like the one in the text.
         (indent (if digits
                     (+ (* antares--marker-scale
                           (antares--svg-text-width digits metrics))
                        (antares--svg-text-width " " metrics))
                   0))
         ;; Leave a little slack: the image's text may come out a bit
         ;; wider than Emacs measures it.
         (lines (antares--svg-lines (antares--note-text note) indent
                                    (* 0.96 (- width gap)) metrics))
         ;; The first line sits on the baseline of the text beside it.
         (base (plist-get metrics :ascent))
         (height (+ base (* step (1- (length lines))) (* 0.3 size)))
         (slices (max 1 (ceiling height row)))
         (y base)
         (x (+ gap indent))
         (svg
          (concat
           (format "<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"%d\" height=\"%d\">"
                   width (* slices row))
           (format "<g %s font-size=\"%s\" fill=\"%s\">"
                   (plist-get metrics :font) size
                   (plist-get metrics (if dim :dim :fg)))
           (if digits
               (format "<text x=\"%d\" y=\"%.2f\" font-size=\"%.2f\" fill=\"%s\">%s</text>"
                       gap (- base (* 0.4 size)) (* antares--marker-scale size)
                       (plist-get metrics :marker) digits)
             "")
           (mapconcat
            (lambda (line)
              (prog1
                  (format "<text x=\"%.2f\" y=\"%.2f\">%s</text>"
                          x y (antares--xml-escape line))
                (setq y (+ y step)
                      x gap)))
            lines "")
           "</g></svg>"))
         (image (create-image svg 'svg t
                              ;; No automatic scaling: the image must be
                              ;; exactly as tall as the screen lines.
                              :scale 1.0
                              ;; Put the body baseline at the same height
                              ;; in each slice as in its screen line.
                              :ascent (min 100 (ceiling (* 100.0 base) row)))))
    (let (cells)
      (dotimes (k slices)
        (push (propertize " "
                          'display `((slice 0 ,(* k row) ,width ,row)
                                     ((margin right-margin) ,image))
                          ;; `antares-margin-click' finds the note from this.
                          'antares-note (car note))
              cells))
      (nreverse cells))))

(defun antares--note-line-spec (pos cell win)
  "Return an overlay spec showing CELL beside the screen line starting at POS.
The cell goes in the `line-prefix' or `wrap-prefix' of that line, ahead
of any prefix already there (e.g. from `org-indent-mode')."
  (let* ((prop (if (or (= pos (point-min)) (eq (char-before pos) ?\n))
                   'line-prefix
                 'wrap-prefix))
         (existing (get-text-property pos prop))
         (value (concat cell
                        (cond ((stringp existing) existing)
                              (existing (propertize " " 'display existing))))))
    (list pos (1+ pos)
          (list 'line-prefix (and (eq prop 'line-prefix) value)
                'wrap-prefix (and (eq prop 'wrap-prefix) value)
                'after-string nil
                'window win
                'antares t))))

(defun antares--area-around (pos win)
  "Return an element of `antares--note-areas' for the text around POS in WIN.
Distances are in screen lines, so folded text and notes take no room."
  (save-excursion
    (let ((height (max 1 (window-body-height win)))
          (pos (max (point-min) (min (point-max) pos)))
          inner-beg inner-end)
      (goto-char pos)
      (vertical-motion (- height) win)
      (setq inner-beg (point))
      (vertical-motion (* -2 height) win)
      (let ((outer-beg (point)))
        (goto-char pos)
        ;; At the last line this stops at its start or its end.
        (when (< (vertical-motion height win) height)
          (goto-char (point-max)))
        (setq inner-end (point))
        (when (< (vertical-motion (* 2 height) win) (* 2 height))
          (goto-char (point-max)))
        (list outer-beg inner-beg inner-end (point))))))

(defun antares--in-area-p (pos areas)
  "Return non-nil if POS is between the inner bounds of one of AREAS."
  (seq-some (lambda (area) (<= (nth 1 area) pos (nth 2 area))) areas))

(defun antares--compute-note-areas (win)
  "Return the value of `antares--note-areas' for WIN.
Redisplay shows either the text at the window start or, if point has
moved away from there, the text around point, so cover both."
  (let ((areas (list (antares--area-around (window-point win) win)))
        (start (max (point-min) (min (point-max) (window-start win)))))
    (if (antares--in-area-p start areas)
        areas
      (cons (antares--area-around start win) areas))))

(defun antares--areas-cover-p (win)
  "Return non-nil if `antares--note-areas' cover what WIN can show."
  (and (antares--in-area-p (window-point win) antares--note-areas)
       (antares--in-area-p (max (point-min) (min (point-max) (window-start win)))
                           antares--note-areas)))

(defun antares--folds (areas)
  "Return the places in AREAS where text becomes hidden or visible.
Folding can change this without touching the buffer modification tick,
and it moves the screen lines that notes are shown beside."
  (let (folds)
    (dolist (area areas)
      (let ((pos (car area))
            (end (nth 3 area))
            (last 'none))
        (while (< pos end)
          (let ((hidden (and (invisible-p pos) t)))
            (unless (eq hidden last)
              (push (cons pos hidden) folds)
              (setq last hidden)))
          (setq pos (next-single-char-property-change pos 'invisible nil end)))))
    folds))

(defun antares--on-scroll (win _start)
  "Lay out the notes that scrolling WIN brings into view.
Commands in this buffer do that by themselves; this is for scrolling
from elsewhere, e.g. with `scroll-other-window'."
  (with-current-buffer (window-buffer win)
    (when (and antares--active
               antares--note-areas
               (eq win (antares--notes-window))
               (not (antares--areas-cover-p win)))
      (condition-case err
          (antares--render-notes)
        (error (message "antares: %s" (error-message-string err)))))))

(defun antares--note-line-specs (notes win cells)
  "Return overlay specs showing NOTES in WIN's right margin.
Notes outside `antares--note-areas' are counted but not laid out.
CELLS is called with a note, its number (nil if it is unnumbered) and
whether to dim it, and returns the note's margin cells, one per screen
line.  Unnumbered notes do not count toward the numbers.  Each note starts
beside the screen line holding its number, or below the previous note
when that one is still running, as in Tufte's layout.  Cells that run
past the last screen line are shown after the end of the buffer.  The
value is (SPECS . TOP-CELL), where TOP-CELL is the cell for the first
line when the top padding must show it (see `antares--top-note')."
  (let ((bounds (and antares-dim-others (antares--paragraph-bounds)))
        (padded (and antares--top (= (overlay-start antares--top) (point-min))))
        (n 0)
        prev specs overflow top-row)
    (dolist (note notes)
      (when (nth 3 note)
        (setq n (1+ n)))
      (let ((open (car note)))
        ;; Skip notes far off screen, and notes hidden by folding, e.g.
        ;; under a folded Org heading.
        (when (and (seq-some (lambda (area) (<= (car area) open (nth 3 area)))
                             antares--note-areas)
                   (not (invisible-p open)))
          (let ((line (unless overflow
                        (let ((anchor (save-excursion
                                        (goto-char open)
                                        (vertical-motion 0 win)
                                        (point))))
                          (if (and prev (<= anchor prev))
                              (antares--next-screen-line prev win)
                            anchor))))
                (dim (and bounds (or (< open (car bounds))
                                     (>= open (cdr bounds))))))
            (dolist (cell (funcall cells note (and (nth 3 note) n) dim))
              (if (and line (< line (point-max)))
                  (progn
                    (if (and padded (= line (point-min)))
                        (setq top-row cell)
                      (push (antares--note-line-spec line cell win) specs))
                    (setq prev line
                          line (antares--next-screen-line line win)))
                ;; The first cell past the end goes on the empty last
                ;; line when there is one, the rest on new lines.
                (push (concat (unless (and line (not overflow)
                                           (save-excursion (goto-char line) (bolp)))
                                "\n")
                              cell)
                      overflow)
                (setq line nil)))))))
    (when overflow
      (push (list (point-max) (point-max)
                  (list 'line-prefix nil
                        'wrap-prefix nil
                        ;; Without the `cursor' property the cursor
                        ;; would show below the note, not at point.
                        'after-string (apply #'concat (propertize " " 'cursor t)
                                             (nreverse overflow))
                        'window win
                        'antares t))
            specs))
    (cons (nreverse specs) top-row)))

(defun antares--render-notes ()
  "Show the buffer's notes in the right margin, or inline if there is no room.
Notes are laid out for the window from `antares--notes-window', as
images or as text (see `antares-note-style'), or hidden altogether
while `antares-toggle-notes' says so.  Only notes near the visible text
are laid out, so the time this takes does not grow with the length of
the buffer.  The layout is redone only when its inputs changed since the
last time."
  (let* ((win (antares--notes-window))
         (hidden (and win antares--notes-hidden))
         (width (and win antares-notes (not hidden) (antares--note-width win)))
         ;; Numbers in the text are images whenever images can be shown,
         ;; whatever the note style (see `antares--marker-image').
         (images (and width (antares--images-p win)))
         (svg (and images (eq antares-note-style 'svg)))
         (columns (and width (not svg) (antares--note-columns width win)))
         (signature
          (and (or width hidden)
               (list win width columns hidden antares-note-style
                     (window-body-width win) (window-body-height win)
                     (buffer-modified-tick) (point-min) (point-max)
                     antares-top-lines
                     (and images (antares--svg-key win))
                     (and antares-dim-others (antares--paragraph-bounds))))))
    (unless (and (equal signature antares--note-signature)
                 (or (null antares--note-areas)
                     (and (antares--areas-cover-p win)
                          (equal (antares--folds antares--note-areas)
                                 antares--note-folds))))
      (let ((notes (and signature (antares--notes-in (point-min) (point-max))))
            (metrics (and images (antares--svg-metrics win)))
            (n 0))
        (antares--set-line-spacing (and svg notes))
        ;; Replace the notes by their numbers first: the margin layout
        ;; depends on how the text wraps without them.  Unnumbered notes
        ;; leave nothing in the text.
        (setq antares--note-body
              (antares--sync-overlays
               antares--note-body
               (mapcar (lambda (note)
                         (when (nth 3 note)
                           (setq n (1+ n)))
                         (list (nth 0 note) (1+ (nth 2 note))
                               (list 'display
                                     (cond ((or hidden (not (nth 3 note))) "")
                                           (metrics (antares--marker-image n metrics))
                                           (t (antares--number-string n win)))
                                     ;; The number takes the face of the
                                     ;; text it replaces, e.g. Org's
                                     ;; underlined `org-footnote'.
                                     'face '(:underline nil :overline nil
                                             :strike-through nil :box nil)
                                     'window win
                                     'antares-note-body t
                                     'antares t)))
                       notes)))
        ;; Take the old margin rows out of the way while measuring: they
        ;; carry copies of other line prefixes (e.g. from `org-indent-mode')
        ;; that may be stale and would change how lines wrap.
        (dolist (ov antares--note-lines)
          (when (eq (overlay-buffer ov) (current-buffer))
            (delete-overlay ov)))
        (setq antares--note-areas (and notes width
                                       (antares--compute-note-areas win))
              antares--note-folds (antares--folds antares--note-areas))
        (let ((layout
               (and notes width
                    (antares--note-line-specs
                     notes win
                     (if svg
                         (lambda (note n dim)
                           (antares--note-svg-cells note n dim metrics))
                       (lambda (note n dim)
                         (antares--note-text-cells note n columns dim win)))))))
          (setq antares--note-lines
                (antares--sync-overlays antares--note-lines (car layout)))
          (unless (equal-including-properties (cdr layout) antares--top-note)
            (setq antares--top-note (cdr layout))
            (antares--update-top))
          (setq antares--note-signature signature))))))

(defun antares--check-note-text (text)
  "Reject TEXT that would create an incomplete inline note."
  (when (string-match-p "\n[ \t\f\r]*\n" text)
    (user-error "A note cannot contain a blank line"))
  (let ((depth 0))
    (dolist (char (string-to-list text))
      (cond ((eq char ?\[) (setq depth (1+ depth)))
            ((eq char ?\]) (setq depth (1- depth))))
      (when (< depth 0)
        (user-error "Brackets in a note must balance")))
    (unless (= depth 0)
      (user-error "Brackets in a note must balance"))))

(defun antares--read-note (initial unnumbered)
  "Read note text starting with INITIAL, prompting for UNNUMBERED if set."
  (antares--trim (read-string (if unnumbered "Unnumbered note: " "Note: ")
                              initial)))

(defun antares--note-near (pos)
  "Return the note containing POS or the closest one in its paragraph.
Prefer the preceding note when POS is equally close to two notes."
  (let (best distance)
    (dolist (note (antares--paragraph-notes pos) best)
      (let ((d (max 0 (- (car note) pos) (- pos (1+ (nth 2 note))))))
        (when (or (null distance) (< d distance))
          (setq best note distance d))))))

(defun antares--delete-note (note)
  "Delete NOTE from the buffer."
  (delete-region (nth 0 note) (1+ (nth 2 note)))
  (message "Note deleted (undo restores it)"))

(defun antares-insert-note (text &optional unnumbered)
  "Insert a note with TEXT at point.
The note is written inline as an Org footnote, [fn:: TEXT].  In
`antares-mode' it shows as a number in the text, with TEXT beside it
in the right margin.  With UNNUMBERED non-nil (interactively, with a
prefix argument), insert an unnumbered note, [fm:: TEXT], instead: it
shows only in the margin, with no number in the text or before TEXT.
Interactively, read TEXT in the minibuffer."
  (interactive (list (antares--read-note nil current-prefix-arg)
                     current-prefix-arg))
  (antares--check-note-text text)
  (if (string= text "")
      (message "Empty note not inserted")
    (insert (if unnumbered "[fm:: " "[fn:: ") text "]")
    (when antares--notes-hidden
      (message "Note inserted; notes are hidden (`antares-toggle-notes' shows them)"))))

(defun antares-toggle-notes ()
  "Hide all notes in this buffer, or show them again.
Hidden notes take no room: their numbers disappear from the text and
nothing is shown in the margin.  The notes stay in the buffer."
  (interactive)
  (unless antares--active
    (user-error "Antares mode is not enabled in this buffer"))
  (setq antares--notes-hidden (not antares--notes-hidden))
  (antares--render-notes)
  (message (if antares--notes-hidden "Notes hidden" "Notes shown")))

(defun antares-edit-note ()
  "Edit the note next to point in the minibuffer.
Uses the note just before or after point, else the nearest one in the
paragraph.  Clearing the text deletes the note."
  (interactive)
  (antares--edit-note (or (antares--note-near (point))
                          (user-error "No note here"))))

(defun antares--edit-note (note)
  "Edit the specific NOTE selected by keyboard or mouse."
  (let* ((open (copy-marker (nth 0 note)))
         (text (antares--read-note (antares--note-text note) (not (nth 3 note)))))
    (antares--check-note-text text)
    ;; Find the note again: the buffer may have changed while reading.
    (setq note (seq-find (lambda (n) (= (car n) open))
                         (antares--paragraph-notes open)))
    (set-marker open nil)
    (cond ((null note) (user-error "The note is gone"))
          ((string= text "") (antares--delete-note note))
          (t (save-excursion
               (goto-char (nth 1 note))
               (delete-region (nth 1 note) (nth 2 note))
               (insert " " text))))))

(defun antares-margin-click (event)
  "Edit the margin note clicked on, or move point to the clicked line.
EVENT is the mouse click."
  (interactive "e")
  (let* ((posn (event-start event))
         (object (posn-string posn))
         (open (and (consp object) (stringp (car object)) (cdr object)
                    (get-text-property (cdr object) 'antares-note (car object)))))
    (if (not open)
        (mouse-set-point event)
      (select-window (posn-window posn))
      (goto-char open)
      (antares--edit-note
       (or (seq-find (lambda (note) (= (car note) open))
                     (antares--paragraph-notes open))
           (user-error "The note is gone"))))))

(defun antares--call-original (fallback)
  "Call the command the current one was remapped from, or FALLBACK."
  (call-interactively (if (or (null this-original-command)
                              (eq this-original-command this-command))
                          fallback
                        this-original-command)))

(defun antares--inside-note ()
  "Return the note overlay if point is strictly inside a rendered note."
  (let ((ov (cdr (get-char-property-and-overlay
                  (point) 'antares-note-body (selected-window)))))
    (and ov (< (overlay-start ov) (point)) ov)))

(defun antares--deletion-end (count words)
  "Move COUNT visible units from point and return the resulting position.
For WORDS use word motion.  A numbered note is one unit.  Skip over a
zero-width note without counting the words or characters in its markup."
  (save-excursion
    (let ((step (if (< count 0) -1 1))
          (left (abs count)))
      (while (and (> left 0) (not (if (< step 0) (bobp) (eobp))))
        (if words (forward-word step) (forward-char step))
        (let ((note (antares--inside-note)))
          (when note
            (goto-char (if (< step 0) (overlay-start note) (overlay-end note))))
          (unless (and note (equal (overlay-get note 'display) ""))
            (setq left (1- left)))))
      (when (and (not words) (> left 0))
        (signal (if (< step 0) 'beginning-of-buffer 'end-of-buffer) nil))
      (point))))

(defun antares--extract-visible (beg end)
  "Delete the text from BEG to END, except hidden notes, and return it.
Return nil if there was nothing to delete.  A visible note number that
END would split is deleted whole."
  (let ((notes (seq-filter (lambda (ov)
                             (and (overlay-get ov 'antares-note-body)
                                  (eq (overlay-get ov 'window) (selected-window))))
                           (overlays-in beg end)))
        pieces)
    (dolist (ov notes)
      (when (and (< (overlay-start ov) end (overlay-end ov))
                 (not (equal (overlay-get ov 'display) "")))
        (setq end (overlay-end ov))))
    ;; Work right to left so the remaining buffer positions stay valid.
    (atomic-change-group
      (dolist (ov (sort notes
                        (lambda (a b) (> (overlay-start a) (overlay-start b)))))
        (when (equal (overlay-get ov 'display) "")
          (when (< (overlay-end ov) end)
            (push (filter-buffer-substring (overlay-end ov) end t) pieces))
          (setq end (overlay-start ov))))
      (when (< beg end)
        (push (filter-buffer-substring beg end t) pieces)))
    (and pieces (apply #'concat pieces))))

(defun antares--delete-visible (end kill)
  "Delete to END, retaining hidden notes.  If KILL, save the deleted text."
  (let* ((backward (< end (point)))
         (text (antares--extract-visible (min end (point)) (max end (point)))))
    (when (and kill text)
      (if (eq last-command 'kill-region)
          (kill-append text backward)
        (kill-new text))
      (setq this-command 'kill-region))))

(defun antares--delete (count words fallback)
  "Delete COUNT characters or WORDS, using FALLBACK away from notes."
  ;; Delegate region deletion only to commands that actually perform it.
  ;; In particular, C-d still deletes one character with an active mark.
  (let* ((region (and (not words) (use-region-p) delete-active-region
                      (= (prefix-numeric-value current-prefix-arg) 1)
                      (memq this-original-command
                            '(delete-backward-char backward-delete-char-untabify
                              org-delete-backward-char delete-forward-char))))
         (target (when (and antares--note-body (not region))
                   (if words
                       (save-excursion (forward-word count) (point))
                     (max (point-min) (min (point-max) (+ (point) count)))))))
    (if (and target
             (seq-some (lambda (ov)
                         (and (overlay-get ov 'antares-note-body)
                              (eq (overlay-get ov 'window) (selected-window))))
                       (overlays-in (min target (point)) (max target (point)))))
        (progn
          (when (antares--inside-note)
            (user-error "Use antares-edit-note to edit this note"))
          (antares--delete-visible (antares--deletion-end count words)
                                   (or words current-prefix-arg)))
      (antares--call-original fallback))))

(defun antares-delete-backward-char ()
  "Delete backward, counting each note number as one character.
Skip unnumbered and hidden notes, including with a prefix argument."
  (interactive)
  (antares--delete (- (prefix-numeric-value current-prefix-arg))
                   nil #'delete-backward-char))

(defun antares-delete-char ()
  "Delete forward, counting each note number as one character.
Skip unnumbered and hidden notes, including with a prefix argument."
  (interactive)
  (antares--delete (prefix-numeric-value current-prefix-arg) nil #'delete-char))

(defun antares-kill-word ()
  "Kill words forward without splitting notes or killing hidden notes."
  (interactive)
  (antares--delete (prefix-numeric-value current-prefix-arg) t #'kill-word))

(defun antares-backward-kill-word ()
  "Kill words backward without splitting notes or killing hidden notes."
  (interactive)
  (antares--delete (- (prefix-numeric-value current-prefix-arg))
                   t #'backward-kill-word))

(defun antares--skip-hidden-notes ()
  "Move point past hidden notes that start at point."
  (let (ov)
    (while (setq ov (seq-find (lambda (ov)
                                (and (overlay-get ov 'antares-note-body)
                                     (eq (overlay-get ov 'window) (selected-window))
                                     (equal (overlay-get ov 'display) "")
                                     (= (overlay-start ov) (point))))
                              (overlays-at (point))))
      (goto-char (overlay-end ov)))))

(defun antares-kill-line ()
  "Kill the rest of the line without killing unnumbered or hidden notes.
Otherwise work like the command this replaces, such as `kill-line',
`kill-visual-line' or `org-kill-line'."
  (interactive)
  (let ((command (if (memq this-original-command '(nil antares-kill-line))
                     #'kill-line
                   this-original-command)))
    ;; Our remapping of `kill-line' hides the one of `visual-line-mode'.
    (when (and (eq command 'kill-line) visual-line-mode)
      (setq command (or (lookup-key visual-line-mode-map [remap kill-line])
                        #'kill-visual-line)))
    (if (null antares--note-body)
        (call-interactively command)
      ;; When only hidden notes are left on the line, it looks like its
      ;; end, so kill the line break as there.
      (let ((start (point)))
        (antares--skip-hidden-notes)
        (unless (eolp) (goto-char start)))
      (let* ((original filter-buffer-substring-function)
             (filter-buffer-substring-function
              (lambda (beg end &optional delete)
                (let ((filter-buffer-substring-function original))
                  (if delete
                      (or (antares--extract-visible (min beg end) (max beg end))
                          "")
                    (filter-buffer-substring beg end))))))
        (call-interactively command)))))

;; Like the commands they replace, let `delete-selection-mode' handle
;; an active region.
(put 'antares-delete-backward-char 'delete-selection 'supersede)
(put 'antares-delete-char 'delete-selection 'supersede)

;;; Stats (character and word count)

(defun antares--stats-inputs ()
  "Return the buffer state that the character and word counts depend on."
  (list (buffer-chars-modified-tick) (point-min) (point-max)))

(defun antares--note-markup ()
  "Return (CHARS . WORDS), the size of the markup of the accessible notes.
That is what the counts must leave out to include only the notes' text:
the brackets, the fn or fm, any label, and the space after them."
  (let ((chars 0) (words 0))
    (dolist (note (antares--notes-in (point-min) (point-max)))
      (setq chars (+ chars 1 (- (nth 1 note) (nth 0 note))
                     (save-excursion
                       (goto-char (nth 1 note))
                       (skip-chars-forward " \t" (nth 2 note))))
            words (+ words (count-words (nth 0 note) (nth 1 note)))))
    (cons chars words)))

(defun antares--count-chars ()
  "Return the number of characters in the accessible text.
Line breaks are not counted, matching the \"characters with spaces\"
figure of word processors."
  (let ((lines (count-lines (point-min) (point-max))))
    (- (point-max) (point-min)
       ;; `count-lines' also counts a last line that has no newline.
       (if (save-excursion (goto-char (point-max)) (bolp))
           lines
         (1- lines)))))

(defun antares--update-stats ()
  "Recompute character and word counts and refresh the mode-line string.
The mode line is only forced to redraw when the formatted string has
actually changed, to avoid extra redisplay work on every command."
  (setq antares--stats-state (antares--stats-inputs))
  (let* ((markup (antares--note-markup))
         (chars (- (antares--count-chars) (car markup)))
         (words (- (count-words (point-min) (point-max)) (cdr markup)))
         (pct   (cond
                 ((and antares--target-chars (> antares--target-chars 0))
                  (format " %d%%" (/ (* chars 100) antares--target-chars)))
                 ((and antares--target-words (> antares--target-words 0))
                  (format " %d%%" (/ (* words 100) antares--target-words)))
                 (t "")))
         (new (format "C:%d W:%d%s" chars words pct)))
    (unless (string= new antares--stats)
      (setq antares--stats new)
      (force-mode-line-update))))

(defun antares--schedule-stats ()
  "Schedule a stats recompute for when Emacs next becomes idle.
Nothing is scheduled when the counts are already up to date or a
recompute is already pending.  A pending timer need not be restarted
on each keystroke: idle time starts over with every input event, so a
burst of typing still triggers a single recompute once the user pauses."
  (unless (or (timerp antares--stats-timer)
              (equal antares--stats-state (antares--stats-inputs)))
    (setq antares--stats-timer
          (run-with-idle-timer 0.3 nil
                               #'antares--run-stats-timer
                               (current-buffer)))))

(defun antares--run-stats-timer (buf)
  "Stats timer callback for BUF.
Skips the update if BUF has been killed or has left `antares-mode'."
  (when (buffer-live-p buf)
    (with-current-buffer buf
      (setq antares--stats-timer nil)
      (when antares--active
        (condition-case err
            (antares--update-stats)
          (error (message "antares stats: %s"
                          (error-message-string err))))))))

;;;###autoload
(defun antares-target-chars (n)
  "Set a character count goal of N.
Progress toward the goal is shown as a percentage in the mode line.
Setting N to 0 clears the goal."
  (interactive "nCharacter goal (0 to clear): ")
  (unless antares--active
    (user-error "Antares mode is not enabled in this buffer"))
  (setq antares--target-chars (if (> n 0) n nil)
        antares--target-words nil)
  (antares--update-stats))

;;;###autoload
(defun antares-target-words (n)
  "Set a word count goal of N.
Progress toward the goal is shown as a percentage in the mode line.
Setting N to 0 clears the goal."
  (interactive "nWord goal (0 to clear): ")
  (unless antares--active
    (user-error "Antares mode is not enabled in this buffer"))
  (setq antares--target-words (if (> n 0) n nil)
        antares--target-chars nil)
  (antares--update-stats))

;;; Post-command hook (runs after every command)

(defun antares--post-command ()
  "Drive stats, padding, notes, dimming and typewriter scrolling.
Runs after each command.  Errors are caught so that a bad state never
removes this function from `post-command-hook'."
  (when antares--active
    (condition-case err
        (progn
          (antares--check-owner)
          (antares--schedule-stats)
          (antares--update-top)
          ;; Paging moves point.  Settle it before computing focus, but
          ;; recenter normal edits after the notes have been laid out.
          (let ((paging (and antares-typewriter
                             (memq this-command antares-typewriter-page-commands))))
            (when paging (antares--maybe-typewriter-scroll))
            (antares--render-notes)
            (when (and antares-typewriter (not paging))
              (antares--maybe-typewriter-scroll)))
          (if antares-dim-others
              (antares--update-dim)
            (antares--remove-dim-overlays)))
      (error (message "antares: %s" (error-message-string err))))))

;;; Enable / disable

(defun antares--turn-off ()
  "Turn off `antares-mode' in the current buffer."
  (antares-mode -1))

(defun antares--hide-line-numbers ()
  "Turn off line numbers if they are on, and remember having done so.
Also runs at the end of `after-change-major-mode-hook', because
`global-display-line-numbers-mode' turns them on there, after mode
hooks have turned on `antares-mode'."
  (when (and antares--active (bound-and-true-p display-line-numbers-mode))
    (display-line-numbers-mode -1)
    (setq antares--disabled-line-numbers t)))

(add-hook 'after-change-major-mode-hook #'antares--hide-line-numbers 90)

(defun antares--enable ()
  "Enable antares settings in the current buffer."
  (setq antares--active t
        antares--owner (current-buffer))
  (dolist (win (antares--windows))
    (antares--apply-to-window win))

  ;; `visual-line-mode' sets `word-wrap' and `truncate-lines' itself and
  ;; restores them when turned off, so only the mode needs tracking.
  (unless visual-line-mode
    (visual-line-mode 1)
    (setq antares--enabled-visual-line t))

  (antares--hide-line-numbers)

  ;; Paint the margins, and the fringes hidden by `antares--apply-to-window',
  ;; with `antares-margin'.  A clone already has these remappings.
  (dolist (face '(margin fringe))
    (let ((entry (cdr (assq face face-remapping-alist))))
      (when (and (facep face)
                 (not (and (listp entry) (memq 'antares-margin entry))))
        (push (face-remap-add-relative face 'antares-margin)
              antares--face-cookies))))

  (antares--update-top)

  ;; React to window layout / frame size / text scale changes
  (add-hook 'window-configuration-change-hook #'antares--reapply nil t)
  (add-hook 'window-size-change-functions      #'antares--on-size-change nil t)
  (add-hook 'text-scale-mode-hook              #'antares--reapply nil t)
  (add-hook 'window-scroll-functions           #'antares--on-scroll nil t)
  ;; Global: tidies windows that switched to other buffers.
  (add-hook 'window-buffer-change-functions #'antares--forget-windows)

  ;; Stats, padding, typewriter and dimming
  (add-hook 'pre-command-hook  #'antares--pre-command nil t)
  (add-hook 'post-command-hook #'antares--post-command nil t)

  ;; Every major mode (and `revert-buffer') calls `kill-all-local-variables',
  ;; which resets `antares-mode' without running the mode function and
  ;; would otherwise leave the overlays and window margins behind.
  (add-hook 'change-major-mode-hook #'antares--turn-off nil t)

  ;; Clones (e.g. `clone-indirect-buffer', `org-tree-to-indirect-buffer')
  ;; copy our buffer-local state and need their own.
  (add-hook 'clone-indirect-buffer-hook #'antares--setup-clone nil t)
  (add-hook 'clone-buffer-hook          #'antares--setup-clone nil t)

  ;; Initial pass
  (antares--update-stats)
  (antares--render-notes)
  (when antares-dim-others (antares--update-dim))
  (when antares-typewriter (antares--typewriter-scroll)))

(defun antares--disable ()
  "Restore all settings changed by `antares--enable'."
  (setq antares--active nil)
  (remove-hook 'window-configuration-change-hook #'antares--reapply t)
  (remove-hook 'window-size-change-functions      #'antares--on-size-change t)
  (remove-hook 'text-scale-mode-hook              #'antares--reapply t)
  (remove-hook 'window-scroll-functions           #'antares--on-scroll t)
  (remove-hook 'pre-command-hook                  #'antares--pre-command t)
  (remove-hook 'post-command-hook                 #'antares--post-command t)
  (remove-hook 'change-major-mode-hook            #'antares--turn-off t)
  (remove-hook 'clone-indirect-buffer-hook        #'antares--setup-clone t)
  (remove-hook 'clone-buffer-hook                 #'antares--setup-clone t)

  ;; A clone that was never set up still refers to the original's
  ;; overlays and timer; those are the original's to clean up.
  (unless (eq antares--owner (current-buffer))
    (setq antares--dim-before nil
          antares--dim-after nil
          antares--top nil
          antares--stats-timer nil))

  ;; Cancel any pending stats refresh so it does not fire after disable.
  (when (timerp antares--stats-timer)
    (cancel-timer antares--stats-timer))
  (setq antares--stats-timer nil)

  ;; Only windows still showing this buffer need restoring; any other
  ;; window had its margins and fringes reset by `set-window-buffer'.
  (dolist (win (antares--windows))
    (antares--restore-window win))

  ;; Undo the `line-spacing' change made for notes drawn as images.
  (antares--set-line-spacing nil)

  ;; Give the margins and fringes back their own faces.
  (mapc #'face-remap-remove-relative antares--face-cookies)
  (setq antares--face-cookies nil)

  ;; Remove the padding, note and dim overlays, plus any strays.
  (antares--remove-dim-overlays)
  (save-restriction
    (widen)
    (remove-overlays (point-min) (point-max) 'antares t))
  (setq antares--top nil
        antares--note-body nil
        antares--note-lines nil
        antares--note-signature nil
        antares--note-areas nil
        antares--note-folds nil
        antares--top-note nil
        antares--owner nil)

  ;; Only turn off visual-line-mode if we turned it on and it is still on.
  (when (and antares--enabled-visual-line visual-line-mode)
    (visual-line-mode -1))
  (setq antares--enabled-visual-line nil)

  ;; Restore line numbers only if we disabled them and the user hasn't
  ;; turned them back on themselves in the meantime.
  (when (and antares--disabled-line-numbers
             (not (bound-and-true-p display-line-numbers-mode)))
    (display-line-numbers-mode 1))
  (setq antares--disabled-line-numbers nil)

  (setq antares--stats ""
        antares--stats-state nil
        antares--typewriter-state nil)
  (force-mode-line-update))

(defun antares--setup-clone ()
  "Give a buffer cloned from an `antares-mode' buffer its own state.
Cloning copies buffer-local variables, so the clone would otherwise
share the original's dim overlays and stats timer: each buffer would
take the dimming away from the other, and the clone's counts could
stop updating.  Runs in the clone, from `clone-indirect-buffer-hook'
or `clone-buffer-hook'.  Before Emacs 29, `make-indirect-buffer' (used
by `org-tree-to-indirect-buffer') runs neither hook, so
`antares--check-owner' also calls this on the clone's first command."
  (when antares--active
    (save-restriction
      (widen)
      (remove-overlays (point-min) (point-max) 'antares t))
    ;; The clone may share its face remappings with the original (only
    ;; indirect clones get a copy from Emacs), and removing ours edits
    ;; them in place.
    (setq-local face-remapping-alist
                (mapcar #'copy-tree face-remapping-alist))
    (setq antares--active nil
          antares--top nil
          antares--dim-before nil
          antares--dim-after nil
          antares--note-body nil
          antares--note-lines nil
          antares--note-signature nil
          antares--note-areas nil
          antares--note-folds nil
          antares--top-note nil
          antares--stats-timer nil
          antares--stats-state nil
          antares--typewriter-state nil)
    (antares--enable)))

(defun antares--check-owner ()
  "Set up this buffer's own state if it was copied from another buffer."
  (unless (eq antares--owner (current-buffer))
    (antares--setup-clone)))

;;; Minor mode

;;;###autoload
(define-minor-mode antares-mode
  "Toggle distraction-free writing mode (Antares mode).

Centers the buffer at `antares-body-width' columns, hides fringes,
turns on `visual-line-mode', and optionally:
- keeps the current line vertically centered (typewriter scrolling)
- fades every paragraph except the one point is in
- shows inline notes, [fn:: text] and [fm:: text], in the right margin"
  :lighter " Ant"
  :keymap antares-mode-map
  :group 'antares
  ;; The body runs on every call, including (antares-mode 1) while the
  ;; mode is already on, so only act on actual state changes.
  (cond
   ((and antares-mode (not antares--active)) (antares--enable))
   ((and (not antares-mode) antares--active) (antares--disable))))

(defun antares--should-globally-enable-p ()
  "Return non-nil when `global-antares-mode' should activate in this buffer.
Skips the minibuffer and buffers whose name starts with a space (which
Emacs uses for internal/hidden buffers).  When `antares-global-modes' is
non-nil the major mode must derive from one of its entries."
  (and (not (minibufferp))
       (not (string-prefix-p " " (buffer-name)))
       (or (null antares-global-modes)
           ;; Emacs 30 takes the list as one argument and deprecates
           ;; passing the modes separately.
           (if (>= emacs-major-version 30)
               (derived-mode-p antares-global-modes)
             (apply #'derived-mode-p antares-global-modes)))))

;;;###autoload
(define-globalized-minor-mode global-antares-mode
  antares-mode
  (lambda ()
    (when (antares--should-globally-enable-p)
      (antares-mode 1)))
  :group 'antares)

;;; Mode-line registration

;; Register the stats entry once at load time.  The (antares-mode ...) form
;; means the entry is only displayed in buffers where antares-mode is active.
(add-to-list 'mode-line-misc-info
             '(antares-mode (" " antares--stats))
             t)  ; append so it lands after the major-mode info

;;; Unloading

(defun antares-unload-function ()
  "Undo the global changes made by antares, for `unload-feature'."
  (global-antares-mode -1)
  (dolist (buf (buffer-list))
    (with-current-buffer buf
      (when antares-mode
        (antares-mode -1))))
  (setq-default mode-line-misc-info
                (delete '(antares-mode (" " antares--stats))
                        (default-value 'mode-line-misc-info)))
  (remove-hook 'window-buffer-change-functions #'antares--forget-windows)
  (remove-hook 'after-change-major-mode-hook #'antares--hide-line-numbers)
  (advice-remove 'window-splittable-p #'antares--window-splittable-p)
  ;; Continue with the standard unloading.
  nil)

(provide 'antares)
;;; antares.el ends here
