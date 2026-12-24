/// URL utility functions for detecting and extracting URLs from text
class UrlUtils {
  /// Regular expression to match URLs
  static final RegExp urlRegex = RegExp(
    r'https?://(?:www\.)?[-a-zA-Z0-9@:%._\+~#=]{1,256}\.[a-zA-Z0-9()]{1,6}\b(?:[-a-zA-Z0-9()@:%_\+.~#?&/=]*)',
    caseSensitive: false,
  );

  /// Extract first URL from text
  static String? extractFirstUrl(String text) {
    final match = urlRegex.firstMatch(text);
    return match?.group(0);
  }

  /// Extract all URLs from text
  static List<String> extractAllUrls(String text) {
    return urlRegex.allMatches(text).map((m) => m.group(0)!).toList();
  }

  /// Check if text contains any URL
  static bool containsUrl(String text) {
    return urlRegex.hasMatch(text);
  }

  /// Check if URL is from a supported social media platform
  static bool isSocialMediaUrl(String url) {
    final lower = url.toLowerCase();
    return lower.contains('tiktok.com') ||
        lower.contains('instagram.com') ||
        lower.contains('youtube.com') ||
        lower.contains('youtu.be') ||
        lower.contains('twitter.com') ||
        lower.contains('x.com') ||
        lower.contains('facebook.com') ||
        lower.contains('fb.watch') ||
        lower.contains('linkedin.com') ||
        lower.contains('reddit.com') ||
        lower.contains('pinterest.com') ||
        lower.contains('snapchat.com') ||
        lower.contains('twitch.tv') ||
        lower.contains('vimeo.com') ||
        lower.contains('spotify.com');
  }
}
