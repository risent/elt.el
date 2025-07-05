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
        (stream . :json-false)))
     ((or (eq provider 'openai) (eq provider 'openrouter))
      `((model . ,model)
        (messages . ,messages)
        (stream . :json-false)))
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

(defun elt--parse-response (buffer provider)
  "Parse JSON response from BUFFER for PROVIDER."
  (with-current-buffer buffer
    (goto-char (point-min))
    (when (re-search-forward "^$" nil t)
      (forward-char 1)
      (let ((json-data (buffer-substring-no-properties (point) (point-max))))
        (condition-case err
            (let ((parsed (json-read-from-string json-data)))
              (cond
               ((eq provider 'ollama)
                (cdr (assoc 'content (cdr (assoc 'message parsed)))))
               ((or (eq provider 'openai) (eq provider 'openrouter))
                (let ((choices (cdr (assoc 'choices parsed))))
                  (when (and choices (> (length choices) 0))
                    (cdr (assoc 'content (cdr (assoc 'message (aref choices 0))))))))
               (t (error "Unknown provider: %s" provider))))
          (error
           (elt--show-error (format "Failed to parse response: %s" err))
           nil))))))

(defun elt--request-callback (callback-fn provider)
  "Return a callback function for url-retrieve that calls CALLBACK-FN."
  (lambda (status)
    (unwind-protect
        (cond
         ((plist-get status :error)
          (elt--show-error (format "Request failed: %s" (plist-get status :error))))
         ((plist-get status :redirect)
          (elt--show-error "Unexpected redirect"))
         (t
          (let ((response (elt--parse-response (current-buffer) provider)))
            (if response
                (funcall callback-fn response)
              (elt--show-error "No response content received")))))
      (kill-buffer (current-buffer)))))

(defun elt--make-request (prompt callback-fn)
  "Make request to current provider with PROMPT and call CALLBACK-FN with response."
  (let* ((provider elt-provider)
         (url (elt--get-url provider))
         (headers (elt--get-headers provider))
         (request-data (elt--build-request-data provider prompt))
         (url-request-method "POST")
         (url-request-extra-headers headers)
         (url-request-data (json-encode request-data))
         (url-gateway-method (when (and (not (string-empty-p elt-socks-proxy))
                                        (string-match "\\(.+\\):\\([0-9]+\\)" elt-socks-proxy))
                               'socks))
         (url-gateway-host (when url-gateway-method
                             (match-string 1 elt-socks-proxy)))
         (url-gateway-service (when url-gateway-method
                                (string-to-number (match-string 2 elt-socks-proxy)))))
    
    ;; Validate API key for external providers
    (when (and (or (eq provider 'openai) (eq provider 'openrouter))
               (not (elt--get-api-key provider)))
      (error "API key required for %s. Set it via customize or environment variable" provider))
    
    (condition-case err
        (url-retrieve url (elt--request-callback callback-fn provider))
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
                             (format "Please rewrite and improve this text:\n\n%s" selected-text)))
              ;; Capture the current buffer and region info
              (target-buffer (current-buffer))
              (target-start (region-beginning))
              (target-end (region-end)))
          (message "Rewriting selected text...")
          (elt--make-request style-prompt
                             (lambda (response)
                               (message "")
                               (if response
                                   (elt--insert-response response target-buffer target-start target-end)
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
        (let ((prompt (format "Please translate this text to %s:\n\n%s" target-lang selected-text))
              ;; Capture the current buffer and region info
              (target-buffer (current-buffer))
              (target-start (region-beginning))
              (target-end (region-end)))
          (message "Translating selected text...")
          (elt--make-request prompt
                             (lambda (response)
                               (message "")
                               (if response
                                   (if elt-translate-use-popup
                                       (elt--display-popup response)
                                     (elt--insert-response response target-buffer target-start target-end))
                                 (elt--show-error "No response received for translation")))))
      (message "No text selected"))))

;;; Health Check

(defun elt-check-connection ()
  "Check if the current provider is accessible."
  (interactive)
  (let ((provider-name (symbol-name elt-provider)))
    (message "Checking %s connection..." provider-name)
    (elt--make-request "Hello"
                       (lambda (response)
                         (message "%s is working! Response: %s" 
                                 (capitalize provider-name)
                                 (substring response 0 (min 50 (length response))))))))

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
