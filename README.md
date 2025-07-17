# Emacs LLM Tools

[![Kiro Compatible](https://img.shields.io/badge/Kiro-Compatible-blue)](https://github.com/yourusername/elt)

## Core Features

- **`elt-ask`**: Ask questions directly (C-c l a)
- **`elt-explain`**: Explain selected text with context (C-c l e)
- **`elt-rewrite`**: Rewrite selected text with style options (C-c l r)
- **`elt-translate`**: Translate selected text (C-c l t)

## Key Features

- **Async requests**: Won't block Emacs while waiting for responses
- **Context awareness**: `elt-explain` includes surrounding code for better understanding
- **Flexible response handling**: Can insert directly or show in separate buffer
- **Error handling**: Graceful handling of network issues and API errors
- **Customizable**: All settings via `defcustom`
- **Health check**: `elt-check-ollama` to verify connection

## Usage

1. Save as `elt.el` in your Emacs config directory
2. Add to your init file:
   ```elisp
   (load "path/to/elt.el")
   (elt-enable)  ; Enable globally
   ```
3. Make sure Ollama is running: `ollama serve`
4. Customize the model: `M-x customize-group RET elt RET`

## Configuration

Here is an example of how you can configure `elt.el` in your `init.el` file. You will need to adjust the path to `elt.el` to match your system.

```elisp
;; 1. Add elt.el to your Emacs load-path
;;    Replace the path with the actual location of your elt.el file.
(add-to-list 'load-path "/Users/risent/Code/github/elt.el/")

;; 2. Load the library
(require 'elt)

;; 3. Customize variables (optional)
;;    Here are some common settings you might want to configure.

;; Set your preferred LLM provider ('ollama, 'openai, or 'openrouter)
(setq elt-provider 'ollama)

;; Set the model for your chosen provider
(setq elt-ollama-model "llama3")
;; (setq elt-openai-model "gpt-4o")

;; Configure the SOCKS5 proxy (if you need one)
;; (setq elt-socks-proxy "localhost:9050")

;; Decide how translations are displayed
;; Set to 't to use a popup, or 'nil to insert the translation directly.
(setq elt-translate-use-popup t)

;; Control whether responses are inserted directly or in a separate buffer
;; 't = insert at point, 'nil = use a separate buffer
(setq elt-insert-response-directly nil)


;; 4. Enable the minor mode to activate the keybindings
(elt-mode 1)

;; You can now use the keybindings, such as:
;; C-c l a  (elt-ask)
;; C-c l t  (elt-translate)
;; C-c l e  (elt-explain)
```

After adding this code to your `init.el`, you'll need to restart Emacs or evaluate the code for the changes to take effect.

## Quick Start
- `C-c l c` - Check if Ollama is working
- `C-c l a` - Ask a question
- Select text and `C-c l e` - Explain it
- Select text and `C-c l r` - Rewrite it
- Select text and `C-c l t` - Translate it
- `C-c l h` - View response history
- `C-c l H` - Search response history
- `C-c l C` - Clear response history
- `C-c l E` - Export response history

The code includes proper error handling, customization options, and a minor mode with keybindings.

## Response History

ELT automatically tracks all your AI interactions, allowing you to review, search, and reuse previous responses:

### History Features

- **Automatic tracking**: All responses are saved with timestamps, prompts, and metadata
- **History browser**: View all previous interactions in a dedicated buffer
- **Search functionality**: Find specific responses by searching prompts or content
- **Export capability**: Save your history to a file for backup or sharing
- **Persistence**: Optionally save history between Emacs sessions

### History Commands

- `C-c l h` - Open history browser
- `C-c l H` - Search history for specific content
- `C-c l C` - Clear all history (with confirmation)
- `C-c l E` - Export history to a text file

### History Browser Navigation

In the history buffer, use these keys:
- `q` - Quit history buffer
- `n/p` - Navigate up/down
- `s` - Search history
- `c` - Clear history
- `e` - Export history
- `r` - Refresh history view

### History Configuration

```elisp
;; Maximum number of responses to keep (default: 50)
(setq elt-max-history-size 100)

;; Enable persistent history across sessions
(setq elt-save-history-to-file t)

;; Custom history file location
(setq elt-history-file "~/.emacs.d/my-elt-history.el")
```

## Kiro Integration

This project is fully compatible with Kiro IDE, providing enhanced development capabilities:

### Available Kiro Features

- **Project Context**: Detailed project information and development guidelines
- **API Guidelines**: Best practices for API integrations (loaded when working with API code)
- **Accessibility Guidelines**: Available on-demand for UI/UX improvements
- **Automated Testing**: Hooks to check syntax and suggest improvements when saving files
- **Feature Development**: Spec templates for structured feature development
- **AWS Documentation**: Integration with AWS documentation tools via MCP

### Using Kiro with this Project

1. Open the project in Kiro IDE
2. Access project context with `#project-context`
3. Use `#accessibility` when working on UI improvements
4. Save `.el` files to trigger automated checks
5. Follow spec templates when developing new features

For more information about Kiro, visit [Kiro Documentation](https://github.com/yourusername/kiro-docs).
