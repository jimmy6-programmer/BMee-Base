import 'package:beloli/shared/utils/product_images.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('parseProductImageUrls returns empty list when both null/empty', () {
    expect(parseProductImageUrls(null, null), isEmpty);
    expect(parseProductImageUrls(null, ''), isEmpty);
    expect(parseProductImageUrls([], null), isEmpty);
  });

  test('parseProductImageUrls falls back to legacy when image_urls missing/empty', () {
    expect(parseProductImageUrls(null, 'https://example.com/img.jpg'),
        ['https://example.com/img.jpg']);
    expect(parseProductImageUrls([], 'https://example.com/img.jpg'),
        ['https://example.com/img.jpg']);
    expect(parseProductImageUrls(['', '  '], 'https://example.com/img.jpg'),
        ['https://example.com/img.jpg']);
  });

  test('parseProductImageUrls returns all non-empty image_urls in order', () {
    final urls = [
      'https://example.com/1.jpg',
      'https://example.com/2.jpg',
      'https://example.com/3.jpg',
    ];
    expect(parseProductImageUrls(urls, 'https://example.com/legacy.jpg'), urls);
  });

  test('parseProductImageUrls trims and filters empty strings', () {
    final raw = [
      '  https://example.com/1.jpg  ',
      '',
      'https://example.com/2.jpg',
      '   ',
    ];
    expect(parseProductImageUrls(raw, null), [
      'https://example.com/1.jpg',
      'https://example.com/2.jpg',
    ]);
  });

  test('parseProductImageUrls preserves order from image_urls array', () {
    final raw = [
      'https://example.com/a.jpg',
      'https://example.com/b.jpg',
      'https://example.com/c.jpg',
    ];
    final result = parseProductImageUrls(raw, null);
    expect(result, raw);
    expect(result[0], 'https://example.com/a.jpg');
    expect(result[1], 'https://example.com/b.jpg');
    expect(result[2], 'https://example.com/c.jpg');
  });
}
