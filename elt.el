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
(require 'popup)

;;; Customization

(defgroup elt nil
  "Emacs LLM Tools."
  :group 'tools
  :prefix "elt-")

(defcustom elt-provider 'ollama
  "LLM provider to use."
  :type '(choice (const :tag "Ollama" ollama)
                 (const :tag "OpenAI" openai)
                 (const :tag "OpenRouter" openrouter))
  :group 'elt)

(defcustom elt-ollama-url "http://localhost:11434/api/chat"
  "Ollama API endpoint URL."
  :type 'string
  :group 'elt)

(defcustom elt-ollama-model "llama2"
  "Default Ollama model to use."
  :type 'string
  :group 'elt)

(defcustom elt-openai-api-key ""
  "OpenAI API key. Can also be set via environment variable OPENAI_API_KEY."
  :type 'string
  :group 'elt)

(defcustom elt-openai-model "gpt-4"
  "OpenAI model to use."
  :type 'string
  :group 'elt)

(defcustom elt-openai-url "https://api.openai.com/v1/chat/completions"
  "OpenAI API endpoint URL."
  :type 'string
  :group 'elt)

(defcustom elt-openrouter-api-key ""
  "OpenRouter API key. Can also be set via environment variable OPENROUTER_API_KEY."
  :type 'string
  :group 'elt)

(defcustom elt-openrouter-model "anthropic/claude-3.5-sonnet"
  "OpenRouter model to use."
  :type 'string
  :group 'elt)

(defcustom elt-openrouter-url "https://openrouter.ai/api/v1/chat/completions"
  "OpenRouter API endpoint URL."
  :type 'string
  :group 'elt)

(defcustom elt-openrouter-site-url ""
  "Optional site URL for OpenRouter API (for statistics)."
  :type 'string
  :group 'elt)

(defcustom elt-openrouter-app-name "emacs-elt"
  "App name for OpenRouter API (for statistics)."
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

(defcustom elt-stream-response t
  "If non-nil, stream responses from the LLM."
  :type 'boolean
  :group 'elt)

(defcustom elt-translate-use-popup t
  "If non-nil, display translations in a popup window."
  :type 'boolean
  :group 'elt)

(defcustom elt-socks-proxy ""
  "SOCKS5 proxy to use for requests (e.g., \"localhost:9050\")."
  :type 'string
  :group 'elt)

;;; Internal Variables

(defvar elt--request-buffer nil
  "Buffer for current request.")

;;; API Configuration

(defun elt--get-api-key (provider)
  "Get API key for PROVIDER, checking custom variable and environment."
  (cond
   ((eq provider 'openai)
    (or (and (not (string-empty-p elt-openai-api-key)) elt-openai-api-key)
        (getenv "OPENAI_API_KEY")))
   ((eq provider 'openrouter)
    (or (and (not (string-empty-p elt-openrouter-api-key)) elt-openrouter-api-key)
        (getenv "OPENROUTER_API_KEY")))
   (t nil)))

(defun elt--get-headers (provider)
  "Get HTTP headers for PROVIDER."
  (let ((base-headers '(("Content-Type" . "application/json"))))
    (cond
     ((eq provider 'openai)
      (let ((api-key (elt--get-api-key 'openai)))
        (if api-key
            (append base-headers `(("Authorization" . ,(format "Bearer %s" api-key))))
          base-headers)))
     ((eq provider 'openrouter)
      (let ((api-key (elt--get-api-key 'openrouter)))
        (if api-key
            (append base-headers 
                    `(("Authorization" . ,(format "Bearer %s" api-key))
                      ("HTTP-Referer" . ,(or elt-openrouter-site-url ""))
                      ("X-Title" . ,elt-openrouter-app-name)))
          base-headers)))
     (t base-headers))))

(defun elt--get-url (provider)
  "Get API URL for PROVIDER."
  (cond
   ((eq provider 'openai) elt-openai-url)
   ((eq provider 'openrouter) elt-openrouter-url)
   ((eq provider 'ollama) elt-ollama-url)
   (t (error "Unknown provider: %s" provider))))

(defun elt--get-model (provider)
  "Get model name for PROVIDER."
  (cond
   ((eq provider 'openai) elt-openai-model)
   ((eq provider 'openrouter) elt-openrouter-model)
   ((eq provider 'ollama) elt-ollama-model)
   (t (error "Unknown provider: %s" provider))))

(defun elt--build-request-data (provider prompt)
  "Build request data for PROVIDER with PROMPT."
  (let ((model (elt--get-model provider))
        (messages `[((role . "user") (content . ,prompt))]))
    (cond
     ((eq provider 'ollama)
      `((model . ,model)
        (messages . ,messages)
        (stream . ,(if elt-stream-response :json-true :json-false))))
     ((or (eq provider 'openai) (eq provider 'openrouter))
      `((model . ,model)
        (messages . ,messages)
        (stream . ,(if elt-stream-response :json-true :json-false))))
     (t (error "Unknown provider: %s" provider)))))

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

(defun elt--insert-response (response &optional target-buffer target-start target-end)
  "Insert RESPONSE into buffer or display it.
If TARGET-BUFFER, TARGET-START, and TARGET-END are provided, 
replace text in that specific location."
  (if response
      (if elt-insert-response-directly
          (if (and target-buffer target-start target-end)
              ;; Replace text in specific buffer/location
              (with-current-buffer target-buffer
                (save-excursion
                  (goto-char target-start)
                  (delete-region target-start target-end)
                  (insert response)))
            ;; Fallback to current selection (if any)
            (progn
              (when (use-region-p)
                (delete-region (region-beginning) (region-end)))
              (insert response)))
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

(defun elt--display-popup (text)
  "Display TEXT in a popup."
  (popup-tip text))

(defun elt--show-error (error-msg)
  "Display ERROR-MSG to user."
  (message "ELT Error: %s" error-msg))

;;; HTTP Client

(defun elt--parse-stream-chunk (line provider)
  "Parse a single line from a streaming response and return the content delta."
  (let ((json-str (cond
                   ((string-match "^data: \\(.*\\)$" line) (match-string 1 line))
                   ((string-match "^{.*}$" line) line)
                   (t nil))))
    (when (and json-str (not (string-equal json-str "[DONE]")))
      (condition-case nil
          (let ((parsed (json-read-from-string json-str)))
            (cond
             ((eq provider 'ollama)
              (cdr (assoc 'content (cdr (assoc 'message parsed)))))
             ((or (eq provider 'openai) (eq provider 'openrouter))
              (let* ((choices (cdr (assoc 'choices parsed)))
                     (delta (and choices (> (length choices) 0) (cdr (assoc 'delta (aref choices 0))))))
                (and delta (cdr (assoc 'content delta)))))
             (t "")))
        (error "")))))

(defun elt--parse-full-response (json-string provider)
  "Parse non-streaming JSON response from JSON-STRING for PROVIDER."
  (condition-case err
      (let ((parsed (json-read-from-string json-string)))
        (cond
         ((eq provider 'ollama)
          (cdr (assoc 'content (cdr (assoc 'message parsed)))))
         ((or (eq provider 'openai) (eq provider 'openrouter))
          (let* ((choices (cdr (assoc 'choices parsed)))
                 (message (and choices (> (length choices) 0) (cdr (assoc 'message (aref choices 0))))))
            (and message (cdr (assoc 'content message)))))))
    (error
     (elt--show-error (format "Failed to parse response: %s" err))
     nil)))

(defun elt--make-request (prompt callback-fn)
  "Make request to current provider with PROMPT and call CALLBACK-FN with response."
  (let* ((provider elt-provider)
         (url (elt--get-url provider))
         (headers (elt--get-headers provider))
         (request-data (elt--build-request-data provider prompt))
         (json-request-data (json-encode request-data))
         (response-buffer (get-buffer-create elt-response-buffer-name))
         (proc-buffer (generate-new-buffer "*ELT Stream*"))
         (full-response-str (make-string 0 0)))

    (when elt-stream-response
      (with-current-buffer response-buffer (erase-buffer))
      (display-buffer response-buffer))

    (let* ((curl-command `("curl" "-s" "-N" "-X" "POST" ,url
                                  ,@(mapcan (lambda (h) (list "-H" (format "%s: %s" (car h) (cdr h)))) headers)
                                  "-d" ,json-request-data)))
      (when (and (not (string-empty-p elt-socks-proxy)))
        (setq curl-command (append curl-command (list "--socks5" elt-socks-proxy))))

      (make-process
       :name "elt-request"
       :buffer proc-buffer
       :command curl-command
       :sentinel (lambda (proc msg)
                   (when (memq (process-status proc) '(exit signal))
                     (kill-buffer (process-buffer proc))
                     (if elt-stream-response
                         (funcall callback-fn full-response-str)
                       (funcall callback-fn (elt--parse-full-response full-response-str provider)))))
       :filter (lambda (proc string)
                 (setq full-response-str (concat full-response-str string))
                 (when elt-stream-response
                   (with-current-buffer proc-buffer
                     (goto-char (point-max))
                     (insert string)
                     (goto-char (point-min))
                     (while (re-search-forward "\n" nil t)
                       (let* ((line (buffer-substring-no-properties (line-beginning-position) (match-beginning 0)))
                              (chunk (elt--parse-stream-chunk line provider)))
                         (when chunk
                           (with-current-buffer response-buffer
                             (goto-char (point-max))
                             (insert chunk))))
                       (delete-region (point-min) (point))))))))))

;;; Main Functions

(defun elt-ask (prompt)
  "Ask a question with PROMPT."
  (interactive "sAsk: ")
  (when (string-empty-p prompt)
    (error "Prompt cannot be empty"))
  (message "Asking...")
  (elt--make-request prompt
                     (lambda (response)
                       (message "")
                       (when (not elt-stream-response)
                         (elt--display-response response)))))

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
                               (when (not elt-stream-response)
                                 (elt--display-response response)))))
      (message "No text selected"))))

(defun elt-rewrite (&optional style)
  "Rewrite the currently selected text.
Optional STYLE can specify the rewriting style (e.g., 'formal', 'casual')."
  (interactive)
  (let ((selected-text (elt--get-selected-text)))
    (if selected-text
        (let ((style-prompt (if style
                               (format "Please rewrite this text in a %s style:\n\n%s" style selected-text)
                             (format "Please rewrite and improve this text:\n\n%s" selected-text)))
              ;; Capture the current buffer and region info
              (target-buffer (current-buffer))
              (target-start (region-beginning))
              (target-end (region-end)))
          (message "Rewriting selected text...")
          (when elt-stream-response
            (delete-region (region-beginning) (region-end)))
          (elt--make-request style-prompt
                             (lambda (response)
                               (message "")
                               (if response
                                   (unless elt-stream-response
                                     (elt--insert-response response target-buffer target-start target-end))
                                 (elt--show-error "No response received for rewrite"))))))))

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
        (let ((prompt (format "Please translate this text to %s:\n\n%s" target-lang selected-text))
              ;; Capture the current buffer and region info
              (target-buffer (current-buffer))
              (target-start (region-beginning))
              (target-end (region-end)))
          (message "Translating selected text...")
          (when (and elt-stream-response (not elt-translate-use-popup))
            (delete-region (region-beginning) (region-end)))
          (elt--make-request prompt
                             (lambda (response)
                               (message "")
                               (if response
                                   (if elt-translate-use-popup
                                       (elt--display-popup response)
                                     (unless elt-stream-response
                                       (elt--insert-response response target-buffer target-start target-end)))
                                 (elt--show-error "No response received for translation"))))))))

;;; Health Check

(defun elt-check-connection ()
  "Check if the current provider is accessible."
  (interactive)
  (let ((provider-name (symbol-name elt-provider))
        (original-stream-setting elt-stream-response))
    (message "Checking %s connection..." provider-name)
    (setq elt-stream-response nil) ; Force non-streaming for simple check
    (elt--make-request "Hello"
                       (lambda (response)
                         (setq elt-stream-response original-stream-setting) ; Restore setting
                         (if (and response (stringp response) (> (length response) 0))
                             (message "%s is working! Response: %s"
                                      (capitalize provider-name)
                                      (substring response 0 (min 50 (length response))))
                           (elt--show-error "Connection check failed: No response"))))))

;;; Provider Management

(defun elt-set-provider (provider)
  "Set the current LLM provider."
  (interactive (list (intern (completing-read "Provider: " 
                                              '("ollama" "openai" "openrouter")
                                              nil t))))
  (setq elt-provider provider)
  (message "ELT provider set to: %s" provider))

(defun elt-show-current-config ()
  "Show current ELT configuration."
  (interactive)
  (let ((provider-name (symbol-name elt-provider))
        (model (elt--get-model elt-provider))
        (has-key (if (elt--get-api-key elt-provider) "✓" "✗")))
    (message "ELT Config: Provider=%s, Model=%s, API Key=%s" 
             provider-name model has-key)))

;;; Keymap

(defvar elt-mode-map
  (let ((map (make-sparse-keymap)))
    (define-key map (kbd "C-c l a") 'elt-ask)
    (define-key map (kbd "C-c l e") 'elt-explain)
    (define-key map (kbd "C-c l r") 'elt-rewrite)
    (define-key map (kbd "C-c l t") 'elt-translate)
    (define-key map (kbd "C-c l c") 'elt-check-connection)
    (define-key map (kbd "C-c l p") 'elt-set-provider)
    (define-key map (kbd "C-c l s") 'elt-show-current-config)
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
