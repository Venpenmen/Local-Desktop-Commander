export const claudeProfile = Object.freeze({
  id: 'claude',
  clientName: 'Local DC Claude',
  resourceName: 'Local DC Claude',
  realm: 'LDC Claude',
  allowDcr: true,
  callbackPattern: /^https:\/\/claude\.(?:ai|com)\/api\/mcp\/auth_callback$/,
  invalidCallbackError: 'INVALID_CLAUDE_CALLBACK',
  acceptRootOrTrailingResource: true
});
