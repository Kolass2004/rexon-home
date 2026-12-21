import 'package:rexon_home/src/features/music/models/music_models.dart';

/// Matches tracks across catalogues (YouTube Music, JioSaavn, and Lossless Addons)
/// following BitChord's strict `TrackMatcher` rules so remixes, live versions, or
/// wrong durations do not silently substitute for the requested recording.
class TrackMatcher {
  static const int durationLimitSec = 30;
  static const int videoDriftLimitSec = 90;
  static const int creditOverrideSec = 2;

  static const Set<String> _versionTokens = {
    'live',
    'acoustic',
    'unplugged',
    'remix',
    'mix',
    'instrumental',
    'karaoke',
    'acapella',
    'a capella',
    'slowed',
    'reverb',
    'sped up',
    'speed up',
    'nightcore',
    'lofi',
    'lo-fi',
    'stripped',
    'orchestral',
    'demo',
    'cover',
    'edit',
    'club',
    'extended',
    'short',
    'radio',
    'reprise',
    'clean',
    'explicit',
    '8d',
    'piano',
    'violin',
    'guitar',
  };

  static const Set<String> _noVocalTokens = {
    'instrumental',
    'karaoke',
    'acapella',
    'a capella',
  };

  static final RegExp _parenRe = RegExp(r'[\(\[]([^\)\]]+)[\)\]]');
  static final RegExp _fromFilmRe = RegExp(
    r'\b(?:from|feat\.?|ft\.?|featuring|with|original motion picture|soundtrack)\b',
    caseSensitive: false,
  );
  static final RegExp _nonWordRe = RegExp(r'[^\p{L}\p{N}\s]', unicode: true);
  static final RegExp _multiSpaceRe = RegExp(r'\s+');

  /// Generates queries best-first (title + primary artist, then title only).
  static List<String> buildQueries(MusicTrack target) {
    final cleanedTitle = searchableTitle(target.title, target.artistText);
    if (cleanedTitle.isEmpty) return const [];
    final artist = primaryArtist(target.artistText);
    final queries = <String>[
      if (artist.isNotEmpty) '$cleanedTitle $artist',
      cleanedTitle,
    ];
    return queries.toSet().toList();
  }

  /// Strips packaging like `(From "Leo")`, `[Official Video]`, `ft. X` for search.
  static String searchableTitle(String rawTitle, [String artist = '']) {
    var out = rawTitle.trim();
    // Keep genuine version words (remix/live/acoustic/unplugged/instrumental) in query,
    // discard packaging suffixes like (From "...") / [Official Audio].
    out = out.replaceAllMapped(_parenRe, (m) {
      final inner = (m.group(1) ?? '').trim();
      final norm = _normalizeWords(inner);
      if (_containsVersionToken(norm)) return ' $inner ';
      return ' ';
    });
    // Remove trailing " - From ..." or " | Official Video"
    out = out.replaceAll(
      RegExp(
        r'\s*[-|]\s*(?:official\s+(?:video|audio|lyric|music\s+video|visualizer)|from\s+.*|lyrics?)\s*$',
        caseSensitive: false,
      ),
      '',
    );
    out = out.replaceAll(
      RegExp(r'\b(?:feat\.?|ft\.?|featuring)\s+[^-–(]+', caseSensitive: false),
      ' ',
    );
    out = out.replaceAll(_multiSpaceRe, ' ').trim();
    if (out.isEmpty) return rawTitle.trim();
    return out;
  }

  static String primaryArtist(String rawArtist) {
    final trimmed = rawArtist.trim();
    if (trimmed.isEmpty) return '';
    final parts = trimmed.split(RegExp(r',|&|\bfeat\.?\b|\bft\.?\b|\bx\b', caseSensitive: false));
    final first = parts.first.trim();
    if (first.toLowerCase() == 'various artists' || first.toLowerCase() == 'topic') {
      return parts.length > 1 ? parts[1].trim() : '';
    }
    return first;
  }

  static TrackTitleParts splitTitle(String title) {
    final versions = <String>{};
    final context = <String>{};
    var coreText = title;

    for (final m in _parenRe.allMatches(title)) {
      final inside = (m.group(1) ?? '').trim();
      final words = _normalizeWords(inside);
      var hitVersion = false;
      for (final token in _versionTokens) {
        if (words.contains(token)) {
          versions.add(token);
          hitVersion = true;
        }
      }
      if (!hitVersion && inside.isNotEmpty) {
        context.addAll(words.split(' ').where((w) => w.isNotEmpty && !_fromFilmRe.hasMatch(w)));
      }
    }

    coreText = coreText.replaceAll(_parenRe, ' ');
    coreText = coreText.replaceAll(
      RegExp(r'\b(?:feat\.?|ft\.?|featuring)\s+.*$', caseSensitive: false),
      ' ',
    );
    // Also detect un-bracketed trailing version tokens after `-`
    final dashIdx = coreText.indexOf(' - ');
    if (dashIdx > 0) {
      final suffix = _normalizeWords(coreText.substring(dashIdx + 3));
      var suffixIsVersion = false;
      for (final token in _versionTokens) {
        if (suffix.contains(token)) {
          versions.add(token);
          suffixIsVersion = true;
        }
      }
      if (suffixIsVersion ||
          suffix.contains('official') ||
          suffix.contains('from ') ||
          suffix.contains('lyric')) {
        coreText = coreText.substring(0, dashIdx);
      }
    }

    final core = _normalizeWords(coreText);
    return TrackTitleParts(core: core, versions: versions, context: context);
  }

  /// Scores candidate against target. Returns null if rejected. Higher is better.
  static int? score(MusicTrack target, MusicTrack candidate) {
    final wanted = splitTitle(target.title);
    final got = splitTitle(candidate.title);
    if (wanted.core.isEmpty || got.core.isEmpty) return null;

    final bool titleMatched = wanted.core == got.core ||
        (wanted.core.length > 3 &&
            got.core.length > 3 &&
            (wanted.core.contains(got.core) || got.core.contains(wanted.core)));
    if (!titleMatched) return null;

    // Require matching version markers (e.g. remix vs studio vs instrumental)
    final albumWords = _normalizeWords(candidate.album ?? '');
    final gotVersions = {...got.versions};
    for (final nv in _noVocalTokens) {
      if (albumWords.contains(nv)) gotVersions.add(nv);
    }
    for (final v in wanted.versions) {
      if (albumWords.contains(v)) gotVersions.add(v);
    }
    if (wanted.versions.length != gotVersions.length ||
        !wanted.versions.containsAll(gotVersions)) {
      return null;
    }

    final artistPts = _artistScore(target.artistText, candidate.artistText);
    final targetDur = target.durationSeconds > 0 ? target.durationSeconds : null;
    final gotDur = candidate.durationSeconds > 0 ? candidate.durationSeconds : null;
    final durPts = _durationScore(
      targetDur,
      gotDur,
      allowVideoDrift: artistPts != null,
    );
    if (durPts == null) return null;

    final effectiveArtistPts = artistPts ??
        ((targetDur != null &&
                gotDur != null &&
                (targetDur - gotDur).abs() <= creditOverrideSec)
            ? 0
            : null);
    if (effectiveArtistPts == null) return null;

    var total = 1000 + effectiveArtistPts + durPts;
    if (wanted.core == got.core) total += 250;
    if (target.album != null &&
        target.album!.isNotEmpty &&
        candidate.album != null &&
        _normalizeWords(target.album!) == _normalizeWords(candidate.album!)) {
      total += 120;
    }
    return total;
  }

  /// Conservative collision guard when JioSaavn returns multiple distinct albums
  /// with matching title+artist and the target gave no album name.
  static bool hasConflictingAlbums(
    List<MusicTrack> validCandidates,
    MusicTrack target,
  ) {
    if ((target.album ?? '').trim().isNotEmpty) return false;
    final albums = validCandidates
        .map((c) => _normalizeWords(c.album ?? ''))
        .where((a) => a.isNotEmpty)
        .toSet();
    return albums.length > 1;
  }

  static int? _artistScore(String wantedRaw, String gotRaw) {
    final wTokens = _artistTokens(wantedRaw);
    final gTokens = _artistTokens(gotRaw);
    if (wTokens.isEmpty || gTokens.isEmpty) return 40;
    var overlap = 0;
    for (final w in wTokens) {
      for (final g in gTokens) {
        if (w == g || (w.length > 3 && g.length > 3 && (w.contains(g) || g.contains(w)))) {
          overlap++;
          break;
        }
      }
    }
    if (overlap == 0) return null;
    return 180 + overlap * 40;
  }

  static Set<String> _artistTokens(String raw) {
    final normalized = _normalizeWords(raw);
    return normalized
        .split(' ')
        .where((t) =>
            t.length >= 2 &&
            t != 'feat' &&
            t != 'ft' &&
            t != 'featuring' &&
            t != 'and' &&
            t != 'with' &&
            t != 'topic' &&
            t != 'various' &&
            t != 'artists')
        .toSet();
  }

  static int? _durationScore(
    int? targetSec,
    int? gotSec, {
    required bool allowVideoDrift,
  }) {
    if (targetSec == null || targetSec <= 0 || gotSec == null || gotSec <= 0) {
      return 30;
    }
    final diff = (targetSec - gotSec).abs();
    final limit = allowVideoDrift ? videoDriftLimitSec : durationLimitSec;
    if (diff > limit) return null;
    if (diff <= 2) return 200;
    if (diff <= 6) return 140;
    if (diff <= 15) return 80;
    return 20;
  }

  static bool _containsVersionToken(String norm) {
    for (final token in _versionTokens) {
      if (norm.contains(token)) return true;
    }
    return false;
  }

  static String _normalizeWords(String input) {
    final folded = _foldDiacritics(input.toLowerCase());
    return folded
        .replaceAll('&', ' ')
        .replaceAll(_nonWordRe, ' ')
        .replaceAll(_multiSpaceRe, ' ')
        .trim();
  }

  static String _foldDiacritics(String s) {
    const map = {
      'á': 'a', 'à': 'a', 'â': 'a', 'ä': 'a', 'ã': 'a', 'å': 'a',
      'é': 'e', 'è': 'e', 'ê': 'e', 'ë': 'e',
      'í': 'i', 'ì': 'i', 'î': 'i', 'ï': 'i',
      'ó': 'o', 'ò': 'o', 'ô': 'o', 'ö': 'o', 'õ': 'o', 'ø': 'o',
      'ú': 'u', 'ù': 'u', 'û': 'u', 'ü': 'u',
      'ñ': 'n', 'ç': 'c', 'ÿ': 'y',
    };
    final buf = StringBuffer();
    for (final r in s.runes) {
      final ch = String.fromCharCode(r);
      buf.write(map[ch] ?? ch);
    }
    return buf.toString();
  }
}

class TrackTitleParts {
  final String core;
  final Set<String> versions;
  final Set<String> context;
  const TrackTitleParts({
    required this.core,
    required this.versions,
    required this.context,
  });
}
