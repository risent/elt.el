;;; elt.el --- Emacs LLM Tools using Ollama API -*- lexical-binding: t; -*-

;; Copyright (C) 2025

;; Author: Your Name <your.email@example.com>
;; Version: 0.1.0
;; Package-Requires: ((emacs "26.1") (json "1.4"))
;; Keywords: ai, llm, ollama
;; URL: https://github.com/yourusername/elt

;;; Commentary:
;; Emacs LLM Tools provides integration with Ollama API for:
;; - Asking questions
;; - Explaining selected text
;; - Rewriting selected text
;; - Translating text

;;; Code:

(require 'json)
(require 'url)

;;; Customization

(defgroup elt nil
  "Emacs LLM Tools."
  :group 'tools
  :prefix "elt-")

(defcustom elt-ollama-url "http://localhost:11434/api/chat"
  "Ollama API endpoint URL."
  :type 'string
  :group 'elt)

(defcustom elt-ollama-model "qwen3:30b-a3b"
  "Default Ollama model to use."
  :type 'string
  :group 'elt)

(defcustom elt-response-buffer-name "*ELT Response*"
  "Name of buffer to display responses."
  :type 'string
  :group 'elt)

(defcustom elt-insert-response-directly t
  "If non-nil, insert responses directly into buffer.
Otherwise, display in separate buffer."
  :type 'boolean
  :group 'elt)

;;; Internal Variables

(defvar elt--request-buffer nil
  "Buffer for current request.")

;;; Utility Functions

(defun elt--get-selected-text ()
  "Get the currently selected text or nil if no selection."
  (when (use-region-p)
    (buffer-substring-no-properties (region-beginning) (region-end))))

(defun elt--get-context-around-selection ()
  "Get some context around the selected text."
  (when (use-region-p)
    (let ((start (max (point-min) (- (region-beginning) 200)))
          (end (min (point-max) (+ (region-end) 200))))
      (buffer-substring-no-properties start end))))

(defun elt--insert-response (response)
  "Insert RESPONSE into buffer or display it."
  (if response
      (if elt-insert-response-directly
          (progn
            (when (use-region-p)
              (delete-region (region-beginning) (region-end)))
            (insert response))
        (elt--display-response response))
    (elt--show-error "No response to insert")))

(defun elt--display-response (response)
  "Display RESPONSE in a separate buffer."
  (let ((buffer (get-buffer-create elt-response-buffer-name)))
    (with-current-buffer buffer
      (erase-buffer)
      (insert response)
      (goto-char (point-min)))
    (display-buffer buffer)))

(defun elt--show-error (error-msg)
  "Display ERROR-MSG to user."
  (message "ELT Error: %s" error-msg))

;;; HTTP Client

(defun elt--parse-response (buffer)
  "Parse JSON response from BUFFER."
  (with-current-buffer buffer
    (goto-char (point-min))
    (when (re-search-forward "^$" nil t)
      (forward-char 1)
      (let ((json-data (buffer-substring-no-properties (point) (point-max))))
        (condition-case err
            (progn
              ;; Debug: show raw response
              (when (> (length json-data) 0)
                (message "Raw response: %s" (substring json-data 0 (min 200 (length json-data)))))
              (let ((parsed (json-read-from-string json-data)))
                ;; Debug: show parsed structure
                (message "Parsed keys: %s" (mapcar 'car parsed))
                (cdr (assoc 'content (cdr (assoc 'message parsed))))))
          (error
           (elt--show-error (format "Failed to parse response: %s\nRaw data: %s" 
                                   err (substring json-data 0 (min 100 (length json-data)))))
           nil))))))

(defun elt--request-callback (callback-fn)
  "Return a callback function for url-retrieve that calls CALLBACK-FN."
  (lambda (status)
    (unwind-protect
        (cond
         ((plist-get status :error)
          (elt--show-error (format "Request failed: %s" (plist-get status :error))))
         ((plist-get status :redirect)
          (elt--show-error "Unexpected redirect"))
         (t
          (let ((response (elt--parse-response (current-buffer))))
            (if response
                (funcall callback-fn response)
              (elt--show-error "No response content received")))))
      (kill-buffer (current-buffer)))))

(defun elt--make-request (prompt callback-fn)
  "Make request to Ollama API with PROMPT and call CALLBACK-FN with response."
  (let ((url-request-method "POST")
        (url-request-extra-headers '(("Content-Type" . "application/json")))
        (url-request-data 
         (json-encode `((model . ,elt-ollama-model)
                       (messages . [((role . "user") (content . ,prompt))])
                       (stream . :json-false)))))
    (condition-case err
        (url-retrieve elt-ollama-url (elt--request-callback callback-fn))
      (error
       (elt--show-error (format "Failed to make request: %s" err))))))

;;; Main Functions

(defun elt-ask (prompt)
  "Ask Ollama a question with PROMPT."
  (interactive "sAsk: ")
  (when (string-empty-p prompt)
    (error "Prompt cannot be empty"))
  (message "Asking Ollama...")
  (elt--make-request prompt
                     (lambda (response)
                       (message "")
                       (elt--display-response response))))

(defun elt-explain ()
  "Explain the currently selected text."
  (interactive)
  (let ((selected-text (elt--get-selected-text)))
    (if selected-text
        (let ((context (elt--get-context-around-selection))
              (prompt (format "Please explain this code/text:\n\n%s" selected-text)))
          (when context
            (setq prompt (format "Please explain this code/text (with context):\n\nContext:\n%s\n\nText to explain:\n%s" 
                                context selected-text)))
          (message "Explaining selected text...")
          (elt--make-request prompt
                             (lambda (response)
                               (message "")
                               (elt--display-response response))))
      (message "No text selected"))))

(defun elt-rewrite (&optional style)
  "Rewrite the currently selected text.
Optional STYLE can specify the rewriting style (e.g., 'formal', 'casual')."
  (interactive)
  (let ((selected-text (elt--get-selected-text)))
    (if selected-text
        (let ((style-prompt (if style
                               (format "Please rewrite this text in a %s style:\n\n%s" style selected-text)
                             (format "Please rewrite and improve this text:\n\n%s" selected-text))))
          (message "Rewriting selected text...")
          (elt--make-request style-prompt
                             (lambda (response)
                               (message "Response received: %s" (if response "YES" "NO"))
                               (message "")
                               (if response
                                   (elt--insert-response response)
                                 (elt--show-error "No response received for rewrite")))))
      (message "No text selected"))))

(defun elt-rewrite-formal ()
  "Rewrite selected text in formal style."
  (interactive)
  (elt-rewrite "formal"))

(defun elt-rewrite-casual ()
  "Rewrite selected text in casual style."
  (interactive)
  (elt-rewrite "casual"))

(defun elt-translate (&optional target-language)
  "Translate the currently selected text.
Optional TARGET-LANGUAGE specifies the target language (defaults to English)."
  (interactive)
  (let ((selected-text (elt--get-selected-text))
        (target-lang (or target-language "English")))
    (if selected-text
        (let ((prompt (format "Please translate this text to %s:\n\n%s" target-lang selected-text)))
          (message "Translating selected text...")
          (elt--make-request prompt
                             (lambda (response)
                               (message "")
                               (elt--insert-response response))))
      (message "No text selected"))))

;;; Health Check

(defun elt-check-ollama ()
  "Check if Ollama is running and accessible."
  (interactive)
  (message "Checking Ollama connection...")
  (elt--make-request "Hello"
                     (lambda (response)
                       (message "Ollama is running! Response: %s" 
                               (substring response 0 (min 50 (length response)))))))

;;; Keymap

(defvar elt-mode-map
  (let ((map (make-sparse-keymap)))
    (define-key map (kbd "C-c l a") 'elt-ask)
    (define-key map (kbd "C-c l e") 'elt-explain)
    (define-key map (kbd "C-c l r") 'elt-rewrite)
    (define-key map (kbd "C-c l t") 'elt-translate)
    (define-key map (kbd "C-c l c") 'elt-check-ollama)
    map)
  "Keymap for ELT commands.")

;;; Minor Mode

(define-minor-mode elt-mode
  "Minor mode for Emacs LLM Tools."
  :lighter " ELT"
  :keymap elt-mode-map
  :group 'elt)

(defun elt-enable ()
  "Enable ELT mode globally."
  (interactive)
  (elt-mode 1))

(provide 'elt)
;;; elt.el ends here
