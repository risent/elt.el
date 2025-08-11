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

(defcustom elt-max-history-size 50
  "Maximum number of responses to keep in history."
  :type 'integer
  :group 'elt)

(defcustom elt-save-history-to-file nil
  "If non-nil, save response history to file on exit."
  :type 'boolean
  :group 'elt)

(defcustom elt-history-file "~/.emacs.d/elt-history.el"
  "File to save response history to."
  :type 'string
  :group 'elt)

(defcustom elt-code-generation-languages
  '("elisp" "python" "javascript" "typescript" "java" "c" "cpp" "rust" "go" "bash" "sql" "html" "css")
  "List of supported programming languages for code generation."
  :type '(repeat string)
  :group 'elt)

(defcustom elt-code-generation-insert-directly t
  "If non-nil, insert generated code directly into buffer.
Otherwise, display in separate buffer."
  :type 'boolean
  :group 'elt)

(defcustom elt-code-generation-add-comments t
  "If non-nil, request comments in generated code."
  :type 'boolean
  :group 'elt)

(defcustom elt-chat-buffer-name "*ELT Chat*"
  "Name of the buffer for the interactive chat."
  :type 'string
  :group 'elt)

;;; Internal Variables

(defvar elt--request-buffer nil
  "Buffer for current request.")

(defvar elt--response-history nil
  "List of previous responses with metadata.")

(defvar elt--chat-history nil
  "List of messages in the current chat session.")

(defvar elt--history-buffer-name "*ELT History*"
  "Name of buffer to display response history.")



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

(defun elt--build-request-data (provider prompt &optional for-chat)
  "Build request data for PROVIDER with PROMPT.
If FOR-CHAT is non-nil, use the chat history."
  (let ((model (elt--get-model provider))
        (messages (if for-chat
                      elt--chat-history
                    `[((role . "user") (content . ,prompt))])))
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

;;; Response History Functions

(defun elt--add-to-history (prompt response command-type)
  "Add PROMPT and RESPONSE to history with COMMAND-TYPE metadata."
  (let ((entry `((timestamp . ,(current-time))
                 (prompt . ,prompt)
                 (response . ,response)
                 (command . ,command-type)
                 (provider . ,elt-provider)
                 (model . ,(elt--get-model elt-provider)))))
    (push entry elt--response-history)
    ;; Keep history size under limit
    (when (> (length elt--response-history) elt-max-history-size)
      (setq elt--response-history (butlast elt--response-history)))))

(defun elt--format-history-entry (entry)
  "Format a history ENTRY for display."
  (let* ((timestamp (cdr (assoc 'timestamp entry)))
         (prompt (cdr (assoc 'prompt entry)))
         (response (cdr (assoc 'response entry)))
         (command (cdr (assoc 'command entry)))
         (provider (cdr (assoc 'provider entry)))
         (model (cdr (assoc 'model entry)))
         (time-str (format-time-string "%Y-%m-%d %H:%M:%S" timestamp))
         (prompt-preview (if (> (length prompt) 80)
                            (concat (substring prompt 0 77) "...")
                          prompt)))
    (format "[%s] %s (%s/%s)\n  Prompt: %s\n  Response: %s\n%s"
            time-str
            (upcase (symbol-name command))
            (upcase (symbol-name provider))
            model
            prompt-preview
            (if (> (length response) 200)
                (concat (substring response 0 197) "...")
              response)
            (make-string 80 ?-))))

(defun elt--clear-history ()
  "Clear all response history."
  (setq elt--response-history nil)
  (message "ELT response history cleared"))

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

(defun elt--make-request (prompt callback-fn &optional for-chat)
  "Make request to current provider with PROMPT and call CALLBACK-FN with response."
  (let* ((provider elt-provider)
         (url (elt--get-url provider))
         (headers (elt--get-headers provider))
         (request-data (elt--build-request-data provider prompt for-chat))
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

;;; Code Generation Functions

(defun elt--detect-language-from-buffer ()
  "Detect programming language from current buffer's major mode."
  (let ((mode-name (symbol-name major-mode)))
    (cond
     ((string-match-p "emacs-lisp\\|lisp" mode-name) "elisp")
     ((string-match-p "python" mode-name) "python")
     ((string-match-p "javascript\\|js" mode-name) "javascript")
     ((string-match-p "typescript\\|ts" mode-name) "typescript")
     ((string-match-p "java" mode-name) "java")
     ((string-match-p "c-mode" mode-name) "c")
     ((string-match-p "c\\+\\+" mode-name) "cpp")
     ((string-match-p "rust" mode-name) "rust")
     ((string-match-p "go" mode-name) "go")
     ((string-match-p "sh\\|bash" mode-name) "bash")
     ((string-match-p "sql" mode-name) "sql")
     ((string-match-p "html" mode-name) "html")
     ((string-match-p "css" mode-name) "css")
     (t "python")))) ; Default fallback

(defun elt--build-code-generation-prompt (description language)
  "Build a code generation prompt from DESCRIPTION and LANGUAGE."
  (let ((base-prompt (format "Generate %s code for the following requirement:\n\n%s" 
                            language description))
        (comment-instruction (if elt-code-generation-add-comments
                               "\n\nPlease include helpful comments in the code."
                             "\n\nPlease provide clean code without comments."))
        (format-instruction (format "\n\nReturn only the %s code, without explanations or markdown formatting." language)))
    (concat base-prompt comment-instruction format-instruction)))

(defun elt--insert-generated-code (code &optional target-buffer target-point)
  "Insert generated CODE into buffer at appropriate location."
  (if elt-code-generation-insert-directly
      (if (and target-buffer target-point)
          (with-current-buffer target-buffer
            (save-excursion
              (goto-char target-point)
              (insert code)))
        (insert code))
    (let ((buffer (get-buffer-create "*ELT Generated Code*")))
      (with-current-buffer buffer
        (erase-buffer)
        (insert code)
        (goto-char (point-min))
        ;; Try to set appropriate major mode based on detected language
        (let ((language (elt--detect-language-from-buffer)))
          (cond
           ((string= language "python") (python-mode))
           ((string= language "javascript") (js-mode))
           ((string= language "elisp") (emacs-lisp-mode))
           ((string= language "java") (java-mode))
           ((string= language "c") (c-mode))
           ((string= language "cpp") (c++-mode))
           ((string= language "rust") (rust-mode))
           ((string= language "go") (go-mode))
           ((string= language "bash") (sh-mode))
           ((string= language "sql") (sql-mode))
           ((string= language "html") (html-mode))
           ((string= language "css") (css-mode)))))
      (display-buffer buffer))))

;;; Code Generation Commands

(defun elt-generate-code (description &optional language)
  "Generate code based on DESCRIPTION in specified LANGUAGE.
If LANGUAGE is not provided, it will be detected from the current buffer's major mode."
  (interactive "sDescribe what code you want to generate: ")
  (let* ((target-language (or language (elt--detect-language-from-buffer)))
         (prompt (elt--build-code-generation-prompt description target-language))
         (target-buffer (current-buffer))
         (target-point (point)))
    (message "Generating %s code..." target-language)
    (elt--make-request prompt
                       (lambda (response)
                         (message "")
                         (if response
                             (progn
                               (elt--add-to-history prompt response 'generate-code)
                               (unless elt-stream-response
                                 (elt--insert-generated-code response target-buffer target-point)))
                           (elt--show-error "No response received for code generation"))))))

(defun elt-generate-code-with-language (description language)
  "Generate code based on DESCRIPTION in specific LANGUAGE."
  (interactive 
   (list (read-string "Describe what code you want to generate: ")
         (completing-read "Programming language: " 
                         elt-code-generation-languages nil t)))
  (elt-generate-code description language))

(defun elt-generate-function (function-name description &optional language)
  "Generate a function named FUNCTION-NAME based on DESCRIPTION in LANGUAGE."
  (interactive "sFunction name: \nsFunction description: ")
  (let* ((target-language (or language (elt--detect-language-from-buffer)))
         (enhanced-description (format "Create a function named '%s' that %s" 
                                     function-name description))
         (prompt (elt--build-code-generation-prompt enhanced-description target-language))
         (target-buffer (current-buffer))
         (target-point (point)))
    (message "Generating %s function '%s'..." target-language function-name)
    (elt--make-request prompt
                       (lambda (response)
                         (message "")
                         (if response
                             (progn
                               (elt--add-to-history prompt response 'generate-function)
                               (unless elt-stream-response
                                 (elt--insert-generated-code response target-buffer target-point)))
                           (elt--show-error "No response received for function generation"))))))

(defun elt-generate-class (class-name description &optional language)
  "Generate a class named CLASS-NAME based on DESCRIPTION in LANGUAGE."
  (interactive "sClass name: \nsClass description: ")
  (let* ((target-language (or language (elt--detect-language-from-buffer)))
         (enhanced-description (format "Create a class named '%s' that %s" 
                                     class-name description))
         (prompt (elt--build-code-generation-prompt enhanced-description target-language))
         (target-buffer (current-buffer))
         (target-point (point)))
    (message "Generating %s class '%s'..." target-language class-name)
    (elt--make-request prompt
                       (lambda (response)
                         (message "")
                         (if response
                             (progn
                               (elt--add-to-history prompt response 'generate-class)
                               (unless elt-stream-response
                                 (elt--insert-generated-code response target-buffer target-point)))
                           (elt--show-error "No response received for class generation"))))))

(defun elt-generate-tests ()
  "Generate unit tests for the currently selected code."
  (interactive)
  (let ((selected-text (elt--get-selected-text)))
    (if selected-text
        (let* ((language (elt--detect-language-from-buffer))
               (prompt (format "Generate comprehensive unit tests for this %s code:\n\n%s\n\nInclude test cases for normal operation, edge cases, and error conditions." 
                              language selected-text))
               (target-buffer (current-buffer))
               (target-point (if (use-region-p) (region-end) (point))))
          (message "Generating unit tests...")
          (elt--make-request prompt
                             (lambda (response)
                               (message "")
                               (if response
                                   (progn
                                     (elt--add-to-history prompt response 'generate-tests)
                                     (unless elt-stream-response
                                       (elt--insert-generated-code response target-buffer target-point)))
                                 (elt--show-error "No response received for test generation")))))
      (message "No code selected for test generation"))))

(defun elt-add-comments ()
  "Add comprehensive comments to the currently selected code."
  (interactive)
  (let ((selected-text (elt--get-selected-text)))
    (if selected-text
        (let* ((language (elt--detect-language-from-buffer))
               (prompt (format "Add comprehensive comments and documentation to this %s code. Explain what each part does, include parameter descriptions, return values, and any important notes:\n\n%s" 
                              language selected-text))
               (target-buffer (current-buffer))
               (target-start (region-beginning))
               (target-end (region-end)))
          (message "Adding comments to code...")
          (when elt-stream-response
            (delete-region (region-beginning) (region-end)))
          (elt--make-request prompt
                             (lambda (response)
                               (message "")
                               (if response
                                   (progn
                                     (elt--add-to-history prompt response 'add-comments)
                                     (unless elt-stream-response
                                       (elt--insert-response response target-buffer target-start target-end)))
                                 (elt--show-error "No response received for comment generation")))))
      (message "No code selected for commenting"))))

(defun elt-optimize-code ()
  "Optimize the currently selected code for better performance."
  (interactive)
  (let ((selected-text (elt--get-selected-text)))
    (if selected-text
        (let* ((language (elt--detect-language-from-buffer))
               (prompt (format "Optimize this %s code for better performance, readability, and best practices. Explain the improvements made:\n\n%s" 
                              language selected-text))
               (target-buffer (current-buffer))
               (target-start (region-beginning))
               (target-end (region-end)))
          (message "Optimizing code...")
          (when elt-stream-response
            (delete-region (region-beginning) (region-end)))
          (elt--make-request prompt
                             (lambda (response)
                               (message "")
                               (if response
                                   (progn
                                     (elt--add-to-history prompt response 'optimize-code)
                                     (unless elt-stream-response
                                       (elt--insert-response response target-buffer target-start target-end)))
                                 (elt--show-error "No response received for code optimization")))))
      (message "No code selected for optimization"))))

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
                       (when response
                         (elt--add-to-history prompt response 'ask))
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
                               (when response
                                 (elt--add-to-history prompt response 'explain))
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
                                   (progn
                                     (elt--add-to-history style-prompt response 'rewrite)
                                     (unless elt-stream-response
                                       (elt--insert-response response target-buffer target-start target-end)))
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
                                   (progn
                                     (elt--add-to-history prompt response 'translate)
                                     (if elt-translate-use-popup
                                         (elt--display-popup response)
                                       (unless elt-stream-response
                                         (elt--insert-response response target-buffer target-start target-end))))
                                 (elt--show-error "No response received for translation"))))))))

(defun elt-chat ()
  "Start an interactive chat session with the LLM."
  (interactive)
  (let ((buffer (get-buffer-create elt-chat-buffer-name)))
    (with-current-buffer buffer
      (elt-chat-mode)
      (elt-chat--setup-buffer)
					; (display-buffer buffer)
      (switch-to-buffer buffer)
      )))

;;; History Persistence


(defun elt--save-history-to-file ()
  "Save response history to file."
  (when (and elt-save-history-to-file elt--response-history)
    (condition-case err
        (with-temp-file elt-history-file
          (insert ";; ELT Response History\n")
          (insert ";; Generated automatically - do not edit manually\n\n")
          (insert "(setq elt--response-history\n")
          (pp elt--response-history (current-buffer))
          (insert ")\n"))
      (error
       (message "Failed to save ELT history: %s" err)))))

(defun elt--load-history-from-file ()
  "Load response history from file."
  (when (and elt-save-history-to-file (file-exists-p elt-history-file))
    (condition-case err
        (load-file elt-history-file)
      (error
       (message "Failed to load ELT history: %s" err)))))

;;; Response History Commands

(defun elt-history ()
  "Display response history in a dedicated buffer."
  (interactive)
  (if (null elt--response-history)
      (message "No response history available")
    (let ((buffer (get-buffer-create elt--history-buffer-name)))
      (with-current-buffer buffer
        (let ((inhibit-read-only t))
          (erase-buffer)
          (insert "ELT Response History\n")
          (insert (make-string 80 ?=))
          (insert "\n\n")
          (dolist (entry elt--response-history)
            (insert (elt--format-history-entry entry))
            (insert "\n\n"))
          (goto-char (point-min))
          (elt-history-mode)))
      (display-buffer buffer))))

(defun elt-history-clear ()
  "Clear all response history."
  (interactive)
  (when (yes-or-no-p "Clear all response history? ")
    (elt--clear-history)))

(defun elt-history-export ()
  "Export response history to a file."
  (interactive)
  (if (null elt--response-history)
      (message "No response history to export")
    (let ((filename (read-file-name "Export history to: " nil "elt-history.txt")))
      (with-temp-file filename
        (insert "ELT Response History Export\n")
        (insert (format "Generated: %s\n" (current-time-string)))
        (insert (make-string 80 ?=))
        (insert "\n\n")
        (dolist (entry elt--response-history)
          (let* ((timestamp (cdr (assoc 'timestamp entry)))
                 (prompt (cdr (assoc 'prompt entry)))
                 (response (cdr (assoc 'response entry)))
                 (command (cdr (assoc 'command entry)))
                 (provider (cdr (assoc 'provider entry)))
                 (model (cdr (assoc 'model entry)))
                 (time-str (format-time-string "%Y-%m-%d %H:%M:%S" timestamp)))
            (insert (format "[%s] %s (%s/%s)\n" time-str (upcase (symbol-name command)) 
                           (upcase (symbol-name provider)) model))
            (insert (format "Prompt: %s\n" prompt))
            (insert (format "Response:\n%s\n" response))
            (insert (make-string 80 ?-))
            (insert "\n\n"))))
      (message "History exported to %s" filename))))

(defun elt-history-search (query)
  "Search response history for QUERY."
  (interactive "sSearch history: ")
  (if (null elt--response-history)
      (message "No response history available")
    (let ((matches nil))
      (dolist (entry elt--response-history)
        (let ((prompt (cdr (assoc 'prompt entry)))
              (response (cdr (assoc 'response entry))))
          (when (or (string-match-p (regexp-quote query) prompt)
                    (string-match-p (regexp-quote query) response))
            (push entry matches))))
      (if matches
          (let ((buffer (get-buffer-create "*ELT History Search*")))
            (with-current-buffer buffer
              (let ((inhibit-read-only t))
                (erase-buffer)
                (insert (format "ELT History Search Results for: %s\n" query))
                (insert (make-string 80 ?=))
                (insert "\n\n")
                (dolist (entry (reverse matches))
                  (insert (elt--format-history-entry entry))
                  (insert "\n\n"))
                (goto-char (point-min))
                (elt-history-mode)))
            (display-buffer buffer))
        (message "No matches found for: %s" query)))))

;;; History Buffer Mode

(defvar elt-history-mode-map
  (let ((map (make-sparse-keymap)))
    (define-key map (kbd "q") 'quit-window)
    (define-key map (kbd "c") 'elt-history-clear)
    (define-key map (kbd "e") 'elt-history-export)
    (define-key map (kbd "s") 'elt-history-search)
    (define-key map (kbd "r") 'elt-history)
    (define-key map (kbd "n") 'next-line)
    (define-key map (kbd "p") 'previous-line)
    map)
  "Keymap for ELT history buffer.")

(define-derived-mode elt-history-mode special-mode "ELT-History"
  "Major mode for ELT response history buffer."
  (setq buffer-read-only t)
  (setq truncate-lines nil))

;;; Chat Mode

(defvar elt-chat-mode-map
  (let ((map (make-sparse-keymap)))
    (define-key map (kbd "C-c C-c") 'elt-chat--send-message)
    (define-key map (kbd "C-c C-r") 'elt-chat-regenerate-response)
    (define-key map (kbd "C-c C-e") 'elt-chat-edit-last-message)
    (define-key map (kbd "C-c C-y") 'elt-chat-copy-last-response)
    (define-key map (kbd "C-c C-h") 'elt-chat-view-history)
    (define-key map (kbd "C-c C-x") 'elt-chat-export-session)
    (define-key map (kbd "C-c C-s") 'elt-chat-reset-session)
    (define-key map (kbd "C-c C-m") 'elt-chat-change-model)
    (define-key map (kbd "C-c C-t") 'elt-chat-toggle-streaming)
    (define-key map (kbd "C-c C-q") 'kill-buffer-and-window)
    (define-key map (kbd "C-c ?") 'elt-chat-help)
    map)
  "Keymap for ELT chat mode.")


(define-derived-mode elt-chat-mode special-mode "ELT-Chat"
  "Major mode for interactive chat with an LLM."
  :syntax-table nil
  :keymap elt-chat-mode-map
  (setq-local truncate-lines t)
  (setq-local word-wrap t)
  (setq-local buffer-read-only t))


(defun elt-chat--setup-buffer () "Set up the initial state of the chat buffer." (let ((inhibit-read-only t)) (erase-buffer) (setq elt--chat-history nil) (insert "Welcome to ELT Chat!\n\n") (insert "Press C-c C-c to send a message via the minibuffer.\n") (insert "Type C-c ? for help.\n") (insert (make-string (window-width) ?-) "\n")) (setq-local buffer-read-only t))


(defun elt-chat--scroll-to-end () "Keep point at the end of the buffer." (when (eq major-mode 'elt-chat-mode) (goto-char (point-max))))

(defun elt-chat--insert-message (role message) "Insert a message into the chat buffer with ROLE and MESSAGE." (let ((inhibit-read-only t)) (with-current-buffer (get-buffer-create elt-chat-buffer-name) (goto-char (point-max)) (unless (bolp) (insert "\n")) (insert (format "**%s**:\n%s\n\n" (capitalize (symbol-name role)) message)) (goto-char (point-max)))))



(defun elt-chat--send-message (message)
  "Send a MESSAGE to the LLM, reading from minibuffer if interactive."
  (interactive "sUser: ")
  (when (and message (not (string-empty-p message)))
    (elt-chat--insert-message 'user message)
    (setq elt--chat-history (append elt--chat-history `(((role . "user") (content . ,message)))))
    (message "Sending message...")
    (elt--make-request message
                       (lambda (response)
                         (message "")
                         (setq elt--chat-history (append elt--chat-history `(((role . "assistant") (content . ,response)))))
                         (elt-chat--insert-message 'assistant response)
                         (elt--add-to-history message response 'chat))
                       t)))


(defun elt-chat-regenerate-response ()
  "Regenerate the last response from the assistant."
  (interactive)
  (when (and (>= (length elt--chat-history) 2)
             (string= (cdr (assoc 'role (car (last elt--chat-history)))) "assistant"))
    (let* ((last-user-message (cadr (reverse elt--chat-history))))
      (when (string= (cdr (assoc 'role last-user-message)) "user")
        (let ((prompt (cdr (assoc 'content last-user-message))))
          ;; Remove the last user/assistant pair from history
          (setq elt--chat-history (butlast elt--chat-history 2))
          ;; Resend the user's last prompt
          (elt-chat--send-message prompt))))))

(defun elt-chat-edit-last-message ()
  "Edit the last user message and resend it."
  (interactive)
  (when (and (>= (length elt--chat-history) 1) (string= (cdr (assoc 'role (car (last elt--chat-history)))) "user"))
    (let* ((last-message (car (last elt--chat-history)))
           (content (cdr (assoc 'content last-message)))
           (new-content (read-from-minibuffer "Edit message: " content)))
      (when (not (string-equal content new-content))
        (setq elt--chat-history (butlast elt--chat-history))
        (elt-chat--send-message new-content)))))

(defun elt-chat-copy-last-response ()
  "Copy the last assistant response to the kill ring."
  (interactive)
  (when (and elt--chat-history
             (string= (cdr (assoc 'role (car (last elt--chat-history)))) "assistant"))
    (let ((last-response (cdr (assoc 'content (car (last elt--chat-history))))))
      (kill-new last-response)
      (message "Copied last response to kill ring"))))

(defun elt-chat-export-session ()
  "Export the current chat session to a file."
  (interactive)
  (let ((filename (read-file-name "Export chat to: " nil "elt-chat.txt")))
    (with-temp-file filename
      (insert (buffer-string)))
    (message "Chat session exported to %s" filename)))

(defun elt-chat-view-history ()
  "View the full response history."
  (interactive)
  (elt-history))

(defun elt-chat-toggle-streaming ()
  "Toggle streaming of responses."
  (interactive)
  (setq elt-stream-response (not elt-stream-response))
  (message "Streaming is now %s" (if elt-stream-response "ON" "OFF")))


;; (defun elt-chat-toggle-read-only ()
;;   "Toggle streaming of responses."
;;   (interactive)
;;   (setq buffer-read-only (not buffer-read-only))
;;   (message "Buffer read only is now %s" (if buffer-read-only "ON" "OFF")))



(defun elt-chat-change-model ()
  "Change the current LLM model."
  (interactive)
  (let* ((provider elt-provider)
         (current-model (elt--get-model provider))
         (new-model (read-from-minibuffer (format "New model for %s (current: %s): " 
                                                (symbol-name provider) current-model))))
    (cond
     ((eq provider 'ollama) (setq elt-ollama-model new-model))
     ((eq provider 'openai) (setq elt-openai-model new-model))
     ((eq provider 'openrouter) (setq elt-openrouter-model new-model)))
    (message "Model changed to: %s" new-model)))

(defun elt-chat-show-config ()
  "Show the current ELT configuration."
  (interactive)
  (elt-show-current-config))

(defun elt-chat-reset-session ()
  "Reset the current chat session."
  (interactive)
  (when (yes-or-no-p "Reset chat session? This will clear the buffer and history. ")
    (elt-chat--setup-buffer)))

(defun elt-chat-help () "Show help for ELT Chat." (interactive) (with-help-window "*ELT Chat Help*" (princ "ELT Chat Help\n\n") (princ "Keybindings:\n") (princ "  C-c C-c   Send message (from minibuffer)\n") (princ "  C-c C-r   Regenerate last response\n") (princ "  C-c C-e   Edit last user message\n") (princ "  C-c C-y   Copy last response\n") (princ "  C-c C-h   View full history\n") (princ "  C-c C-x   Export chat session\n") (princ "  C-c C-s   Reset chat session\n") (princ "  C-c C-m   Change LLM model\n") (princ "  C-c C-t   Toggle streaming\n") (princ "  C-c C-q   Quit chat\n") (princ "  C-c ?     Show this help\n")))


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
    ;; Core commands
    (define-key map (kbd "C-c l a") 'elt-ask)
    (define-key map (kbd "C-c l x") 'elt-chat)
    (define-key map (kbd "C-c l e") 'elt-explain)
    (define-key map (kbd "C-c l r") 'elt-rewrite)
    (define-key map (kbd "C-c l t") 'elt-translate)
    ;; Code generation commands
    (define-key map (kbd "C-c l g") 'elt-generate-code)
    (define-key map (kbd "C-c l G") 'elt-generate-code-with-language)
    (define-key map (kbd "C-c l f") 'elt-generate-function)
    (define-key map (kbd "C-c l C-c") 'elt-generate-class)
    (define-key map (kbd "C-c l T") 'elt-generate-tests)
    (define-key map (kbd "C-c l d") 'elt-add-comments)
    (define-key map (kbd "C-c l o") 'elt-optimize-code)
    ;; History commands
    (define-key map (kbd "C-c l h") 'elt-history)
    (define-key map (kbd "C-c l H") 'elt-history-search)
    (define-key map (kbd "C-c l C-h") 'elt-history-clear)
    (define-key map (kbd "C-c l E") 'elt-history-export)
    ;; System commands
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
  (elt-mode 1)
  (elt--load-history-from-file))

;;; Initialization and Cleanup

(add-hook 'kill-emacs-hook 'elt--save-history-to-file)

(provide 'elt)
;;; elt.el ends here
