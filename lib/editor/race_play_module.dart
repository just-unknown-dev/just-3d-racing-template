// The game's own editor module: the editor's Play races the scene open in
// it as the game would. Developer-only, like everything under lib/editor/.
//
// ignore_for_file: depend_on_referenced_packages

import 'dart:async';

import 'package:flutter/material.dart' show IconData, Icons;
import 'package:just_game_engine_editor/just_game_engine_editor.dart';

import '../game/racing_game.dart';

/// Play races the open scene's cars — the human one yours, the rest the
/// computer's — from its grid, the chase camera on yours; Stop puts them
/// back.
class RacePlayModule extends EditorModule {
  /// The module for [game].
  RacePlayModule(this.game);

  /// The game the editor runs.
  final RacingGame game;

  @override
  String get id => 'just_3d_racing_template';

  @override
  String get name => '3D Racing';

  @override
  IconData? get icon => Icons.sports_score;

  @override
  void onPlayStateChanged(bool playing) => playing ? unawaited(game.playScene()) : game.stopScene();
}
