// The vinyl disc with live playback state.
//
// CoverArt is a plain painting widget on purpose: it is also used inside
// Hero flights and static previews. This wrapper is the version the lists and
// the player page use, because only those should spin, and only while their
// audio is the one actually playing.

import 'package:flutter/material.dart';

import 'cover_art.dart';
import 'models.dart';
import 'player.dart';

class NowPlayingDisc extends StatelessWidget {
  final Track track;
  final double? size;
  final bool glow;
  final BorderRadius? radius;

  const NowPlayingDisc({
    super.key,
    required this.track,
    this.size,
    this.glow = false,
    this.radius,
  });

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: RtPlayer.I,
      builder: (context, _) {
        final current = RtPlayer.I.current?.id == track.id;
        return CoverArt(
          seed: track.id,
          size: size,
          glow: glow || current,
          radius: radius,
          spinning: current && RtPlayer.I.playing,
        );
      },
    );
  }
}
