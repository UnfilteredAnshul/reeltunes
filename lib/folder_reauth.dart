// Reinstall recovery: Android forgets every SAF grant on uninstall, so the
// audios folder and each folder the user imported from must be re-granted.
//
// The audios folder is asked for by RootScreen's first-run/relink flow. This
// file handles the import folders (one sheet with a Reconnect button beside
// each folder) and the "you removed N audios before the reinstall - add them
// back?" decision.

import 'package:flutter/material.dart';

import 'library_sync.dart';
import 'models.dart';
import 'top_toast.dart';

/// One list of the import folders whose grant is gone. Each row opens that
/// folder; the sheet cannot continue until at least one is connected.
/// Settings reuses the same entry point.
Future<void> reconnectLostFolders(
  BuildContext context, {
  bool checkFirst = true,
}) async {
  if (checkFirst) await LibrarySync.checkSourceFolders();
  if (!context.mounted) return;
  final store = AppStore.I;
  if (store.lostSourceFolders.isEmpty) {
    showTopToast(context, 'Every imported folder is connected.');
    return;
  }

  final choice = await showModalBottomSheet<_ReconnectChoice>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    useSafeArea: true,
    builder: (_) =>
        _ReconnectSheet(lost: List<SourceFolder>.of(store.lostSourceFolders)),
  );
  if (!context.mounted || choice == null) return;

  var added = 0;
  if (choice.reimport) {
    for (final result in choice.results) {
      added += await LibrarySync.importTree(result.folder);
    }
  }
  if (!context.mounted) return;
  final missing = choice.results.fold<int>(
    0,
    (sum, result) => sum + result.missing,
  );
  // Reconnecting a folder is also the moment the reinstall question comes
  // back: the mirror still remembers the audios the user removed. Default is
  // to keep them out, and "Add all" imports the whole folder again.
  if (choice.results.isNotEmpty) {
    added += await promptRestoreRemoved(context, force: true);
    if (!context.mounted) return;
  }
  if (missing > 0 && added > 0) {
    showTopToast(
      context,
      added == 1
          ? '1 audio re-imported · $missing file${missing == 1 ? '' : 's'} missing'
          : '$added audios re-imported · $missing file${missing == 1 ? '' : 's'} missing',
    );
  } else if (missing > 0) {
    showTopToast(
      context,
      missing == 1
          ? '1 file is no longer in its folder.'
          : '$missing files are no longer in their folders.',
    );
  } else if (added > 0) {
    showTopToast(
      context,
      added == 1 ? '1 audio re-imported.' : '$added audios re-imported.',
    );
  } else if (choice.results.isNotEmpty) {
    showTopToast(
      context,
      choice.results.length == 1
          ? 'Folder reconnected.'
          : '${choice.results.length} folders reconnected.',
    );
  } else {
    showTopToast(context, 'Reconnect any folder later in Settings → Storage.');
  }
}

class _ReconnectChoice {
  final List<RelinkResult> results;
  final bool reimport;
  const _ReconnectChoice({required this.results, required this.reimport});
}

class _ReconnectSheet extends StatefulWidget {
  final List<SourceFolder> lost;
  const _ReconnectSheet({required this.lost});

  @override
  State<_ReconnectSheet> createState() => _ReconnectSheetState();
}

class _ReconnectSheetState extends State<_ReconnectSheet> {
  late final List<SourceFolder> _lost = List.of(widget.lost);
  final List<RelinkResult> _connected = [];
  final Set<String> _busy = {};
  bool _reimport = true;

  Future<void> _reconnect(SourceFolder folder) async {
    if (_busy.contains(folder.uri)) return;
    setState(() => _busy.add(folder.uri));
    final result = await LibrarySync.relinkSourceFolder(folder);
    if (!mounted) return;
    setState(() {
      _busy.remove(folder.uri);
      if (result != null) {
        _connected.add(result);
        _lost.removeWhere((f) => f.uri == folder.uri);
      }
    });
    if (result == null && mounted) {
      showTopToast(context, 'Folder not reconnected.');
    }
  }

  void _done() {
    Navigator.pop(
      context,
      _ReconnectChoice(results: List.of(_connected), reimport: _reimport),
    );
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return SafeArea(
      top: false,
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Icon(Icons.folder_off_outlined, color: scheme.primary),
                const SizedBox(width: 10),
                const Expanded(
                  child: Text(
                    'Reconnect your imported folders',
                    style: TextStyle(fontSize: 19, fontWeight: FontWeight.w700),
                  ),
                ),
                IconButton(
                  tooltip: 'Not now',
                  visualDensity: VisualDensity.compact,
                  icon: const Icon(Icons.close),
                  onPressed: () => Navigator.pop(context),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              'Android reset access to these folders after the reinstall. The '
              'files are still on your phone: reconnect each folder you still '
              'want to play from.\n\n'
              'This is asked once after a reinstall. You can reconnect the '
              'rest later from Settings → Storage.',
              style: Theme.of(context).textTheme.bodySmall,
            ),
            const SizedBox(height: 14),
            for (final folder in _lost)
              _FolderRow(
                key: ValueKey(folder.uri),
                name: folder.name,
                busy: _busy.contains(folder.uri),
                onReconnect: () => _reconnect(folder),
              ),
            for (final result in _connected)
              _FolderRow(
                key: ValueKey('done-${result.folder.uri}'),
                name: result.folder.name,
                connected: true,
                missing: result.missing,
              ),
            if (_connected.any((r) => r.missing > 0)) ...[
              const SizedBox(height: 4),
              Row(
                children: [
                  Icon(
                    Icons.warning_amber_rounded,
                    size: 16,
                    color: scheme.error,
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      _connected.fold<int>(0, (sum, r) => sum + r.missing) == 1
                          ? '1 file from these folders is no longer on your phone.'
                          : '${_connected.fold<int>(0, (sum, r) => sum + r.missing)} '
                                'files from these folders are no longer on your phone.',
                      style: TextStyle(fontSize: 12, color: scheme.error),
                    ),
                  ),
                ],
              ),
            ],
            const SizedBox(height: 10),
            CheckboxListTile(
              value: _reimport,
              onChanged: (v) => setState(() => _reimport = v ?? true),
              controlAffinity: ListTileControlAffinity.leading,
              contentPadding: EdgeInsets.zero,
              visualDensity: VisualDensity.compact,
              title: const Text('Re-import all audio/video files'),
              subtitle: const Text(
                'Adds every file from the reconnected folders that is not in '
                'your library yet. Audios you removed earlier stay out.',
              ),
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    // A real skip: no reconnect sheet again on this install.
                    // The list stays in Settings → Storage.
                    onPressed: () => Navigator.pop(
                      context,
                      const _ReconnectChoice(results: [], reimport: false),
                    ),
                    child: const Text('Skip'),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: FilledButton(
                    onPressed: _connected.isEmpty ? null : _done,
                    child: const Text('Continue'),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _FolderRow extends StatelessWidget {
  final String name;
  final bool busy;
  final bool connected;
  final int missing;
  final VoidCallback? onReconnect;
  const _FolderRow({
    super.key,
    required this.name,
    this.busy = false,
    this.connected = false,
    this.missing = 0,
    this.onReconnect,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.fromLTRB(12, 6, 6, 6),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHighest.withValues(alpha: 0.35),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: connected
              ? scheme.primary.withValues(alpha: 0.55)
              : scheme.outlineVariant.withValues(alpha: 0.35),
        ),
      ),
      child: Row(
        children: [
          Icon(
            connected ? Icons.folder_shared_outlined : Icons.folder_outlined,
            size: 20,
            color: connected ? scheme.primary : scheme.onSurfaceVariant,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
                if (connected && missing > 0)
                  Text(
                    missing == 1
                        ? '1 file not found in this folder'
                        : '$missing files not found in this folder',
                    style: TextStyle(fontSize: 11, color: scheme.error),
                  ),
              ],
            ),
          ),
          if (connected)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10),
              child: Row(
                children: [
                  Icon(Icons.check_circle, size: 16, color: scheme.primary),
                  const SizedBox(width: 4),
                  Text(
                    'Connected',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: scheme.primary,
                    ),
                  ),
                ],
              ),
            )
          else if (busy)
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: 18),
              child: SizedBox(
                width: 16,
                height: 16,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
            )
          else
            TextButton(
              onPressed: onReconnect,
              style: TextButton.styleFrom(
                visualDensity: VisualDensity.compact,
                minimumSize: const Size(0, 34),
              ),
              child: const Text('Reconnect'),
            ),
        ],
      ),
    );
  }
}

/// After a reinstall the mirror still knows which audios the user removed.
/// Offer to bring all of them back or keep them out. Returns how many files
/// were added. [force] asks even when launch recovery already marked the
/// question as handled, which is what a fresh reconnect from Settings does.
Future<int> promptRestoreRemoved(
  BuildContext context, {
  bool force = false,
}) async {
  final store = AppStore.I;
  if (!force && !store.restorePromptPending) return 0;
  final count = store.removedTracks.length;
  if (count == 0) {
    store.clearRestorePrompt();
    return 0;
  }
  final add = await showDialog<bool>(
    context: context,
    builder: (dialogCtx) => AlertDialog(
      title: const Text('Add your removed audios back?'),
      content: Text(
        'Before the reinstall you removed $count '
        '${count == 1 ? 'audio' : 'audios'} from ReelTunes. The files are '
        'still on your phone.\n\n'
        'Add all imports their folders again. Keep them out leaves them in '
        'your folders without adding them back to the library.',
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(dialogCtx, false),
          child: const Text('Keep them out'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(dialogCtx, true),
          child: const Text('Add all'),
        ),
      ],
    ),
  );
  if (!context.mounted) return 0;
  store.clearRestorePrompt();
  if (add != true) return 0;
  final restored = await LibrarySync.restoreRemovedAudios();
  if (!context.mounted) return restored;
  showTopToast(
    context,
    restored == 0
        ? 'Those files are no longer in your folder.'
        : restored == 1
        ? '1 audio added back.'
        : '$restored audios added back.',
  );
  return restored;
}
