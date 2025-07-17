---
inclusion: fileMatch
fileMatchPattern: '*api*'
---

# API Integration Guidelines

When working with API-related code in this project, follow these guidelines:

## Error Handling
- Always implement proper error handling for API requests
- Use condition-case to catch and handle errors gracefully
- Provide meaningful error messages to users
- Consider network timeouts and retries for unreliable connections

## Security
- Never hardcode API keys in the code
- Use environment variables or secure storage for API keys
- Validate and sanitize all user inputs before sending to APIs
- Be cautious with response data that might contain sensitive information

## Performance
- Implement request throttling when appropriate
- Use streaming responses when possible for better user experience
- Consider caching responses when appropriate
- Optimize payload size to reduce bandwidth usage

## Testing
- Create mock responses for testing API integrations
- Test error conditions and edge cases
- Verify proper handling of rate limits and API changes