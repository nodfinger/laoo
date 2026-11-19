/// Checks that a standalone template does not require remote asset servers.
/// Navigation links are allowed; they are not dependencies of the template.
/// This is not an HTML sanitizer: untrusted templates must still be isolated.
class IntranetTemplateOfflineCheck {
  static final _remoteAsset = RegExp(
    r'''<(?:script|link|img|iframe|video|audio|source)\b[^>]*\b(?:src|href|poster)\s*=\s*["']\s*(?:https?:)?//''',
    caseSensitive: false,
  );
  static final _cssRemote = RegExp(
    r'''(?:url\(\s*["']?\s*(?:https?:)?//|@import\s+(?:url\()?\s*["']?\s*(?:https?:)?//)''',
    caseSensitive: false,
  );
  static final _relativeAsset = RegExp(
    r'''<(?:script|link|img|iframe|video|audio|source)\b[^>]*\b(?:src|href|poster)\s*=\s*["']\s*(?!data:|blob:|#|https?://|//)[^"']+''',
    caseSensitive: false,
  );
  static final _relativeCss = RegExp(
    r'''(?:url\(\s*|@import\s+)["']?\s*(?!data:|blob:|#|https?://|//)[^)'"\s]+''',
    caseSensitive: false,
  );

  static bool isSelfContained(String html) =>
      !_remoteAsset.hasMatch(html) &&
      !_cssRemote.hasMatch(html) &&
      !_relativeAsset.hasMatch(html) &&
      !_relativeCss.hasMatch(html);
}
