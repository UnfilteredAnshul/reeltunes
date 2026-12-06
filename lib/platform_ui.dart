// Small window/audio-context helpers that only Android can answer.
//
// Back on the home screen must move the app to the background instead of
// finishing the activity: finishing tears the process down and kills playback
// and the notification. `moveTaskToBack` does exactly the Android-native
// "home" action, so playback keeps running and the task stays in recents.
//
// The interruption handler also needs to tell a phone call from another media
// app; audio_session reports both as the same pause-type interruption, but
// AudioManager knows when the device is in a call.

import 'package:flutter/services.dart';

class PlatformUi {
  static const MethodChannel _channel =
      MethodChannel('com.buildwithanshul.reeltunes/platform');

  /// Moves the whole task to the background. Never throws: back must stay
  /// responsive even if the channel is unavailable (desktop, tests).
  static Future<void> moveTaskToBack() async {
    try {
      await _channel.invokeMethod<void>('moveTaskToBack');
    } on MissingPluginException {
      // Non-Android target: nothing to move.
    } on PlatformException {
      // Best effort; the framework route has already been handled.
    }
  }

  /// True while the device is in a call (or ringing), so the player can keep
  /// following the "Keep playing during calls" choice instead of the
  /// "pause when other media plays" one.
  static Future<bool> inCall() async {
    try {
      return await _channel.invokeMethod<bool>('inCall') ?? false;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }
}
