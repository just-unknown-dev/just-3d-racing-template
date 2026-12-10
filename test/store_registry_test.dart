// The Asset Store's generated registries — the editor modules and engine
// extensions the installed items bring — must match just_store.lock.json:
// a stale file registers the wrong modules, or misses a kit's components.

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:just_asset_store/just_asset_store.dart';

void main() {
  test("the store's generated files match the lockfile", () {
    expect(
      StoreRegistry.outdated(StoreProject('.')),
      isEmpty,
      reason: 'Run `dart run just_asset_store:just_plugin store generate`.',
    );
  });

  test('the first-party packages are listed as store items', () {
    final items = StoreProject('.').readLock().items;
    expect(
      items.keys,
      containsAll([
        'just_asset_store',
        'just_game_engine_editor',
        'just_racing_kit',
      ]),
    );
    // 3D graphics and physics are the engine's own now (Graphics3D,
    // Physics3D), and editing them the editor's own, not store items.
    expect(items.keys, isNot(contains('just_graphics_engine')));
    expect(items.keys, isNot(contains('just_graphics_editor')));
    expect(items.keys, isNot(contains('just_physics_3d')));
    expect(items.keys, isNot(contains('just_jolt')));
    // The editor itself: never uninstalled.
    for (final id in ['just_asset_store', 'just_game_engine_editor']) {
      expect(items[id]!.system, isTrue, reason: id);
      expect(items[id]!.kind, ItemKind.editorExtension, reason: id);
    }
    expect(items['just_racing_kit']!.kind, ItemKind.kit);
    expect(items['just_racing_kit']!.isDevDependency, isFalse);
  });

  test('the registries list what the game and the editor use', () {
    final extensions = File(
      'lib/game/store_extensions.g.dart',
    ).readAsStringSync();
    expect(extensions, contains('RacingKit.extension'));
    // 3D graphics comes with the engine (EngineConfig.graphics3D).
    expect(extensions, isNot(contains('Graphics')));
    final modules = File('lib/editor/store_modules.g.dart').readAsStringSync();
    expect(modules, contains('RacingModule()'));
    // The editor brings its 3D graphics side itself.
    expect(modules, isNot(contains('Graphics')));
  });
}
