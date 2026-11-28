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
      final hasContentUris =
          AppStore.I.tracks.any((t) => t.path.startsWith('content://'));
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
      final legacy = store.tracks.where((t) =>
          t.fileName.isEmpty && t.title == _titleOf(f.name)).firstOrNull;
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
      store.tracks.add(Track(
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
      ));
      added++;
    }

    // Anything that came from this folder and is no longer on disk was
    // deleted (or renamed) outside the app.
    final prefix = folder.uri ?? '';
    final before = store.tracks.length;
    if (prefix.isNotEmpty) {
      store.tracks.removeWhere((t) =>
          t.path.startsWith(prefix) &&
          t.fileName.isNotEmpty &&
          !scanned.contains(t.fileName));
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
            }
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
    await Entitlements.I.adoptTrialStart((data['trialStartMs'] as num?)?.toInt());
    await Entitlements.I.adoptTrialDeclined(data['trialDeclined'] == true);
    final grant = data['grant'];
    if (grant is Map) {
      await Entitlements.I.adoptCodeGrant(
        untilMs: (grant['untilMs'] as num?)?.toInt(),
        lifetime: grant['lifetime'] == true,
        code: grant['code']?.toString(),
      );
    }
    var blocked = 0;

    for (final m in (data['folders'] as List? ?? const [])) {
      if (m is! Map) continue;
      final id = m['id']?.toString() ?? '';
      if (id.isEmpty || store.folders.any((f) => f.id == id)) continue;
      store.folders.add(Folder(
        id: id,
        name: m['name']?.toString() ?? 'Playlist',
        emoji: m['emoji']?.toString() ?? '📁',
      ));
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
        if (uri.isEmpty) continue;
        if (!store.importedFolders.any((f) => f.uri == uri)) {
          store.importedFolders.add(SourceFolder(
            uri: uri,
            name: m['name']?.toString() ?? 'Imported files',
          ));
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
      if (store.tracks.length >= Entitlements.I.maxTracks) {
        blocked++;
        continue;
      }
      store.tracks.add(Track(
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
      ));
    }
    await store.save();
    store.setFolderOverflow(blocked);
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
      for (final f in store.importedFolders) f.uri: f,
    };
    for (final t in store.tracks) {
      if (t.sourceTree.isEmpty) continue;
      candidates.putIfAbsent(
        t.sourceTree,
        () => SourceFolder(uri: t.sourceTree, name: 'Imported files'),
      );
    }
    if (candidates.isEmpty) {
      store.setLostSourceFolders(const []);
      return;
    }
    final lost = <SourceFolder>[];
    for (final f in candidates.values) {
      if (!await FolderAccess.probeTree(f.uri)) lost.add(f);
    }
    store.setLostSourceFolders(lost);
  }

  /// Re-grants one import folder and rewrites every audio that came from it.
  /// Returns the number of live paths restored, or -1 when the user backs out.
  static Future<int> relinkSourceFolder(SourceFolder source) async {
    final picked = await FolderAccess.linkTree(initialUri: source.uri);
    if (picked == null) return -1;
    final files = await FolderAccess.scanTree(picked.uri);
    final byName = {for (final f in files) f.name: f};
    final store = AppStore.I;
    var fixed = 0;

    for (final t in store.tracks) {
      // Legacy imports have no tree recorded; match those by file name only
      // while the grant is being rebuilt.
      final sameTree = t.sourceTree == source.uri ||
          (t.sourceTree.isEmpty && byName.containsKey(t.fileName));
      if (!sameTree) continue;
      final file = byName[t.fileName];
      if (file == null) continue;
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
    return fixed;
  }

  /// "Add all": forgets every removed-file record and brings the files back
  /// with live paths — a folder rescan for the audios folder, a per-folder
  /// document lookup for imported files.
  static Future<int> restoreRemovedAudios() async {
    final store = AppStore.I;
    final removed = List<Map<String, dynamic>>.of(store.removedTracks);
    store.hiddenFileNames = [];
    store.removedTracks = [];
    store.restorePromptPending = false;
    store.restoreRemovedCount = 0;
    await store.save();

    final addedByScan = await sync();

    var added = 0;
    final present = <String>{
      for (final t in store.tracks)
        if (t.fileName.isNotEmpty) t.fileName.toLowerCase(),
    };
    for (final source in List<SourceFolder>.of(store.importedFolders)) {
      if (!await FolderAccess.probeTree(source.uri)) continue;
      final files = await FolderAccess.scanTree(source.uri);
      final byName = {for (final f in files) f.name: f};
      for (final m in removed) {
        final name = m['fileName']?.toString() ?? '';
        if (name.isEmpty || present.contains(name.toLowerCase())) continue;
        final file = byName[name];
        if (file == null) continue;
        if (store.tracks.length >= Entitlements.I.maxTracks) break;
        store.tracks.add(Track.fromMap({
          ...m,
          'path': file.uri,
          'sourceTree': source.uri,
          'addedAtMs': DateTime.now().millisecondsSinceEpoch + added,
        }));
        present.add(name.toLowerCase());
        added++;
      }
    }
    await store.save();
    store.refresh();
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
    return const {'mp4', 'mkv', 'webm', 'avi', 'm4v', 'mov', '3gp'}.contains(ext)
        ? 'video'
        : 'file';
  }
}
