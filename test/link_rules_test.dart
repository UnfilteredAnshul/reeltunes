import 'package:flutter_test/flutter_test.dart';

import 'package:reel_tune/link_rules.dart';

void main() {
  group('linkProblem', () {
    test('accepts the four supported short links', () {
      expect(linkProblem('https://youtube.com/shorts/abc123'), isNull);
      expect(linkProblem('https://youtu.be/abc123'), isNull);
      expect(linkProblem('https://www.instagram.com/reel/abc123/'), isNull);
      expect(linkProblem('https://www.facebook.com/reel/123456'), isNull);
      expect(linkProblem('https://vt.tiktok.com/ZSabc123/'), isNull);
    });

    test('refuses long-form YouTube and non-https links', () {
      expect(linkProblem('https://youtube.com/watch?v=abc'), isNotNull);
      expect(linkProblem('http://youtu.be/abc123'), isNotNull);
    });

    test('asks for a link when the box is empty', () {
      expect(linkProblem('   '), 'Paste a link first');
    });
  });

  group('canonicalLink', () {
    test('the same reel with tracking params is one identity', () {
      final plain = canonicalLink('https://www.instagram.com/reel/ABC123/');
      expect(
        canonicalLink(
          'https://www.instagram.com/reel/ABC123/?igsh=MTZ0b2V4YW1wbGU%3D',
        ),
        plain,
      );
      expect(
        canonicalLink('https://instagram.com/reel/ABC123?utm_source=share'),
        plain,
      );
    });

    test('scheme, www and a trailing slash do not change identity', () {
      expect(
        canonicalLink('https://www.tiktok.com/@user/video/123/'),
        canonicalLink('tiktok.com/@user/video/123'),
      );
    });

    test('different reels from the same account stay distinct', () {
      final first = canonicalLink(
        'https://www.instagram.com/reel/AAA111/?igsh=one',
      );
      final second = canonicalLink(
        'https://www.instagram.com/reel/BBB222/?igsh=two',
      );
      expect(first, isNot(second));
    });
  });
}
