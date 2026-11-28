// Reinstall recovery: Android forgets every SAF grant on uninstall, so the
// audios folder and each folder the user imported from must be re-granted.
//
// The audios folder is asked for by RootScreen's first-run/relink flow. This
// file handles the import folders (one dialog per folder, skippable) and the
// "you removed N audios before the reinstall — add them back?" decision.

import 'package:flutter/material.dart';

import 'library_sync.dart';
import 'models.dart';
import 'top_toast.dart';

/// Walks the import folders whose grant is gone, one at a time. Skipping stops
/// the walk; Settings has the same entry point for "later".
Future<void> reconnectLostFolders(BuildContext context,
    {bool checkFirst = true}) async {
  if (checkFirst) await LibrarySync.checkSourceFolders();
  if (!context.mounted) return;
  final store = AppStore.I;
  if (store.lostSourceFolders.isEmpty) {
    showTopToast(context, 'Every imported folder is connected.');
    return;
  }

  var restored = 0;
  for (final folder in List<SourceFolder>.of(store.lostSourceFolders)) {
    if (!context.mounted) return;
    final go = await showDialog<bool>(
      context: context,
      builder: (dialogCtx) => AlertDialog(
        title: Text('Reconnect "${folder.name}"'),
        content: const Text(
          'Android reset access to this folder after the reinstall. The '
          'audios inside are still on your phone.\n\n'
          'Pick the same folder to play them again. You can skip this and do '
          'it later from Settings.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogCtx, false),
            child: const Text('Later'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogCtx, true),
            child: const Text('Reconnect'),
          ),
        ],
      ),
    );
    if (!context.mounted) return;
    if (go != true) break;
    final fixed = await LibrarySync.relinkSourceFolder(folder);
    if (!context.mounted) return;
    if (fixed < 0) break; // picker dismissed
    restored += fixed;
  }

  if (!context.mounted) return;
  if (restored > 0) {
    showTopToast(context, restored == 1
        ? '1 audio reconnected.'
        : '$restored audios reconnected.');
  } else if (store.lostSourceFolders.isNotEmpty) {
    showTopToast(context, 'You can reconnect these folders from Settings.');
  }
}

/// After a reinstall the mirror still knows which audios the user removed.
/// Offer to bring all of them back or keep them out.
Future<void> promptRestoreRemoved(BuildContext context) async {
  final store = AppStore.I;
  if (!store.restorePromptPending) return;
  final count = store.removedTracks.length;
  if (count == 0) {
    store.clearRestorePrompt();
    return;
  }
  final add = await showDialog<bool>(
    context: context,
    builder: (dialogCtx) => AlertDialog(
      title: const Text('Add your removed audios back?'),
      content: Text(
        'Before the reinstall you removed $count '
        '${count == 1 ? 'audio' : 'audios'} from ReelTunes. The files are '
        'still on your phone.\n\n'
        'Add all brings them back. Keep them out leaves them in your folder '
        'without adding them to the library.',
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
  if (!context.mounted) return;
  store.clearRestorePrompt();
  if (add != true) return;
  final restored = await LibrarySync.restoreRemovedAudios();
  if (!context.mounted) return;
  showTopToast(
    context,
    restored == 0
        ? 'Those files are no longer in your folder.'
        : restored == 1
            ? '1 audio added back.'
            : '$restored audios added back.',
  );
}
