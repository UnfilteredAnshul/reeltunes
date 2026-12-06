// Keeps the on-phone audios folder and the library in step.
//
// Three jobs:
//   1. Scan the linked folder so files dropped in by a file manager appear in
//      the app, and files removed outside the app disappear from it.
//   2. Mirror playlists + titles into `.reeltunes-library.json` inside that
//      folder, so nothing is lost on uninstall.
//   3. After a reinstall, rebuild the library from that mirror as soon as the
//      folder is linked again.

import 'dart:async';
import 'dart:convert';

import 'entitlements.dart';
import 'folder_access.dart';
import 'models.dart';

class LibrarySync {
  static LinkedFolder folder = const LinkedFolder(linked: false);

  static Timer? _mirrorTimer;

  /// Called once at startup: load the grant, restore if needed, scan.
  static Future<void> init() async {
    folder = await FolderAccess.state();
    _applyToStore();
    // Before anything is picked, make sure Downloads/ReelTune Audios exists so
    // the first "Use default folder" tap lands inside it. No permission is
    // needed on Android 10+ (MediaStore); an older phone falls back to the
    // picker, which creates it through SAF.
    if (!folder.linked) {
      await FolderAccess.ensureDefault();
    }
    AppStore.I.onLibrarySaved = () async => _scheduleMirror();
    await restoreIfEmpty();
    await sync();
    await checkSourceFolders();
  }

  static Future<void> refreshState() async {
    folder = await FolderAccess.state();
    _applyToStore();
  }

  /// Returns true when the folder grant is alive and writes will work.
  /// Returns false (and sets folderAccessLost) when the grant is gone or the
  /// folder was never linked. Call before any save/extract operation.
  static Future<bool> ensureFolderAccess() async {
    folder = await FolderAccess.state();
    _applyToStore();
    if (!folder.linked) {
      AppStore.I.setFolderAccessLost(true);
      return false;
    }
    final alive = await FolderAccess.probe();
    if (!alive) {
      AppStore.I.setFolderAccessLost(true);
      return false;
    }
    AppStore.I.setFolderAccessLost(false);
    return true;
  }

  /// Opens the folder picker. Returns the folder, or null if the user backed
  /// out. On success the mirror is restored (first install after a reinstall)
  /// and the folder is scanned.
  static Future<LinkedFolder?> link({bool preferDefault = false}) async {
    final picked = await FolderAccess.link(preferDefault: preferDefault);
    if (picked == null || !picked.linked) return null;
    folder = picked;
    _applyToStore();
    await restoreIfEmpty();
    await sync();
    await mirror();
    await checkSourceFolders();
    return picked;
  }

  static Future<void> unlink() async {
    await FolderAccess.unlink();
    folder = const LinkedFolder(linked: false);
    _applyToStore();
  }

  /// Opens the folder picker inside Downloads/ReelTune Audios so the user can
  /// re-grant access after the SAF grant has been revoked (Android 16+,
  /// permission resets, OEM clean-up).
  static Future<LinkedFolder?> reLinkFolder() async {
    final picked = await FolderAccess.link(preferDefault: true);
    if (picked == null || !picked.linked) return null;
    folder = picked;
    _applyToStore();
    await restoreIfEmpty();
    await sync();
    await mirror();
    await checkSourceFolders();
    return picked;
  }

  static void _applyToStore() {
    AppStore.I.setAudiosFolder(
      linked: folder.linked,
      uri: folder.uri ?? '',
      name: folder.name ?? '',
      writable: folder.writable,
    );
  }

  // ---- scanning ----------------------------------------------------------

  /// Merges the folder into the library. Returns how many tracks were added.
  static Future<int> sync() async {
    if (!folder.linked) {
      AppStore.I.setFolderAccessLost(false);
      return 0;
    }
    final files = await FolderAccess.scan();
    if (files.isEmpty) {
      // "Linked" only means we still have the tree URI saved. If the grant is
      // gone, every read fails and the scan comes back empty — the library
      // then looks fine while every content:// path is dead. Probe tells that
      // apart from an genuinely empty folder so the UI can offer a re-link
      // instead of letting playback fail with "Source error".
      final hasContentUris = AppStore.I.tracks.any(
        (t) => t.path.startsWith('content://'),
      );
      final lost = hasContentUris && !await FolderAccess.probe();
      AppStore.I.setFolderAccessLost(lost);
      AppStore.I.setFolderOverflow(0);
      return 0;
    }
    AppStore.I.setFolderAccessLost(false);

    final store = AppStore.I;
    final entitlements = Entitlements.I;
    final byName = <String, Track>{
      for (final t in store.tracks)
        if (t.fileName.isNotEmpty) t.fileName: t,
    };
    final scanned = <String>{};
    var added = 0;
    var blocked = 0;
    var changed = false;

    for (final f in files) {
      if (f.name.isEmpty) continue;
      // "Removed from ReelTunes" keeps the file but not the entry.
      if (store.hiddenFileNames.contains(f.name)) continue;
      scanned.add(f.name);
      final existing = byName[f.name];
      if (existing != null) {
        if (existing.path != f.uri) {
          existing.path = f.uri;
          changed = true;
        }
        continue;
      }
      // Older entries predate `fileName`; match them by title instead of
      // adding a second copy of the same file.
      final legacy = store.tracks
          .where((t) => t.fileName.isEmpty && t.title == _titleOf(f.name))
          .firstOrNull;
      if (legacy != null) {
        legacy.fileName = f.name;
        legacy.path = f.uri;
        byName[f.name] = legacy;
        changed = true;
        continue;
      }
      // Free tier: the folder may hold more files than the library allows.
      // Extra files are counted, never imported, never touched on disk.
      if (store.tracks.length >= entitlements.maxTracks) {
        blocked++;
        continue;
      }
      final playlist = _playlistIdFor(f.relative);
      store.tracks.add(
        Track(
          id: 't${DateTime.now().microsecondsSinceEpoch}${added.toString().padLeft(3, '0')}',
          title: _titleOf(f.name),
          source: _sourceOf(f.name),
          path: f.uri,
          fileName: f.name,
          sourceTree: '',
          // A folder drop counts as "added now": that is the moment it appeared
          // in ReelTunes, and it keeps date order honest across imports.
          addedAtMs: DateTime.now().millisecondsSinceEpoch + added,
          folderIds: playlist == null ? const [] : [playlist],
        ),
      );
      added++;
    }

    // Anything that came from this folder and is no longer on disk was
    // deleted (or renamed) outside the app.
    final prefix = folder.uri ?? '';
    final before = store.tracks.length;
    if (prefix.isNotEmpty) {
      store.tracks.removeWhere(
        (t) =>
            t.path.startsWith(prefix) &&
            t.fileName.isNotEmpty &&
            !scanned.contains(t.fileName),
      );
    }
    final removed = before - store.tracks.length;
    store.setFolderOverflow(blocked);

    if (added > 0 || removed > 0 || changed) {
      await store.save();
      store.refresh();
    }
    return added;
  }

  static String? _playlistIdFor(String relative) {
    if (relative.isEmpty) return null;
    for (final f in AppStore.I.folders) {
      if (f.name.toLowerCase() == relative.toLowerCase()) return f.id;
    }
    return null;
  }

  // ---- mirror ------------------------------------------------------------

  static void _scheduleMirror() {
    if (!folder.linked) return;
    _mirrorTimer?.cancel();
    _mirrorTimer = Timer(const Duration(milliseconds: 700), () => mirror());
  }

  /// Writes a portable snapshot (names + playlists, no device URIs) into the
  /// audios folder itself.
  static Future<void> mirror() async {
    if (!folder.linked) return;
    final store = AppStore.I;
    final prefix = folder.uri ?? '';
    final payload = {
      'v': 2,
      // Survives uninstall with the folder, so a reinstall cannot restart the
      // 7-day trial (docs/free-vs-pro.md §7).
      'trialStartMs': Entitlements.I.trialStartedAt?.millisecondsSinceEpoch,
      // "Continue free" also travels: the trial stays forfeited after a
      // reinstall rather than being offered again.
      'trialDeclined': Entitlements.I.trialDeclined,
      // Pro time from a redeemed code travels with the folder as well, so a
      // reinstall restores what the user already earned.
      'grant': Entitlements.I.codeGrantMirror,
      'folders': [for (final f in store.folders) f.toMap()],
      // Removed audios must stay removed after a reinstall, and the user must
      // still be offered a chance to bring them back.
      'hidden': store.hiddenFileNames,
      'removed': store.removedTracks,
      // Folders the user imported from, so access can be re-granted one by one.
      'importedFolders': [for (final f in store.importedFolders) f.toMap()],
      'tracks': [
        for (final t in store.tracks)
          if (prefix.isEmpty ||
              t.path.startsWith(prefix) ||
              t.fileName.isNotEmpty ||
              t.path.isNotEmpty)
            {
              'name': t.fileName.isNotEmpty ? t.fileName : _nameOf(t.path),
              'uri': t.path,
              'tree': t.sourceTree,
              'title': t.title,
              'source': t.source,
              'sourceUrl': t.sourceUrl,
              'durationMs': t.durationMs,
              'addedAtMs': t.addedAtMs,
              'folderIds': t.folderIds,
            },
      ],
    };
    await FolderAccess.writeText(libraryMirrorName, jsonEncode(payload));
  }

  /// Restores playlists + titles from the mirror when the library is empty
  /// (fresh install or reinstall) and the folder still has the files.
  static Future<bool> restoreIfEmpty() async {
    final store = AppStore.I;
    if (!folder.linked || store.tracks.isNotEmpty) return false;
    final raw = await FolderAccess.readText(libraryMirrorName);
    if (raw == null || raw.isEmpty) return false;

    Map<String, dynamic> data;
    try {
      data = jsonDecode(raw) as Map<String, dynamic>;
    } catch (_) {
      return false;
    }

    // The folder remembers when the trial started; adopt it before importing
    // anything so caps are applied with the right plan.
    await Entitlements.I.adoptTrialStart(
      (data['trialStartMs'] as num?)?.toInt(),
    );
    await Entitlements.I.adoptTrialDeclined(data['trialDeclined'] == true);
    final grant = data['grant'];
    if (grant is Map) {
      await Entitlements.I.adoptCodeGrant(
        untilMs: (grant['untilMs'] as num?)?.toInt(),
        lifetime: grant['lifetime'] == true,
        code: grant['code']?.toString(),
      );
    }

    for (final m in (data['folders'] as List? ?? const [])) {
      if (m is! Map) continue;
      final id = m['id']?.toString() ?? '';
      if (id.isEmpty || store.folders.any((f) => f.id == id)) continue;
      store.folders.add(
        Folder(
          id: id,
          name: m['name']?.toString() ?? 'Playlist',
          emoji: m['emoji']?.toString() ?? '📁',
        ),
      );
    }

    // Files removed before the uninstall stay removed, but their metadata is
    // kept so the UI can offer "Add all" instead of silently losing them.
    for (final name in (data['hidden'] as List? ?? const [])) {
      final n = name?.toString() ?? '';
      if (n.isNotEmpty && !store.hiddenFileNames.contains(n)) {
        store.hiddenFileNames.add(n);
      }
    }
    if (data['removed'] is List) {
      store.removedTracks = [
        for (final m in data['removed'] as List)
          if (m is Map) Map<String, dynamic>.from(m),
      ];
    }
    if (data['importedFolders'] is List) {
      for (final m in data['importedFolders'] as List) {
        if (m is! Map) continue;
        final uri = m['uri']?.toString() ?? '';
        if (uri.isEmpty || !isUsableTreeUri(uri)) continue;
        if (!store.importedFolders.any((f) => f.uri == uri)) {
          store.importedFolders.add(
            SourceFolder.fromMap(Map<String, dynamic>.from(m)),
          );
        }
      }
    }

    final files = await FolderAccess.scan();
    final byName = {for (final f in files) f.name: f};
    for (final m in (data['tracks'] as List? ?? const [])) {
      if (m is! Map) continue;
      final name = m['name']?.toString() ?? '';
      final storedUri = m['uri']?.toString() ?? '';
      final file = byName[name];
      // An imported file lives outside the audios folder; after a reinstall
      // its grant is gone, but the entry stays so the user can reconnect the
      // folder and have the path rebuilt. A track that lived in the audios
      // folder and is no longer there was deleted — do not resurrect it.
      final inAudios = storedUri.isNotEmpty &&
          (folder.uri ?? '').isNotEmpty &&
          storedUri.startsWith(folder.uri!);
      if (file == null && (storedUri.isEmpty || inAudios)) continue;
      // Restore EVERY mirrored entry. The plan cap is applied by
      // `visibleTracks` (newest first), not by throwing rows away: if Pro
      // lapsed during the reinstall the extra audios stay hidden but the
      // moment it is restored they are all still here.
      store.tracks.add(
        Track(
          id: 't${DateTime.now().microsecondsSinceEpoch}${store.tracks.length}',
          title: m['title']?.toString() ?? _titleOf(name),
          source: m['source']?.toString() ?? _sourceOf(name),
          path: file?.uri ?? storedUri,
          fileName: name,
          sourceUrl: m['sourceUrl']?.toString() ?? '',
          sourceTree: m['tree']?.toString() ?? '',
          durationMs: (m['durationMs'] as num?)?.toInt() ?? 0,
          addedAtMs: (m['addedAtMs'] as num?)?.toInt() ?? 0,
          folderIds: List<String>.from(m['folderIds'] as List? ?? const []),
        ),
      );
    }
    await store.save();
    store.setFolderOverflow(0);
    store.restoreRemovedCount = store.removedTracks.length;
    store.restorePromptPending = store.removedTracks.isNotEmpty;
    store.refresh();
    return store.tracks.isNotEmpty;
  }

  // ---- imported folders + removed audios ---------------------------------

  /// Android forgets every per-folder grant on uninstall. Walk the folders the
  /// user imported from (plus any recorded on a track) and remember which ones
  /// need reconnecting, so the UI can ask one folder at a time.
  static Future<void> checkSourceFolders() async {
    final store = AppStore.I;
    final candidates = <String, SourceFolder>{
      for (final f in store.importedFolders)
        if (isUsableTreeUri(f.uri))
          f.uri: SourceFolder(
            uri: f.uri,
            name: f.name.trim().isEmpty ||
                    f.name == 'Imported files' ||
                    f.name == 'Folder'
                ? folderNameFromTree(f.uri)
                : f.name,
          ),
    };
    for (final t in store.tracks) {
      if (t.sourceTree.isEmpty || !isUsableTreeUri(t.sourceTree)) continue;
      candidates.putIfAbsent(
        t.sourceTree,
        () => SourceFolder(
          uri: t.sourceTree,
          name: folderNameFromTree(t.sourceTree),
        ),
      );
    }
    if (candidates.isEmpty) {
      store.setLostSourceFolders(const []);
      return;
    }
    final entries = candidates.values.toList();
    final tracks = List<Track>.of(store.tracks);
    final readable = await Future.wait(
      entries.map((f) => _sourceFolderReadable(f.uri, tracks)),
    );
    final lost = <SourceFolder>[
      for (var i = 0; i < entries.length; i++)
        if (!readable[i]) entries[i],
    ];
    store.setLostSourceFolders(lost);
  }

  /// A tree grant is not the only proof a folder still works. Files picked one
  /// by one only carry document grants for those files, never a grant on the
  /// parent tree, so requiring `probeTree` here flagged every such folder as
  /// lost and re-asked the reconnect question on every launch. If any remembered
  /// document still opens, the folder is usable and must not be reported lost.
  static Future<bool> _sourceFolderReadable(
    String uri,
    List<Track> tracks,
  ) async {
    if (uri.isEmpty) return false;
    if (await FolderAccess.probeTree(uri)) return true;
    final own = tracks
        .where((t) => t.sourceTree == uri && t.path.isNotEmpty)
        .take(12)
        .toList();
    if (own.isEmpty) return false;
    for (final t in own) {
      if (await FolderAccess.exists(t.path)) return true;
    }
    return false;
  }

  /// Re-grants one import folder and rewrites every audio that came from it.
  /// Returns null when the user backs out.
  static Future<RelinkResult?> relinkSourceFolder(SourceFolder source) async {
    final picked = await FolderAccess.linkTree(initialUri: source.uri);
    if (picked == null) return null;
    final files = await FolderAccess.scanTree(picked.uri);
    final byName = {for (final f in files) f.name: f};
    final store = AppStore.I;
    var fixed = 0;
    var missing = 0;

    for (final t in store.tracks) {
      // Legacy imports have no tree recorded; match those by file name only
      // while the grant is being rebuilt.
      final sameTree = t.sourceTree == source.uri ||
          (t.sourceTree.isEmpty && byName.containsKey(t.fileName));
      if (!sameTree) continue;
      final file = byName[t.fileName];
      if (file == null) {
        // Only a track that belonged to this tree can be reported missing.
        if (t.sourceTree == source.uri && t.fileName.isNotEmpty) missing++;
        continue;
      }
      if (t.path != file.uri) {
        t.path = file.uri;
        fixed++;
      }
      t.sourceTree = picked.uri;
    }

    // Removed audios keep their metadata so "Add all" can still find them.
    for (final m in store.removedTracks) {
      final tree = m['sourceTree']?.toString() ?? '';
      if (tree.isNotEmpty && tree != source.uri) continue;
      final file = byName[m['fileName']?.toString() ?? ''];
      if (file == null) continue;
      m['path'] = file.uri;
      m['sourceTree'] = picked.uri;
    }

    store.replaceImportedFolder(source.uri, picked.uri, picked.name);
    store.setLostSourceFolders([
      for (final f in store.lostSourceFolders)
        if (f.uri != source.uri) f,
    ]);
    await store.save();
    return RelinkResult(
      restored: fixed,
      missing: missing,
      folder: SourceFolder(uri: picked.uri, name: picked.name),
    );
  }

  /// Rebuilds every stored path that no longer opens, using the live folder
  /// scans. This is the same repair a restart used to perform by accident (the
  /// launch scan rewrote the ties), now done on the spot so a freshly imported
  /// audio plays without relaunching the app. Returns true when anything
  /// changed and the caller should retry its load.
  static bool _repairing = false;
  static Future<bool> repairDeadPaths() async {
    if (_repairing) return false;
    _repairing = true;
    try {
      final store = AppStore.I;
      var changed = false;

      if (folder.linked) {
        final files = await FolderAccess.scan();
        final byName = {for (final f in files) f.name: f.uri};
        for (final t in store.tracks) {
          final live = byName[t.fileName];
          if (live != null && live.isNotEmpty && live != t.path) {
            t.path = live;
            changed = true;
          }
        }
      }

      final seen = <String>{};
      for (final source in List<SourceFolder>.of(store.importedFolders)) {
        if (source.uri.isEmpty || !seen.add(source.uri)) continue;
        if (!await FolderAccess.probeTree(source.uri)) continue;
        final files = await FolderAccess.scanTree(source.uri);
        final byName = {for (final f in files) f.name: f.uri};
        for (final t in store.tracks) {
          if (t.sourceTree != source.uri) continue;
          final live = byName[t.fileName];
          if (live != null && live.isNotEmpty && live != t.path) {
            t.path = live;
            changed = true;
          }
        }
      }

      // Tracks that predate `sourceTree` still name a folder recorded on the
      // imported-folders list; match those by file name as a last resort.
      if (!changed) {
        for (final t in store.tracks) {
          if (t.sourceTree.isNotEmpty || t.fileName.isEmpty) continue;
          for (final source in store.importedFolders) {
            if (!await FolderAccess.probeTree(source.uri)) continue;
            final files = await FolderAccess.scanTree(source.uri);
            final live = files
                .where((f) => f.name == t.fileName)
                .map((f) => f.uri)
                .firstOrNull;
            if (live != null && live != t.path) {
              t.path = live;
              changed = true;
              break;
            }
          }
        }
      }

      if (changed) await store.save();
      return changed;
    } finally {
      _repairing = false;
    }
  }

  /// Adds every audio/video file from a reconnected import folder that is not
  /// in the library yet. With [includeHidden] the whole folder is imported,
  /// which is how the "restore what I removed" choice works: the removed
  /// records for those names are cleared and the files come back in one go.
  static Future<int> importTree(
    SourceFolder source, {
    bool includeHidden = false,
  }) async {
    if (source.uri.isEmpty) return 0;
    if (!await FolderAccess.probeTree(source.uri)) return 0;
    final files = await FolderAccess.scanTree(source.uri);
    // Newest first: when the plan cap limits how many may be added, the latest
    // files are the ones that belong in the library.
    final ordered = List<FolderFile>.of(files)
      ..sort((a, b) {
        final c = b.modifiedMs.compareTo(a.modifiedMs);
        return c != 0
            ? c
            : a.name.toLowerCase().compareTo(b.name.toLowerCase());
      });
    final store = AppStore.I;
    final present = <String>{
      for (final t in store.tracks)
        if (t.fileName.isNotEmpty) t.fileName.toLowerCase(),
    };
    final hidden = <String>{
      for (final n in store.hiddenFileNames) n.toLowerCase(),
    };
    final restoredNames = <String>{};
    final base = DateTime.now().millisecondsSinceEpoch;
    var added = 0;

    for (final f in ordered) {
      final name = f.name;
      if (name.isEmpty) continue;
      final key = name.toLowerCase();
      if (present.contains(key)) continue;
      // Removed audios only come back when the user asked for the whole
      // folder; a normal re-import leaves them out.
      if (!includeHidden && hidden.contains(key)) continue;
      // "Add all" is a restore: every file comes back, and the plan cap then
      // hides the older ones instead of silently dropping them. A normal
      // reconnect import still respects the storage cap.
      if (!includeHidden && store.tracks.length >= Entitlements.I.maxTracks) {
        break;
      }
      store.tracks.add(
        Track(
          id: 't${DateTime.now().microsecondsSinceEpoch}${added.toString().padLeft(3, '0')}',
          title: store.uniqueTitle(_titleOf(name)),
          source: _sourceOf(name),
          path: f.uri,
          fileName: name,
          sourceTree: source.uri,
          // Files once removed come back at the moment the folder is
          // re-imported, not at their old timestamp.
          addedAtMs: base + added,
          folderIds: const [],
        ),
      );
      present.add(key);
      restoredNames.add(key);
      added++;
    }

    if (added > 0) {
      if (includeHidden) {
        store.hiddenFileNames.removeWhere(
          (n) => restoredNames.contains(n.toLowerCase()),
        );
        store.removedTracks.removeWhere(
          (m) => restoredNames.contains(
            (m['fileName']?.toString() ?? '').toLowerCase(),
          ),
        );
      }
      await store.save();
      store.refresh();
    }
    return added;
  }

  /// "Add all": forgets every removed-file record and brings the files back
  /// with live paths — a folder rescan for the audios folder, and a whole
  /// folder import for each imported folder (not just the removed rows, so a
  /// file added to that folder meanwhile is imported too).
  static Future<int> restoreRemovedAudios() async {
    final store = AppStore.I;
    store.hiddenFileNames = [];
    store.removedTracks = [];
    store.restorePromptPending = false;
    store.restoreRemovedCount = 0;
    await store.save();

    final addedByScan = await sync();

    var added = 0;
    for (final source in List<SourceFolder>.of(store.importedFolders)) {
      added += await importTree(source, includeHidden: true);
    }
    return addedByScan + added;
  }

  // ---- helpers -----------------------------------------------------------

  static String _titleOf(String fileName) => fileName
      .replaceAll(RegExp(r'\.[a-z0-9]+$', caseSensitive: false), '')
      .trim();

  static String _nameOf(String pathOrUri) {
    final clean = Uri.decodeFull(pathOrUri);
    final cut = clean.split('/').last;
    return cut;
  }

  static String _sourceOf(String fileName) {
    final ext = fileName.split('.').last.toLowerCase();
    return const {
      'mp4',
      'mkv',
      'webm',
      'avi',
      'm4v',
      'mov',
      '3gp',
    }.contains(ext)
        ? 'video'
        : 'file';
  }
}

/// Outcome of re-granting one import folder. A null return from
/// [LibrarySync.relinkSourceFolder] still means "picker dismissed"; this
/// carries the new tree URI the grant now lives on.
class RelinkResult {
  final int restored;

  /// Audios that came from this folder but are no longer inside it. Shown in
  /// the reconnect sheet so a missing file is never silent.
  final int missing;
  final SourceFolder folder;
  const RelinkResult({
    required this.restored,
    required this.missing,
    required this.folder,
  });
}
