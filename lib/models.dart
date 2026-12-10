// ReelTune data models + central store.
// Library persists as JSON in the app documents dir; settings in
// SharedPreferences. Migrate to Hive later if needed.

import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'entitlements.dart';
import 'link_rules.dart';

enum AppThemeMode { system, light, dark }

enum ViewMode { list, grid }

enum RtLoop { off, smart, customRange, infinite }

enum SortBy { manual, name, dateAdded }

class Folder {
  final String id;
  String name;
  String emoji;
  Folder({required this.id, required this.name, required this.emoji});

  Map<String, dynamic> toMap() => {'id': id, 'name': name, 'emoji': emoji};
  static Folder fromMap(Map<String, dynamic> m) =>
      Folder(id: m['id'], name: m['name'], emoji: m['emoji'] ?? '📁');
}

class Track {
  final String id;
  String title;
  final String source; // 'import' for now; tiktok/ig/yts once extraction lands
  String path; // absolute path or content:// URI of the audio file
  /// File name inside the audios folder. It is how the folder and the library
  /// are matched, and it is what the metadata mirror stores (URIs do not
  /// survive a reinstall, names do).
  String fileName;

  /// The link this track was extracted from (`''` for imports). Used to stop
  /// the same reel being added twice.
  String sourceUrl;

  /// SAF tree the file was picked from (`''` when it lives inside the audios
  /// folder). Android drops per-file grants on uninstall, so the folder is what
  /// the user reconnects after a reinstall; the name inside it is then used to
  /// rebuild this track's path.
  String sourceTree;
  int durationMs; // filled after the first successful load
  List<String> folderIds;

  /// Epoch ms this audio was added to ReelTunes. This is the add moment, not
  /// the file's timestamp: removing and re-adding an audio must put it back on
  /// top of "Recently added".
  int addedAtMs; // 0 for tracks added before this field

  Track({
    required this.id,
    required this.title,
    required this.source,
    required this.path,
    this.fileName = '',
    this.sourceUrl = '',
    this.sourceTree = '',
    this.durationMs = 0,
    int? addedAtMs,
    List<String>? folderIds,
  })  : addedAtMs = addedAtMs ?? 0,
        folderIds = folderIds ?? [];

  Map<String, dynamic> toMap() => {
        'id': id,
        'title': title,
        'source': source,
        'path': path,
        'fileName': fileName,
        'sourceUrl': sourceUrl,
        'sourceTree': sourceTree,
        'durationMs': durationMs,
        'addedAtMs': addedAtMs,
        'folderIds': folderIds,
      };

  static Track fromMap(Map<String, dynamic> m) => Track(
        id: m['id']?.toString() ?? '',
        title: m['title']?.toString() ?? 'Audio',
        source: m['source']?.toString() ?? 'import',
        path: m['path']?.toString() ?? '',
        fileName: m['fileName']?.toString() ?? '',
        sourceUrl: m['sourceUrl']?.toString() ?? '',
        sourceTree: m['sourceTree']?.toString() ?? '',
        durationMs: (m['durationMs'] as num?)?.toInt() ?? 0,
        addedAtMs: (m['addedAtMs'] as num?)?.toInt() ?? 0,
        folderIds: List<String>.from(m['folderIds'] ?? const []),
      );
}

/// A folder the user imported files from. Kept so a reinstall can ask for the
/// same folder again (one by one) and rewrite every dead content:// path.
class SourceFolder {
  final String uri;
  String name;
  SourceFolder({required this.uri, required this.name});

  Map<String, dynamic> toMap() => {'uri': uri, 'name': name};
  static SourceFolder fromMap(Map<String, dynamic> m) {
    final uri = m['uri']?.toString() ?? '';
    final stored = m['name']?.toString().trim() ?? '';
    final derived = folderNameFromTree(uri);
    final generic =
        stored.isEmpty || stored == 'Imported files' || stored == 'Folder';
    return SourceFolder(uri: uri, name: generic ? derived : stored);
  }
}

/// Best-effort folder name from a SAF tree URI. The picker stores the display
/// name, but older records only kept the tree URI; stripping it gives
/// `primary:Movies/Reels` -> `Reels` instead of a generic label.
String folderNameFromTree(String uri) {
  if (uri.isEmpty) return 'Folder';
  try {
    final decoded = Uri.decodeComponent(uri);
    const marker = '/tree/';
    final at = decoded.indexOf(marker);
    final id = at >= 0 ? decoded.substring(at + marker.length) : decoded;
    final clean = id.split('?').first;
    final tail =
        clean.contains(':') ? clean.substring(clean.indexOf(':') + 1) : clean;
    final parts = tail.split('/').where((s) => s.trim().isNotEmpty).toList();
    if (parts.isNotEmpty) return parts.last.trim();
  } catch (_) {
    /* a malformed URI just falls back */
  }
  return 'Folder';
}

/// True for a tree URI that names an actual folder (not a provider pseudo-id
/// such as `tree/msf:`). Older builds synthesised those for single-file picks
/// from MediaStore/Downloads; they can never be reconnected, so they must not
/// show up as phantom rows in the reconnect list.
bool isUsableTreeUri(String uri) {
  if (!uri.contains('/tree/')) return false;
  try {
    final decoded = Uri.decodeComponent(uri);
    const marker = '/tree/';
    final id = decoded.substring(decoded.indexOf(marker) + marker.length);
    final clean = id.split('?').first;
    final tail =
        clean.contains(':') ? clean.substring(clean.indexOf(':') + 1) : clean;
    return tail.trim().isNotEmpty;
  } catch (_) {
    return false;
  }
}

/// Central app state — library + settings. Single instance `AppStore.I`.
class AppStore extends ChangeNotifier {
  AppStore._();
  static final AppStore I = AppStore._();

  final List<Track> tracks = [];
  final List<Folder> folders = [];

  // settings
  AppThemeMode themeMode = AppThemeMode.system;
  ViewMode folderView = ViewMode.grid;
  ViewMode trackView = ViewMode.list;
  bool firstRunDone = false;

  /// The audios folder as a SAF tree. Android denies raw paths in Download, so
  /// this is the real storage location.
  bool audiosLinked = false;
  String audiosUri = '';
  String audiosName = '';
  bool audiosWritable = false;

  /// Set by LibrarySync: mirrors playlists into the audios folder after saves.
  Future<void> Function()? onLibrarySaved;

  /// File names the user took out of the library with "Remove from ReelTunes".
  /// The file stays in the audios folder, so without this list the folder scan
  /// would quietly put it back. Mirrored into the audios folder, because a
  /// reinstall wipes prefs but must not resurrect removed audios.
  List<String> hiddenFileNames = [];

  /// Full metadata for audios removed from ReelTunes. After a reinstall the
  /// library can offer "Add all" (bring these back) or "Keep them out".
  List<Map<String, dynamic>> removedTracks = [];

  /// SAF folders the user imported files from. Used to reconnect access after
  /// a reinstall, one folder at a time.
  List<SourceFolder> importedFolders = [];

  /// Set by LibrarySync when a restore needs a decision in the UI.
  int restoreRemovedCount = 0;

  /// Source folders whose grant is gone. RootScreen walks this list one by one.
  List<SourceFolder> lostSourceFolders = [];

  /// True while the "add removed audios back?" sheet is waiting to be shown.
  bool restorePromptPending = false;

  /// The user already answered the removed-audios question in this install
  /// (Add all or Keep them out). Persisted so the dialog cannot return on every
  /// launch; a real reinstall wipes prefs, so it is asked again there.
  bool restorePromptSeen = false;

  /// The reconnect-imported-folders sheet was already shown in this install.
  /// It is a reinstall-only prompt: prefs are wiped by an uninstall, so this
  /// starts false exactly once after a reinstall and is never mirrored. After
  /// that the list stays available in Settings → Storage.
  bool reconnectPromptSeen = false;

  void markReconnectPromptSeen() {
    if (reconnectPromptSeen) return;
    reconnectPromptSeen = true;
    _prefs.setBool('reconnectPromptSeen', true);
    notifyListeners();
  }

  void setAudiosFolder({
    required bool linked,
    String uri = '',
    String name = '',
    bool writable = false,
  }) {
    audiosLinked = linked;
    audiosUri = uri;
    audiosName = name;
    audiosWritable = writable;
    notifyListeners();
  }

  // Advanced looping: user's custom loop-count range (persisted; 3-5 default)
  int rangeMin = 3;
  int rangeMax = 5;

  // Loop mode and shuffle, remembered across launches so reopening the app
  // restores exactly what the user was using (smart / custom range / off /
  // infinite, and shuffle on/off). Free users can only have smart or infinite;
  // a stored customRange is silently demoted to smart until Pro returns.
  RtLoop loopMode = RtLoop.smart;
  bool shuffleOn = true;

  // per-feature prefs
  bool confirmDelete = true; // ask before deleting a track
  bool confirmRemove = true; // ask before removing a track from the library
  /// Ask before deleting a playlist. The confirmation card has a "do not show
  /// again" checkbox that flips this off; Settings can turn it back on.
  bool confirmPlaylistDelete = true;
  bool playDuringCalls = false; // keep audio playing when a call comes in
  /// Pause as soon as another app starts playing audio (reels, another music
  /// player, a video). Default ON: two audios at once is the annoying case.
  bool pauseForOtherMedia = true;

  /// Let the OS duck the music while a notification sound or another app's
  /// short clip plays. Only relevant when "Pause when other media plays" is
  /// off; off by default so the volume never dips on a WhatsApp notification.
  bool lowerVolumeForOtherAudio = false;

  /// Whether the player and media notification survive swiping the app out of
  /// recents. Default OFF (strict): swiping kills playback and the notification.
  /// Absolute — whatever the checkbox says is what happens.
  bool surviveRecentsSwipe = false;

  /// Sleep timer is armed. Free users get a fixed 30 minutes; Pro users can
  /// pick from presets or set a custom time.
  bool sleepTimerOn = false;

  /// Sleep timer minutes remaining. 0 = off. Free tier is locked to 30.
  int sleepTimerMinutes = 30;
  SortBy sortBy = SortBy.dateAdded; // All audios: newest first
  bool sortAsc = false; // descending = newest first

  /// Per-playlist sort, keyed by folder id. A playlist without an entry opens
  /// in its own manual order if it has one, otherwise newest first. Keeping
  /// this per playlist is what lets one playlist stay alphabetical while
  /// another stays hand-arranged.
  Map<String, int> playlistSortBy = {};
  Map<String, bool> playlistSortAsc = {};

  /// Per-playlist manual order (folder id -> track ids). This is the snapshot
  /// a date/name sort can never overwrite; selecting Manual restores it.
  /// All audios has no entry: drag order exists only inside playlists.
  Map<String, List<String>> manualOrders = {};

  String? selectedFolderId; // null = All audios

  /// The track the player loaded last. The mini bar uses it on a fresh launch
  /// (the engine has nothing loaded yet), so the bar is never empty even
  /// though playback always starts paused.
  String lastTrackId = '';

  /// Playback position for [lastTrackId], written when the app is backgrounded
  /// so a system kill (memory pressure on a call / another app) does not lose
  /// the listening spot.
  int lastPositionMs = 0;

  /// Playback history, newest first, capped to [maxRecent] and de-duplicated.
  /// This is what Home shows under "Recently played" — [tracks] is library
  /// order, not listening order, so it was showing the newest *imports*.
  List<String> recentTrackIds = [];
  static const int maxRecent = 20;

  // Library search (session state — deliberately not persisted, so
  // relaunching always shows everything).
  String searchQuery = '';

  /// Whether the playlist list/grid under the chip strip is open. Session
  /// state: collapsing is a quick "get it out of the way", not a preference.
  bool playlistsExpanded = true;

  /// The "how it works" bar on the home screen. Hidden for good once the
  /// user opens the guide or closes the bar.
  bool guideBannerDismissed = false;

  /// Rolling history of custom-range loop counts the user actually let play
  /// out. Smart looping samples this, so someone who keeps choosing 6-8 stops
  /// being served 3-5. Capped to recent behavior, not all-time.
  List<int> loopHistory = [];
  static const int maxLoopHistory = 12;

  /// Last few search terms, newest first. Shown under the search field so a
  /// repeat lookup is one tap.
  List<String> recentSearches = [];
  static const int maxRecentSearches = 8;

  /// Files the folder scan had to leave out because the free tier is full.
  /// Drives the "N more files in your folder · Pro to add" row. Never a
  /// deletion: the files stay on disk and in the file manager.
  int folderOverflow = 0;
  void setFolderOverflow(int n) {
    if (folderOverflow == n) return;
    folderOverflow = n;
    notifyListeners();
  }

  /// True when the linked audios folder stopped answering: Android dropped the
  /// persisted SAF grant (reinstall, permission reset, OEM clean-up), so every
  /// stored content:// path is dead until the user re-picks the folder.
  /// Never a deletion — the files are still on the phone.
  bool folderAccessLost = false;
  void setFolderAccessLost(bool v) {
    if (folderAccessLost == v) return;
    folderAccessLost = v;
    notifyListeners();
  }

  late SharedPreferences _prefs;
  File? _libFile;

  Future<void> init() async {
    _prefs = await SharedPreferences.getInstance();
    final docs = await getApplicationDocumentsDirectory();
    _libFile = File('${docs.path}${Platform.pathSeparator}library.json');

    themeMode = AppThemeMode.values[_prefs.getInt('themeMode') ?? 0];
    folderView = ViewMode.values[_prefs.getInt('folderView') ?? 1];
    trackView = ViewMode.values[_prefs.getInt('trackView') ?? 0];
    firstRunDone = _prefs.getBool('firstRunDone') ?? false;
    rangeMin = _prefs.getInt('rangeMin') ?? 3;
    rangeMax = _prefs.getInt('rangeMax') ?? 5;
    if (rangeMin < 1) rangeMin = 1;
    if (rangeMax < rangeMin) rangeMax = rangeMin;
    final savedLoop = _prefs.getInt('loopMode') ?? RtLoop.smart.index;
    final li = savedLoop.clamp(0, RtLoop.values.length - 1);
    loopMode = RtLoop.values[li];
    shuffleOn = _prefs.getBool('shuffleOn') ?? true;
    confirmDelete = _prefs.getBool('confirmDelete') ?? true;
    confirmRemove = _prefs.getBool('confirmRemove') ?? true;
    confirmPlaylistDelete = _prefs.getBool('confirmPlaylistDelete') ?? true;
    playDuringCalls = _prefs.getBool('playDuringCalls') ?? false;
    pauseForOtherMedia = _prefs.getBool('pauseForOtherMedia') ?? true;
    lowerVolumeForOtherAudio =
        _prefs.getBool('lowerVolumeForOtherAudio') ?? false;
    surviveRecentsSwipe = _prefs.getBool('surviveRecentsSwipe') ?? false;
    sleepTimerOn = _prefs.getBool('sleepTimerOn') ?? false;
    sleepTimerMinutes = _prefs.getInt('sleepTimerMinutes') ?? 30;
    if (sleepTimerMinutes < 1) sleepTimerMinutes = 30;
    sortBy = SortBy.values[_prefs.getInt('sortBy') ?? 2];
    sortAsc = _prefs.getBool('sortAsc') ?? false;
    playlistSortBy = _decodeIntMap(_prefs.getString('playlistSortBy'));
    playlistSortAsc = _decodeBoolMap(_prefs.getString('playlistSortAsc'));
    manualOrders = _decodeOrders(_prefs.getString('manualOrders'));
    guideBannerDismissed = _prefs.getBool('guideBannerDismissed') ?? false;
    // Must stay growable: the reinstall restore appends hidden names, and a
    // const [] fallback would throw "Cannot add to an unmodifiable list" and
    // abort the boot before the UI can appear.
    hiddenFileNames = _prefs.getStringList('hiddenFileNames') ?? <String>[];
    importedFolders = _decodeSourceFolders(_prefs.getString('importedFolders'));
    removedTracks = _decodeTrackMaps(_prefs.getString('removedTracks'));
    reconnectPromptSeen = _prefs.getBool('reconnectPromptSeen') ?? false;
    lastTrackId = _prefs.getString('lastTrackId') ?? '';
    lastPositionMs = _prefs.getInt('lastPositionMs') ?? 0;
    recentTrackIds = _prefs.getStringList('recentTrackIds') ?? <String>[];
    // Upgrading from a build that only kept lastTrackId: seed the history with
    // it so Home is not empty until the next track change.
    if (recentTrackIds.isEmpty && lastTrackId.isNotEmpty) {
      recentTrackIds = [lastTrackId];
    }
    loopHistory = (_prefs.getStringList('loopHistory') ?? const <String>[])
        .map(int.tryParse)
        .whereType<int>()
        .toList();
    recentSearches = _prefs.getStringList('recentSearches') ?? <String>[];

    if (_libFile!.existsSync()) {
      try {
        final data =
            jsonDecode(_libFile!.readAsStringSync()) as Map<String, dynamic>;
        folders
          ..clear()
          ..addAll(
            (data['folders'] as List? ?? []).map(
              (m) => Folder.fromMap(m as Map<String, dynamic>),
            ),
          );
        tracks
          ..clear()
          ..addAll(
            (data['tracks'] as List? ?? []).map(
              (m) => Track.fromMap(m as Map<String, dynamic>),
            ),
          );
        if (importedFolders.isEmpty && data['importedFolders'] is List) {
          importedFolders = [
            for (final m in data['importedFolders'] as List)
              if (m is Map) SourceFolder.fromMap(Map<String, dynamic>.from(m)),
          ];
        }
        if (removedTracks.isEmpty && data['removedTracks'] is List) {
          removedTracks = [
            for (final m in data['removedTracks'] as List)
              if (m is Map) Map<String, dynamic>.from(m),
          ];
        }
      } catch (_) {
        /* start empty rather than crash */
      }
    }
    notifyListeners();
  }

  Future<void> save() async {
    final data = {
      'folders': folders.map((f) => f.toMap()).toList(),
      'tracks': tracks.map((t) => t.toMap()).toList(),
      'importedFolders': importedFolders.map((f) => f.toMap()).toList(),
      'removedTracks': removedTracks,
    };
    _prefs.setInt('themeMode', themeMode.index);
    _prefs.setInt('folderView', folderView.index);
    _prefs.setInt('trackView', trackView.index);
    _prefs.setBool('firstRunDone', firstRunDone);
    _prefs.setInt('rangeMin', rangeMin);
    _prefs.setInt('rangeMax', rangeMax);
    _prefs.setInt('loopMode', loopMode.index);
    _prefs.setBool('shuffleOn', shuffleOn);
    _prefs.setBool('confirmDelete', confirmDelete);
    _prefs.setBool('confirmRemove', confirmRemove);
    _prefs.setBool('confirmPlaylistDelete', confirmPlaylistDelete);
    _prefs.setBool('playDuringCalls', playDuringCalls);
    _prefs.setBool('pauseForOtherMedia', pauseForOtherMedia);
    _prefs.setBool('lowerVolumeForOtherAudio', lowerVolumeForOtherAudio);
    _prefs.setBool('surviveRecentsSwipe', surviveRecentsSwipe);
    _prefs.setInt('sortBy', sortBy.index);
    _prefs.setBool('sortAsc', sortAsc);
    _prefs.setString('playlistSortBy', jsonEncode(playlistSortBy));
    _prefs.setString('playlistSortAsc', jsonEncode(playlistSortAsc));
    _prefs.setString('manualOrders', jsonEncode(manualOrders));
    _prefs.setStringList('recentSearches', recentSearches);
    _prefs.setBool('guideBannerDismissed', guideBannerDismissed);
    _prefs.setStringList('hiddenFileNames', hiddenFileNames);
    _prefs.setBool('reconnectPromptSeen', reconnectPromptSeen);
    _prefs.setString(
      'importedFolders',
      jsonEncode(importedFolders.map((f) => f.toMap()).toList()),
    );
    _prefs.setString('removedTracks', jsonEncode(removedTracks));
    _prefs.setString('lastTrackId', lastTrackId);
    _prefs.setInt('lastPositionMs', lastPositionMs);
    _prefs.setStringList('recentTrackIds', recentTrackIds);
    _prefs.setStringList('loopHistory', [for (final n in loopHistory) '$n']);
    try {
      await _libFile!.writeAsString(jsonEncode(data), flush: true);
    } catch (_) {
      /* preview: ignore write errors */
    }
    // Mirror into the audios folder so a reinstall can restore playlists.
    final hook = onLibrarySaved;
    if (hook != null) {
      try {
        await hook();
      } catch (_) {
        /* the folder may be unlinked or read-only */
      }
    }
  }

  void _persist() {
    save();
    notifyListeners();
  }

  // SharedPreferences has no map type; the per-playlist state travels as JSON.
  static Map<String, int> _decodeIntMap(String? raw) {
    if (raw == null || raw.isEmpty) return {};
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return {};
      return {
        for (final entry in decoded.entries)
          if (entry.key is String && entry.value is num)
            entry.key as String: (entry.value as num).toInt(),
      };
    } catch (_) {
      return {};
    }
  }

  static Map<String, bool> _decodeBoolMap(String? raw) {
    if (raw == null || raw.isEmpty) return {};
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return {};
      return {
        for (final entry in decoded.entries)
          if (entry.key is String && entry.value is bool)
            entry.key as String: entry.value as bool,
      };
    } catch (_) {
      return {};
    }
  }

  static Map<String, List<String>> _decodeOrders(String? raw) {
    if (raw == null || raw.isEmpty) return {};
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return {};
      return {
        for (final entry in decoded.entries)
          if (entry.key is String && entry.value is List)
            entry.key as String: [
              for (final id in entry.value as List)
                if (id is String) id,
            ],
      };
    } catch (_) {
      return {};
    }
  }

  static List<SourceFolder> _decodeSourceFolders(String? raw) {
    if (raw == null || raw.isEmpty) return [];
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List) return [];
      return [
        for (final entry in decoded)
          if (entry is Map)
            SourceFolder.fromMap(Map<String, dynamic>.from(entry)),
      ];
    } catch (_) {
      return [];
    }
  }

  static List<Map<String, dynamic>> _decodeTrackMaps(String? raw) {
    if (raw == null || raw.isEmpty) return [];
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List) return [];
      return [
        for (final entry in decoded)
          if (entry is Map) Map<String, dynamic>.from(entry),
      ];
    } catch (_) {
      return [];
    }
  }

  // ---- mutations ----
  void addFolder(String name, String emoji) {
    folders.add(
      Folder(
        id: 'f${DateTime.now().millisecondsSinceEpoch}',
        name: name,
        emoji: emoji.isEmpty ? '📁' : emoji,
      ),
    );
    _persist();
  }

  void deleteFolder(String id) {
    folders.removeWhere((f) => f.id == id);
    if (selectedFolderId == id) selectedFolderId = null;
    playlistSortBy.remove(id);
    playlistSortAsc.remove(id);
    manualOrders.remove(id);
    for (final t in tracks) {
      t.folderIds.remove(id);
    }
    _persist();
  }

  /// Undo for a playlist delete: puts the playlist back and re-links the
  /// audios it held.
  void restoreFolder(Folder folder, List<String> trackIds) {
    if (!folders.any((f) => f.id == folder.id)) folders.add(folder);
    for (final t in tracks) {
      if (trackIds.contains(t.id) && !t.folderIds.contains(folder.id)) {
        t.folderIds.add(folder.id);
      }
    }
    _persist();
  }

  void renameFolder(String id, String name) {
    final f = folderById(id);
    if (f == null || name.isEmpty || f.name == name) return;
    f.name = name;
    _persist();
  }

  void addTrack(Track t) {
    // Adding something explicitly always wins over an earlier "remove from
    // ReelTunes", otherwise the folder scan would keep suppressing it.
    if (t.fileName.isNotEmpty) {
      hiddenFileNames.removeWhere((n) => n == t.fileName);
      removedTracks.removeWhere(
        (m) =>
            (m['fileName']?.toString() ?? '').toLowerCase() ==
            t.fileName.toLowerCase(),
      );
    }
    tracks.add(t);
    _persist();
  }

  /// Re-adds a track at its old position (undo). Falls back to appending when
  /// the old index no longer exists.
  void insertTrack(Track t, int index) {
    // A folder scan may have re-added the same file while the undo bar was up.
    if (t.fileName.isNotEmpty && tracks.any((x) => x.fileName == t.fileName)) {
      return;
    }
    if (t.fileName.isNotEmpty) {
      hiddenFileNames.removeWhere((n) => n == t.fileName);
      removedTracks.removeWhere(
        (m) =>
            (m['fileName']?.toString() ?? '').toLowerCase() ==
            t.fileName.toLowerCase(),
      );
    }
    final at = index.clamp(0, tracks.length);
    tracks.insert(at, t);
    _persist();
  }

  /// "Remove from ReelTunes" (file stays in the audios folder). Remembering the
  /// file name stops the next folder scan from re-adding it, and the full
  /// metadata lets a reinstall offer to bring it back.
  void removeTrackKeepFile(String id) {
    final t = trackById(id);
    if (t == null) return;
    if (t.fileName.isNotEmpty && !hiddenFileNames.contains(t.fileName)) {
      hiddenFileNames.add(t.fileName);
    }
    if (t.fileName.isNotEmpty &&
        !removedTracks.any(
          (m) =>
              (m['fileName']?.toString() ?? '').toLowerCase() ==
              t.fileName.toLowerCase(),
        )) {
      removedTracks.add(t.toMap());
    }
    removeTrack(id);
  }

  /// Forgets a removed-file record (the user deleted the file for good or
  /// added it back).
  void forgetRemoved(String fileName) {
    final key = fileName.toLowerCase();
    hiddenFileNames.removeWhere((n) => n.toLowerCase() == key);
    removedTracks.removeWhere(
      (m) => (m['fileName']?.toString() ?? '').toLowerCase() == key,
    );
  }

  void addImportedFolder(String uri, String name) {
    if (uri.isEmpty || !isUsableTreeUri(uri)) return;
    final i = importedFolders.indexWhere((f) => f.uri == uri);
    if (i >= 0) {
      // Older records only kept a generic label. A real folder name from the
      // picker replaces it, so the reconnect list never says "Imported files".
      final current = importedFolders[i];
      final clean = name.trim();
      if (clean.isNotEmpty &&
          clean != current.name &&
          (current.name.trim().isEmpty ||
              current.name == 'Imported files' ||
              current.name == 'Folder')) {
        current.name = clean;
        _persist();
      }
      return;
    }
    importedFolders.add(SourceFolder(uri: uri, name: name));
    _persist();
  }

  void replaceImportedFolder(String oldUri, String newUri, String name) {
    final i = importedFolders.indexWhere((f) => f.uri == oldUri);
    if (i < 0) {
      addImportedFolder(newUri, name);
      return;
    }
    importedFolders[i] = SourceFolder(uri: newUri, name: name);
    _persist();
  }

  void setLostSourceFolders(List<SourceFolder> folders) {
    lostSourceFolders = folders;
    notifyListeners();
  }

  void clearRestorePrompt() {
    restorePromptPending = false;
    restoreRemovedCount = 0;
    notifyListeners();
  }

  void updateTrackDuration(String id, int ms) {
    final t = trackById(id);
    if (t != null && t.durationMs == 0) {
      t.durationMs = ms;
      _persist();
    }
  }

  void removeTrack(String id) {
    tracks.removeWhere((t) => t.id == id);
    if (lastTrackId == id) {
      lastTrackId = '';
      lastPositionMs = 0;
      _prefs.setString('lastTrackId', '');
      _prefs.setInt('lastPositionMs', 0);
    }
    if (recentTrackIds.remove(id)) {
      _prefs.setStringList('recentTrackIds', recentTrackIds);
    }
    _persist();
  }

  /// Records what the player has loaded so the mini bar can show it again after
  /// a relaunch. Plain pref write (no library save/mirror) - this fires on every
  /// track change.
  void setLastPlayedId(String id) {
    final recentChanged = recentTrackIds.isEmpty || recentTrackIds.first != id;
    if (recentChanged) {
      recentTrackIds.remove(id);
      recentTrackIds.insert(0, id);
      if (recentTrackIds.length > maxRecent) {
        recentTrackIds.removeRange(maxRecent, recentTrackIds.length);
      }
      _prefs.setStringList('recentTrackIds', recentTrackIds);
    }
    if (lastTrackId != id) {
      lastPositionMs = 0;
      _prefs.setInt('lastPositionMs', 0);
    }
    if (lastTrackId == id && !recentChanged) return;
    lastTrackId = id;
    _prefs.setString('lastTrackId', id);
    notifyListeners();
  }

  /// Position bookmark written when the app goes to the background. No
  /// listeners: this fires from a position tick, not a UI change.
  void setLastPosition(int ms) {
    final next = ms < 0 ? 0 : ms;
    if (lastPositionMs == next) return;
    lastPositionMs = next;
    _prefs.setInt('lastPositionMs', next);
  }

  /// Listening history as real tracks, newest first. Ids that no longer exist
  /// (removed audio) are skipped instead of leaving holes.
  List<Track> get recentTracks {
    final out = <Track>[];
    for (final id in recentTrackIds) {
      final t = trackById(id);
      if (t != null) out.add(t);
    }
    return out;
  }

  void renameTrack(String id, String title) {
    final t = trackById(id);
    if (t != null) {
      t.title = title;
      _persist();
    }
  }

  void setTrackFolders(String id, List<String> ids) {
    final t = trackById(id);
    if (t != null) {
      t.folderIds
        ..clear()
        ..addAll(ids);
      _persist();
    }
  }

  // Loop/shuffle must go through _mutateSetting: assigning the fields directly
  // never reaches SharedPreferences until some unrelated save() happens, so a
  // recents swipe right after changing the loop mode lost the choice.
  void setLoopMode(RtLoop m) => _mutateSetting(() => loopMode = m);
  void setShuffleOn(bool v) => _mutateSetting(() => shuffleOn = v);

  void setThemeMode(AppThemeMode m) => _mutateSetting(() => themeMode = m);
  void setFolderView(ViewMode v) => _mutateSetting(() => folderView = v);
  void setTrackView(ViewMode v) => _mutateSetting(() => trackView = v);

  void setConfirmDelete(bool v) => _mutateSetting(() => confirmDelete = v);
  void setConfirmRemove(bool v) => _mutateSetting(() => confirmRemove = v);
  void setConfirmPlaylistDelete(bool v) =>
      _mutateSetting(() => confirmPlaylistDelete = v);
  void setPlayDuringCalls(bool v) => _mutateSetting(() => playDuringCalls = v);
  void setPauseForOtherMedia(bool v) =>
      _mutateSetting(() => pauseForOtherMedia = v);
  void setLowerVolumeForOtherAudio(bool v) =>
      _mutateSetting(() => lowerVolumeForOtherAudio = v);
  void setSurviveRecentsSwipe(bool v) =>
      _mutateSetting(() => surviveRecentsSwipe = v);
  void setSleepTimerOn(bool v) => _mutateSetting(() => sleepTimerOn = v);
  void setSleepTimerMinutes(int v) =>
      _mutateSetting(() => sleepTimerMinutes = v.clamp(1, 999));

  /// Picks a sort for the current view. All audios keeps its own date/name
  /// choice; a playlist remembers the choice for that playlist only.
  void setSortBy(SortBy s) {
    final id = selectedFolderId;
    if (id == null) {
      // Drag order is a playlist concept; All audios never offers Manual.
      if (s == SortBy.manual) return;
      _mutateSetting(() => sortBy = s);
      return;
    }
    _mutateSetting(() {
      if (s == SortBy.manual) {
        // First time Manual is picked for this playlist: adopt what is on
        // screen for that playlist now, ignoring any search or date filter so
        // the snapshot covers every track in it. Picking Manual again
        // restores, never re-seeds, the saved order.
        manualOrders.putIfAbsent(
          id,
          () => [for (final t in _folderTracksInSort(id)) t.id],
        );
      }
      playlistSortBy[id] = s.index;
    });
  }

  void setSortAsc(bool v) {
    final id = selectedFolderId;
    if (id == null) {
      _mutateSetting(() => sortAsc = v);
      return;
    }
    _mutateSetting(() => playlistSortAsc[id] = v);
  }

  /// The sort actually applied to the visible list. All audios can never be
  /// Manual. A playlist opens in its saved hand order when it has one, and in
  /// newest-first until the user drags something for the first time.
  SortBy get activeSortBy {
    final id = selectedFolderId;
    if (id == null) {
      return sortBy == SortBy.manual ? SortBy.dateAdded : sortBy;
    }
    final saved = playlistSortBy[id];
    if (saved != null) {
      final by = SortBy.values[saved.clamp(0, SortBy.values.length - 1)];
      if (by != SortBy.manual) return by;
      return hasManualOrder(id) ? SortBy.manual : SortBy.dateAdded;
    }
    return hasManualOrder(id) ? SortBy.manual : SortBy.dateAdded;
  }

  bool get activeSortAsc {
    final id = selectedFolderId;
    if (id == null) return sortAsc;
    return playlistSortAsc[id] ?? false;
  }

  bool hasManualOrder(String folderId) =>
      (manualOrders[folderId] ?? const <String>[]).isNotEmpty;

  /// Every track in a playlist, in the order that playlist would show them
  /// right now by date/name, ignoring search and the date filter. Seeds a
  /// first Manual order without leaving gaps for filtered-out tracks.
  List<Track> _folderTracksInSort(String folderId) {
    final list = tracks.where((t) => t.folderIds.contains(folderId)).toList();
    final order = {for (var i = 0; i < list.length; i++) list[i].id: i};
    final by = activeSortBy;
    if (by == SortBy.name) {
      list.sort((a, b) {
        var c = a.title.toLowerCase().compareTo(b.title.toLowerCase());
        if (c == 0) c = order[a.id]!.compareTo(order[b.id]!);
        return activeSortAsc ? c : -c;
      });
    } else {
      list.sort((a, b) {
        var c = a.addedAtMs.compareTo(b.addedAtMs);
        if (c == 0) c = order[a.id]!.compareTo(order[b.id]!);
        return activeSortAsc ? c : -c;
      });
    }
    return list;
  }

  /// Dragging is only allowed inside a playlist whose saved order is what you
  /// see. Date/name sorts are read-only so they can never overwrite it.
  bool get canRearrangeTracks =>
      selectedFolderId != null && activeSortBy == SortBy.manual;

  /// Sets both ends in one go (a min above the old max must not get clamped
  /// away before the new max lands).
  void setRange(int min, int max) => _mutateSetting(() {
        rangeMin = min.clamp(1, 999);
        rangeMax = max.clamp(1, 999);
        if (rangeMax < rangeMin) rangeMax = rangeMin;
      });

  /// Remembers a loop session the user actually listened through. Only full
  /// custom-range completions are recorded — a skip is not a preference.
  void recordLoopCount(int count) {
    if (count < 1 || count > 99) return;
    loopHistory.add(count);
    while (loopHistory.length > maxLoopHistory) {
      loopHistory.removeAt(0);
    }
    _prefs.setStringList('loopHistory', [for (final n in loopHistory) '$n']);
  }

  /// One of the user's recent custom-range counts, or null when Smart has no
  /// signal yet (it then falls back to the 3-5 style range).
  int? learnedLoopCount() {
    if (loopHistory.isEmpty) return null;
    return loopHistory[Random().nextInt(loopHistory.length)].clamp(1, 99);
  }

  void completeFirstRun() {
    firstRunDone = true;
    _persist();
  }

  void _mutateSetting(VoidCallback f) {
    f();
    _persist();
  }

  // ---- queries ----
  void selectFolder(String? id) {
    selectedFolderId = id;
    notifyListeners();
  }

  void setSearchQuery(String q) {
    if (searchQuery == q) return;
    searchQuery = q;
    notifyListeners();
  }

  void togglePlaylists() {
    playlistsExpanded = !playlistsExpanded;
    notifyListeners();
  }

  /// Used by Home's "See all" on the playlists row: the Library tab must show
  /// the playlists section, even if the user had collapsed it earlier.
  void setPlaylistsExpanded(bool v) {
    if (playlistsExpanded == v) return;
    playlistsExpanded = v;
    notifyListeners();
  }

  void dismissGuideBanner() {
    if (guideBannerDismissed) return;
    guideBannerDismissed = true;
    _persist();
  }

  /// Remembers a search term (newest first, de-duplicated, capped).
  void addRecentSearch(String q) {
    final term = q.trim();
    if (term.length < 2) return;
    recentSearches.removeWhere((e) => e.toLowerCase() == term.toLowerCase());
    recentSearches.insert(0, term);
    while (recentSearches.length > maxRecentSearches) {
      recentSearches.removeLast();
    }
    _mutateSetting(() {});
  }

  void clearRecentSearches() {
    if (recentSearches.isEmpty) return;
    recentSearches = [];
    _mutateSetting(() {});
  }

  // ---- grid rearrange mode (menu-invoked; never persisted) ----
  bool arrangingFolders = false;
  bool arrangingTracks = false;
  bool get anyArranging => arrangingFolders || arrangingTracks;
  void startArranging({required bool folders}) {
    if (!folders && !canRearrangeTracks) return;
    arrangingFolders = folders;
    arrangingTracks = !folders;
    notifyListeners();
  }

  void stopArranging() {
    arrangingFolders = false;
    arrangingTracks = false;
    notifyListeners();
  }

  void refresh() {
    notifyListeners();
  }

  /// Ids a Free plan is allowed to see: the newest [Entitlements.maxTracks]
  /// audios. Returns null when there is no cap (Pro, or the library fits).
  ///
  /// The extra files are neither deleted nor removed from `tracks` — they stay
  /// on the phone and reappear the moment the user upgrades or buys slots.
  Set<String>? _freeCapIds() {
    final max = Entitlements.I.maxTracks;
    if (Entitlements.I.isPro || tracks.length <= max) return null;
    final indexes = List<int>.generate(tracks.length, (i) => i);
    indexes.sort((a, b) {
      // Newest first. A later position in store order wins ties, which is the
      // order imports append in (`_persist` preserves it).
      final c = tracks[b].addedAtMs.compareTo(tracks[a].addedAtMs);
      return c != 0 ? c : b.compareTo(a);
    });
    return {for (final i in indexes.take(max)) tracks[i].id};
  }

  /// How many audios exist but are hidden by the Free cap (0 when Pro/under).
  int get hiddenByFreeCap {
    final max = Entitlements.I.maxTracks;
    if (Entitlements.I.isPro || tracks.length <= max) return 0;
    return tracks.length - max;
  }

  /// Folder IDs a Free plan is allowed to see: the newest
  /// [Entitlements.maxPlaylists] folders. Returns null when there is no cap.
  ///
  /// Extra playlists are neither deleted nor removed from `folders` — they
  /// stay on the phone and reappear when the user upgrades or buys slots.
  Set<String>? _freeCapFolderIds() {
    final max = Entitlements.I.maxPlaylists;
    if (Entitlements.I.isPro || folders.length <= max) return null;
    final indexes = List<int>.generate(folders.length, (i) => i);
    indexes.sort((a, b) {
      // Newest first by position in store order (folders append in order).
      return b.compareTo(a);
    });
    return {for (final i in indexes.take(max)) folders[i].id};
  }

  /// Folders a Free plan is allowed to see: newest [maxPlaylists] only.
  /// Extra folders stay in `folders` but are hidden from the UI.
  List<Folder> get visibleFolders {
    final capIds = _freeCapFolderIds();
    if (capIds == null) return List<Folder>.of(folders);
    return folders.where((f) => capIds.contains(f.id)).toList();
  }

  /// Tracks matching the current folder + name search, in store order. One
  /// place so the count, list, grid and play queue agree.
  List<Track> _baseVisible() {
    final sel = selectedFolderId;
    final q = searchQuery.trim().toLowerCase();
    final capIds = _freeCapIds();
    return tracks.where((t) {
      if (capIds != null && !capIds.contains(t.id)) return false;
      if (sel != null && !t.folderIds.contains(sel)) return false;
      if (q.isNotEmpty && !t.title.toLowerCase().contains(q)) return false;
      return true;
    }).toList();
  }

  Iterable<Track> get visibleTracks => _baseVisible();

  /// visibleTracks in display order. Manual = the playlist's saved order,
  /// name/date = the active asc/desc choice. A sorted view never edits the
  /// snapshot, so switching back to Manual restores the drag order exactly.
  List<Track> get visibleTracksSorted {
    final list = _baseVisible();
    final by = activeSortBy;
    final asc = activeSortAsc;
    final order = {for (var i = 0; i < list.length; i++) list[i].id: i};
    if (by == SortBy.manual) {
      final saved = manualOrders[selectedFolderId] ?? const <String>[];
      final rank = {for (var i = 0; i < saved.length; i++) saved[i]: i};
      list.sort((a, b) {
        final ra = rank[a.id], rb = rank[b.id];
        if (ra != null && rb != null) return ra.compareTo(rb);
        if (ra != null) return -1; // snapshot entries come first
        if (rb != null) return 1;
        // Tracks added after the last drag keep their store order, at the end.
        return order[a.id]!.compareTo(order[b.id]!);
      });
    } else if (by == SortBy.name) {
      list.sort((a, b) {
        var c = a.title.toLowerCase().compareTo(b.title.toLowerCase());
        if (c == 0) c = order[a.id]!.compareTo(order[b.id]!);
        return asc ? c : -c;
      });
    } else if (by == SortBy.dateAdded) {
      list.sort((a, b) {
        var c = a.addedAtMs.compareTo(b.addedAtMs);
        if (c == 0) c = order[a.id]!.compareTo(order[b.id]!);
        return asc ? c : -c;
      });
    }
    return list;
  }

  /// Every track id in a playlist's manual order: the snapshot first, then
  /// anything the snapshot has never seen (new imports, restored libraries).
  List<String> _manualSequence(String folderId) {
    final seen = <String>{};
    final seq = <String>[];
    for (final id in manualOrders[folderId] ?? const <String>[]) {
      if (seen.add(id) && trackById(id) != null) seq.add(id);
    }
    for (final t in tracks) {
      if (seen.add(t.id)) seq.add(t.id);
    }
    return seq;
  }

  /// Drag-reorder inside the currently visible playlist slice (folder +
  /// search + date filter). Only that playlist's snapshot changes; `tracks`
  /// keeps its storage order, so a later date/name sort is untouched.
  ///
  /// Ignored unless Manual is the active sort: dragging a date-sorted list
  /// used to overwrite the user's saved arrangement.
  void reorderVisibleTracks(int oldIndex, int newIndex) {
    final folderId = selectedFolderId;
    if (folderId == null || activeSortBy != SortBy.manual) return;
    final visible = visibleTracksSorted;
    if (oldIndex < 0 || oldIndex >= visible.length) return;
    newIndex = (newIndex > oldIndex ? newIndex - 1 : newIndex).clamp(
      0,
      visible.length,
    );
    final moved = visible.removeAt(oldIndex);
    visible.insert(newIndex, moved);

    final ids = {for (final t in visible) t.id};
    var vi = 0;
    manualOrders[folderId] = [
      for (final id in _manualSequence(folderId))
        if (ids.contains(id)) visible[vi++].id else id,
    ];
    _persist();
  }

  /// Drag-reorder of the folders strip/grid/list (manual at all times).
  void reorderFolders(int oldIndex, int newIndex) {
    if (oldIndex < 0 || oldIndex >= folders.length) return;
    newIndex = (newIndex > oldIndex ? newIndex - 1 : newIndex).clamp(
      0,
      folders.length,
    );
    final f = folders.removeAt(oldIndex);
    folders.insert(newIndex, f);
    _persist();
  }

  Folder? folderById(String id) => folders.where((f) => f.id == id).firstOrNull;

  Track? trackById(String id) => tracks.where((t) => t.id == id).firstOrNull;

  /// Existing track saved from the same link, ignoring tracking parameters.
  Track? trackBySourceUrl(String url) {
    final key = canonicalLink(url);
    for (final t in tracks) {
      if (t.sourceUrl.isNotEmpty && canonicalLink(t.sourceUrl) == key) return t;
    }
    return null;
  }

  /// Existing track for an imported file, matched by name the same way the
  /// folder scan and the mirror do.
  Track? trackByFileName(String fileName) {
    final key = fileName.toLowerCase();
    for (final t in tracks) {
      if (t.fileName.toLowerCase() == key) return t;
    }
    return null;
  }

  /// A title no existing track already uses.
  ///
  /// Reels often arrive with the same auto-title ("Video from Instagram"), and
  /// two rows with the same name are impossible to tell apart — both in the
  /// library and inside a playlist. The second one becomes "… (2)", the third
  /// "… (3)", and so on.
  String uniqueTitle(String raw) {
    final base = raw.trim().isEmpty ? 'Audio' : raw.trim();
    final used = {for (final t in tracks) t.title.trim().toLowerCase()};
    if (!used.contains(base.toLowerCase())) return base;
    // "Video from X (2)" + another "Video from X (2)" should become
    // "Video from X (3)", not "Video from X (2) (2)".
    final trailing = RegExp(r'^(.*?) \((\d+)\)$').firstMatch(base);
    final stem = trailing?.group(1) ?? base;
    var n = trailing == null ? 2 : (int.tryParse(trailing.group(2)!) ?? 1) + 1;
    while (used.contains('$stem ($n)'.toLowerCase())) {
      n++;
    }
    return '$stem ($n)';
  }
}

String mmss(int ms) {
  final d = Duration(milliseconds: ms);
  return '${d.inMinutes}:${(d.inSeconds % 60).toString().padLeft(2, '0')}';
}

int randomLoopCount([int? min, int? max]) {
  final lo = min ?? AppStore.I.rangeMin;
  final hi = max ?? AppStore.I.rangeMax;
  final safeMin = lo.clamp(1, 999);
  final safeMax = hi.clamp(safeMin, 999);
  return safeMin + Random().nextInt(safeMax - safeMin + 1);
}

/// The fallback wrapper around Cobalt, hosted on Vercel free plan.
/// Fill in your deployed domain; used by the extraction-failure sheet.
const fallbackWebsiteUrl = 'https://YOUR-VERCEL-DOMAIN.vercel.app/reel?url=';

/// building it needs external storage grants we only get with a real pick
/// or MediaStore write; the flag plus string is still persisted now.
const defaultSaveFolderName = 'ReelTune Audios';
