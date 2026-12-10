// Spelling-tolerant search matching, kept pure so it can be unit tested
// without the widget tree (same pattern as link_rules.dart).

/// True when every letter of [query] appears in [text] in order, with other
/// letters allowed in between ("abc" is a subsequence of "aXbYc").
bool searchSubsequence(String text, String query) {
  if (query.isEmpty) return false;
  var qi = 0;
  for (var i = 0; i < text.length && qi < query.length; i++) {
    if (text[i] == query[qi]) qi++;
  }
  return qi == query.length;
}

/// Spelling-tolerant match against one field: in-order letters, or every
/// query token matching some word within a small edit distance (covers
/// transposed, missing and extra letters). Tokens shorter than 3 letters
/// only match exactly or as a subsequence, so "ab" cannot fuzzy-match every
/// word in the library. Both inputs must already be lowercased.
bool searchFuzzyMatch(String text, String q) {
  if (searchSubsequence(text, q)) return true;
  final words =
      text.split(RegExp(r'[^a-z0-9]+')).where((w) => w.isNotEmpty).toList();
  if (words.isEmpty) return false;
  final tokens = q.split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList();
  if (tokens.isEmpty) return false;
  bool tokenMatches(String tok) {
    if (text.contains(tok) || searchSubsequence(text, tok)) return true;
    final limit = tok.length >= 7 ? 2 : (tok.length >= 3 ? 1 : 0);
    if (limit == 0) return false;
    for (final w in words) {
      if ((w.length - tok.length).abs() > limit) continue;
      if (searchLev(tok, w) <= limit) return true;
    }
    return false;
  }

  return tokens.every(tokenMatches);
}

/// Damerau-Levenshtein (optimal string alignment) edit distance: an adjacent
/// transposition costs 1, so the most common typo — swapped neighbouring
/// letters — stays within tolerance.
int searchLev(String a, String b) {
  if (a == b) return 0;
  final m = a.length, n = b.length;
  if (m == 0) return n;
  if (n == 0) return m;
  var prevPrev = List<int>.filled(n + 1, 0);
  var prev = List<int>.generate(n + 1, (i) => i);
  for (var i = 1; i <= m; i++) {
    final cur = List<int>.filled(n + 1, i);
    for (var j = 1; j <= n; j++) {
      final cost = a[i - 1] == b[j - 1] ? 0 : 1;
      var v = prev[j] + 1;
      if (cur[j - 1] + 1 < v) v = cur[j - 1] + 1;
      if (prev[j - 1] + cost < v) v = prev[j - 1] + cost;
      // Adjacent transposition: "hte" -> "the" in one edit.
      if (i > 1 && j > 1 && a[i - 1] == b[j - 2] && a[i - 2] == b[j - 1]) {
        if (prevPrev[j - 2] + 1 < v) v = prevPrev[j - 2] + 1;
      }
      cur[j] = v;
    }
    prevPrev = prev;
    prev = cur;
  }
  return prev[n];
}
