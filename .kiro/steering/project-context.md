# Emacs LLM Tools Project Context

## Project Overview
Emacs LLM Tools (ELT) is an Emacs package that provides integration with various LLM providers (Ollama, OpenAI, OpenRouter) to enhance the Emacs editing experience with AI capabilities.

## Key Components
- Core functionality for making API requests to LLM providers
- User-facing commands for asking questions, explaining code, rewriting text, and translating content
- Configuration system for customizing behavior and provider settings
- Error handling and response processing

## Development Guidelines
- Maintain compatibility with Emacs 26.1+
- Follow Emacs Lisp coding conventions
- Ensure proper error handling for network requests
- Keep the codebase modular and maintainable
- Prioritize user experience and performance

## Testing
When implementing new features or fixing bugs:
- Test with different LLM providers
- Verify error handling works correctly
- Check performance with streaming and non-streaming responses