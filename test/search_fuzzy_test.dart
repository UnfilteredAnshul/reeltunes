import 'package:flutter_test/flutter_test.dart';

import 'package:reel_tune/search_fuzzy.dart';

void main() {
  group('searchFuzzyMatch', () {
    test('letters in order with extras between them still match', () {
      expect(searchFuzzyMatch('axbyc', 'abc'), isTrue);
      expect(searchFuzzyMatch('my favourite song', 'favsong'), isTrue);
    });

    test('transposed letters within edit distance match', () {
      expect(searchFuzzyMatch('the remix', 'hte'), isTrue);
      expect(searchFuzzyMatch('midnight drive', 'midnight driev'), isTrue);
    });

    test('missing or extra letters match on longer words', () {
      expect(searchFuzzyMatch('yesterday', 'yestarday'), isTrue);
      expect(searchFuzzyMatch('all night long', 'al zebra'), isFalse);
    });

    test('unrelated queries do not match', () {
      expect(searchFuzzyMatch('morning rays', 'xyz'), isFalse);
      expect(searchFuzzyMatch('quiet storm', 'partty'), isFalse);
    });

    test('short tokens do not fuzzy-match by edit distance', () {
      // "ab" is neither a subsequence of "acb..." apart from exact letters;
      // guard against two-letter queries matching the whole library.
      expect(searchFuzzyMatch('zz top', 'ab'), isFalse);
    });
  });

  group('searchLev', () {
    test('edit distances', () {
      expect(searchLev('abc', 'abc'), 0);
      expect(searchLev('abc', 'abd'), 1);
      expect(searchLev('kitten', 'sitting'), 3);
      expect(searchLev('', 'abc'), 3);
    });
  });
}
