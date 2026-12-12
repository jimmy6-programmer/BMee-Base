/// Helpers for resolving the ordered list of product image URLs.
///
/// Supabase stores product images in two columns:
///   * `image_urls` - ordered `TEXT[]` of every uploaded image
///   * `image_url`  - legacy single primary image
///
/// Legacy rows only have `image_url`, so the list always falls back to it.
library;

/// Parses the raw `image_urls` column into a clean list of URLs.
///
/// Falls back to [legacyImageUrl] when the column is missing, empty or holds
/// only blank entries, so legacy products keep rendering their image.
List<String> parseProductImageUrls(dynamic rawImageUrls, String? legacyImageUrl) {
  final urls = <String>[];

  if (rawImageUrls is List) {
    for (final item in rawImageUrls) {
      if (item is String && item.trim().isNotEmpty) {
        urls.add(item.trim());
      }
    }
  }

  if (urls.isEmpty) {
    final legacy = legacyImageUrl?.trim();
    if (legacy != null && legacy.isNotEmpty) {
      urls.add(legacy);
    }
  }

  return urls;
}
