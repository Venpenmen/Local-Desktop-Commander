export const geminiProfile = Object.freeze({
  id: 'gemini',
  clientName: 'Local DC Gemini',
  resourceName: 'Local DC Gemini',
  realm: 'LDC Gemini',
  allowDcr: false,
  callbackPattern: /^https:\/\/oauth-redirect(?:-sandbox|-test)?\.googleusercontent\.com\/[ra]\/[A-Za-z0-9._~-]+$/,
  invalidCallbackError: 'INVALID_GOOGLE_CALLBACK',
  acceptRootOrTrailingResource: false
});
