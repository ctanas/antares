;;; antares-tests.el --- Regression tests for Antares -*- lexical-binding: t; -*-

;; Run with emacs -Q --batch -l ./antares.el -l test/antares-tests.el -f ert-run-tests-batch-and-exit

(require 'ert)
(require 'cl-lib)
(require 'org)
(require 'antares)

(defmacro antares-test-with-text (text &rest body)
  "Run BODY in a disposable text buffer containing TEXT."
  (declare (indent 1))
  `(save-window-excursion
     (let ((buf (generate-new-buffer "Antares test"))
           (antares-typewriter nil)
           (antares-body-width 26)
           (antares-top-lines 2)
           (antares-note-style 'text)
           (kill-ring nil)
           (kill-ring-yank-pointer nil)
           (interprogram-cut-function nil))
       (unwind-protect
           (progn
             (switch-to-buffer buf)
             (text-mode)
             (insert ,text)
             (goto-char (point-min))
             (antares-mode 1)
             ,@body)
         (when (buffer-live-p buf)
           (with-current-buffer buf
             (antares-mode -1)
             (kill-buffer)))))))

(ert-deftest antares-test-mixed-numbering ()
  (antares-test-with-text "a[fn:: A][fm:: B]c[fn:: C]"
    (should (equal (mapcar (lambda (o) (overlay-get o 'display)) antares--note-body)
                   '("¹" "" "²")))))

(ert-deftest antares-test-skip-adjacent-unnumbered ()
  (antares-test-with-text "a[fm:: A][fm:: B]c"
    (goto-char 2)
    (execute-kbd-macro (kbd "C-d"))
    (should (equal (buffer-string) "a[fm:: A][fm:: B]"))))

(ert-deftest antares-test-click-second-note ()
  (antares-test-with-text "A[fn:: one][fm:: two]B\nMore\n"
    (let* ((row (overlay-get (car antares--note-lines) 'line-prefix))
           (text (cadr (get-text-property 0 'display row)))
           (event (list 'mouse-1 (list (selected-window) 'right-margin '(2 . 3)
                                       0 (cons text 2) 12 '(2 . 3) nil '(0 . 0) '(1 . 1)))))
      (should (equal text "  two"))
      (cl-letf (((symbol-function 'read-string) (lambda (&rest _) "")))
        (antares-margin-click event))
      (should (equal (buffer-string) "A[fn:: one]B\nMore\n")))))

(ert-deftest antares-test-prefixed-delete ()
  (antares-test-with-text "a[fm:: alpha]b"
    (goto-char 2)
    (execute-kbd-macro (kbd "C-u 1 C-d"))
    (should (equal (buffer-string) "a[fm:: alpha]"))))

(ert-deftest antares-test-zero-width-fallback ()
  (let ((antares-note-min-width 0))
    (cl-letf (((symbol-function 'window-margins) (lambda (&rest _) '(3 . 3))))
      (should-not (antares--note-width (selected-window))))))

(ert-deftest antares-test-wide-characters ()
  (let* ((text "一二三四五六七八九十一二三四五六七八九十")
         (rows (antares--wrap text 24)))
    (should (equal (apply #'concat rows) text))
    (should (seq-every-p (lambda (row) (<= (string-width row) 24)) rows))))

(ert-deftest antares-test-unfold-restores-note ()
  (antares-test-with-text "* Heading\nBody[fm:: secret]\nNext\n* Next Heading\nBody[fn:: body]\n"
    (skip-unless (fboundp 'org-fold-hide-subtree))
    (org-mode)
    (org-fold-hide-subtree)
    (antares-mode 1)
    (should (invisible-p 15))
    (org-fold-show-subtree)
    (antares--post-command)
    (should-not (invisible-p 15))
    (should (memq 11 (mapcar #'overlay-start antares--note-lines)))))

(ert-deftest antares-test-remove-padding-keeps-first-note ()
  (antares-test-with-text "Hi[fm:: first]\nmore\n"
    (should antares--top-note)
    (antares--set-and-refresh 'antares-top-lines 0)
    (antares--post-command)
    (should (memq 1 (mapcar #'overlay-start antares--note-lines)))))

(ert-deftest antares-test-page-focus ()
  (antares-test-with-text (apply #'concat (make-list 80 "Paragraph text.\n\n"))
    (let ((this-command 'scroll-up-command) (antares-typewriter t))
      (antares--pre-command)
      (scroll-up-command)
      (antares--post-command)
      ;; The middle row can also be the blank line between paragraphs.
      (let ((bounds (antares--paragraph-bounds)))
        (should (> (point) (point-min)))
        (should (= (overlay-end antares--dim-before) (car bounds)))
        (should (= (overlay-start antares--dim-after) (cdr bounds)))))))

(ert-deftest antares-test-restore-window ()
  (antares-test-with-text "Text"
    (antares-mode -1)
    (set-window-margins nil 4 5)
    (set-window-parameter nil 'min-margins '(1 . 2))
    (antares-mode 1)
    (antares-mode -1)
    (should (equal (window-margins) '(4 . 5)))
    (should (equal (window-parameter nil 'min-margins) '(1 . 2)))))

(ert-deftest antares-test-page-lands-in-paragraph ()
  (antares-test-with-text "First\n\nSecond\n\nThird"
    (let ((this-command 'scroll-up-command) (antares-typewriter t))
      (antares--pre-command)
      (set-window-start nil 8)
      (cl-letf (((symbol-function 'move-to-window-line)
                 (lambda (_) (goto-char (point-max)) (beginning-of-line))))
        (antares--post-command))
      (should (looking-at "Third"))
      (should-not (get-char-property (point) 'face (selected-window))))))

(ert-deftest antares-test-nearest-note ()
  (antares-test-with-text "A[fm:: first] some intervening text [fn:: second]"
    (search-forward "first")
    (should (equal "first" (antares--note-text (antares--note-near (point)))))
    (search-forward "] s")
    (should (equal "first" (antares--note-text (antares--note-near (point)))))
    (search-forward "text")
    (should (equal "second" (antares--note-text (antares--note-near (point)))))))

(ert-deftest antares-test-validate-before-edit ()
  (antares-test-with-text "[fm:: original]"
    (dolist (invalid '("first\n\nsecond" "a\n \t\nb" "unbalanced[" "]["))
      (should-error (antares-insert-note invalid) :type 'user-error)
      (cl-letf (((symbol-function 'read-string) (lambda (&rest _) invalid)))
        (should-error (antares-edit-note) :type 'user-error))
      (should (equal (buffer-string) "[fm:: original]")))))

(ert-deftest antares-test-paragraph-boundary-and-brackets ()
  (antares-test-with-text "[fn:: no\n \t\nend] [fn:a: [inner]\nline][fm:: two] [fn:: incomplete"
    (should (equal (mapcar #'antares--note-text
                           (antares--notes-in (point-min) (point-max)))
                   '("[inner] line" "two")))))

(ert-deftest antares-test-word-kills ()
  (dolist (keys '("M-d" "M-DEL"))
    (antares-test-with-text "left[fm:: keep me]right"
      (search-forward (if (equal keys "M-d") "left" "]"))
      (execute-kbd-macro (kbd keys))
      (if (equal keys "M-d")
          (progn (should (equal (buffer-string) "left[fm:: keep me]"))
                 (should (equal (car kill-ring) "right")))
        (should (equal (buffer-string) "[fm:: keep me]right"))
        (should (equal (car kill-ring) "left"))))))

(ert-deftest antares-test-counted-delete-and-undo ()
  (dolist (keys '("C-u 3 C-d" "C-u 3 DEL" "M-- 3 C-d"))
    (antares-test-with-text "a[fm:: keep][fn:: remove]b"
      (unless (equal keys "C-u 3 C-d") (goto-char (point-max)))
      (buffer-enable-undo)
      (setq buffer-undo-list nil)
      (execute-kbd-macro (kbd keys))
      (should (equal (buffer-string) "[fm:: keep]"))
      (should (equal (car kill-ring) "a[fn:: remove]b"))
      (undo-boundary)
      (undo 1)
      (should (equal (buffer-string) "a[fm:: keep][fn:: remove]b")))))

(ert-deftest antares-test-hidden-numbered-note ()
  (antares-test-with-text "[fn:: hidden]word"
    (antares-toggle-notes)
    (execute-kbd-macro (kbd "M-d"))
    (should (equal (buffer-string) "[fn:: hidden]"))
    (should (equal (car kill-ring) "word"))))

(ert-deftest antares-test-inline-editing ()
  (antares-test-with-text "[fm:: inline]"
    (setq-local antares-notes nil)
    (antares--render-notes)
    (execute-kbd-macro (kbd "C-d"))
    (should (equal (buffer-string) "fm:: inline]"))))

(ert-deftest antares-test-active-mark ()
  (dolist (keys '("C-d" "C-u 2 DEL" "DEL"))
    (antares-test-with-text "left[fm:: keep]right"
      (let ((transient-mark-mode t) (delete-active-region t))
        (search-forward (if (equal keys "C-d") "left" "]"))
        (set-mark (point-min))
        (activate-mark)
        (execute-kbd-macro (kbd keys))
        (should (equal (buffer-string)
                       (cond ((equal keys "C-d") "left[fm:: keep]ight")
                             ((equal keys "DEL") "right")
                             (t "le[fm:: keep]right"))))))))

(ert-deftest antares-test-org-delete ()
  (antares-test-with-text "left[fm:: keep]right"
    (org-mode)
    (antares-mode 1)
    (search-forward "left")
    (execute-kbd-macro (kbd "C-d"))
    (should (equal (buffer-string) "left[fm:: keep]ight"))
    (goto-char (point-min))
    (search-forward "]")
    (execute-kbd-macro (kbd "M-DEL"))
    (should (equal (buffer-string) "[fm:: keep]ight"))))

(ert-deftest antares-test-restore-split ()
  (antares-test-with-text "Text"
    (let ((other (split-window-below)))
      (antares--reapply)
      (antares-mode -1)
      (should (equal (window-margins other) (window-margins)))
      (should-not (window-parameter other 'min-margins)))))

(ert-deftest antares-test-svg-first-line-indent ()
  (cl-letf (((symbol-function 'antares--svg-text-width)
             (lambda (text _) (* 10 (length text)))))
    (should (equal (antares--svg-lines "abcdefghij more" 16.5 100 nil)
                   '("abcdefgh" "ij more")))
    (should (equal (antares--svg-lines "abc" 95 100 nil) '("" "abc")))
    (should (equal (antares--svg-lines "abc def" 0 70 nil) '("abc def")))))

(ert-deftest antares-test-overflow-cursor ()
  ;; Pass the cells in: batch Emacs wraps lines as if notes were not hidden.
  (antares-test-with-text "text[fm:: note] end"
    (let* ((layout (antares--note-line-specs
                    (antares--notes-in (point-min) (point-max))
                    (selected-window)
                    (lambda (&rest _) (make-list 5 "cell"))))
           (after (seq-some (lambda (spec) (plist-get (nth 2 spec) 'after-string))
                            (car layout))))
      (should after)
      (should (get-text-property 0 'cursor after)))))

(ert-deftest antares-test-layout-near-point-only ()
  (antares-test-with-text
      (apply #'concat (make-list 300 "Text[fn:: a note]\n\n"))
    (should (= (length antares--note-body) 300))
    (should (< (length antares--note-lines) 200))
    ;; Moving elsewhere lays out the notes there, with the right numbers.
    (goto-char (point-max))
    (forward-line -2)
    (antares--post-command)
    (let* ((ov (seq-find (lambda (o) (= (overlay-start o) (point)))
                         antares--note-lines))
           (row (cadr (get-text-property 0 'display (overlay-get ov 'line-prefix)))))
      (should (string-match-p "³⁰⁰ a note" row)))))

(ert-deftest antares-test-fold-beside-note ()
  (antares-test-with-text
      (concat "* A\nBody[fm:: " (apply #'concat (make-list 30 "word ")) "]\n* B\n"
              (apply #'concat (make-list 12 "line\n")) "* C\n"
              (apply #'concat (make-list 12 "more\n")))
    (outline-mode)
    (antares-mode 1)
    (let ((starts (mapcar #'overlay-start antares--note-lines)))
      (should (> (length starts) 3))
      (search-forward "* B")
      (outline-hide-subtree)
      (antares--post-command)
      (should (= (length antares--note-lines) (length starts)))
      (should-not (seq-some (lambda (o) (invisible-p (overlay-start o)))
                            antares--note-lines))
      (outline-show-subtree)
      (antares--post-command)
      (should (equal (mapcar #'overlay-start antares--note-lines) starts)))))

(ert-deftest antares-test-global-line-numbers ()
  (let ((text-mode-hook '(antares-mode)))
    (unwind-protect
        (with-temp-buffer
          (rename-buffer "Antares line numbers" t)
          (global-display-line-numbers-mode 1)
          (text-mode)
          (should antares-mode)
          (should-not display-line-numbers)
          (antares-mode -1)
          (should display-line-numbers))
      (global-display-line-numbers-mode -1))))

(ert-deftest antares-test-counts-skip-markup ()
  (antares-test-with-text "one two[fn:lab: three four] five\n[fm::six]"
    (antares--update-stats)
    (should (equal antares--stats
                   (format "C:%d W:6" (length "one twothree four fivesix"))))))

(ert-deftest antares-test-line-spacing ()
  (with-temp-buffer
    (setq-local line-spacing 6)
    (antares--set-line-spacing t)
    (should (eql line-spacing 0))
    (antares--set-line-spacing nil)
    (should (eql line-spacing 6))
    (kill-local-variable 'line-spacing)
    (antares--set-line-spacing t)
    (antares--set-line-spacing nil)
    (should-not (local-variable-p 'line-spacing))))

(ert-deftest antares-test-remapped-face ()
  (with-temp-buffer
    (should (equal (antares--remapped-face 'antares-note) '(antares-note default)))
    (setq-local face-remapping-alist '((default (:height 1.2) default)))
    (should (equal (antares--remapped-face 'antares-note)
                   '(antares-note (:height 1.2) default default)))))

(ert-deftest antares-test-kill-line ()
  (dolist (mode '(text-mode org-mode))
    (antares-test-with-text "abc[fm:: keep]def[fn:: go]\nnext\n"
      (funcall mode)
      (antares-mode 1)
      ;; Batch Emacs does not move by visual line as a display does.
      (visual-line-mode -1)
      (execute-kbd-macro (kbd "C-k"))
      (should (equal (buffer-string) "[fm:: keep]\nnext\n"))
      (should (equal (substring-no-properties (car kill-ring)) "abcdef[fn:: go]"))
      ;; The line now looks empty, so the next one kills its line break.
      (execute-kbd-macro (kbd "C-k"))
      (should (equal (buffer-string) "[fm:: keep]next\n")))))

(ert-deftest antares-test-kill-line-multiline-note ()
  (antares-test-with-text "abc[fn:: one\ntwo] def\nnext\n"
    (visual-line-mode -1)
    (execute-kbd-macro (kbd "C-k"))
    (should (equal (buffer-string) " def\nnext\n"))))

;;; antares-tests.el ends here
