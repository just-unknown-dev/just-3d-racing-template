# 3D racing template

A 3D circuit racer on `just_game_engine` and Jolt: three laps of Coral Bay against four computer cars, or a time trial against the ghost of your best lap, from a chase camera, a far one or the bonnet.

- **Cars** (`just_racing_kit`): each car is a prefab (`assets/prefabs/cars/`) — a Jolt rigid body with a wheeled vehicle (`WheeledVehicle3DComponent`: engine, gears, suspension, tyre grip, anti-roll), its four wheels as child entities, and a `RaceCar3DComponent`. `CarSetup` builds the physics from the car's shape and its `CarHandling`: here the kit's racing car with a little more grip at the rear than the front, so a car pushed too hard runs wide rather than spinning (`handling` in `tool/make_track.dart`).
- **The race** (`RaceSystem`): the countdown, laps counted at the line, places, the wrong way, the final lap, the flag, and a car stuck, upside down or lost put back on the road. The racing line is the track's `Racing Line` waypoints in order, the grid its `Grid` slots, the laps and the name its `RaceTrack3DComponent`.
- **The computer's drivers** (`AiDriverSystem`): each keeps a lane of its own, eases to the inside of corners, moves over to pass, brakes for the corners it sees coming, backs out when stuck; their pace follows each car's `skill`. Past the flag the computer drives your car round too.
- **Time trial**: alone on the track, lap after lap. A lap faster than your best becomes the ghost — a see-through car driving your best lap beside you (`RaceRecorderSystem`) — and is saved on the device (`just_storage`, `GhostStore` in `lib/game/racing_game.dart`), so it is there next time.
- **Cameras** (`RaceCamera`): chase, far and bonnet, **C** to cycle; **Q** looks back.
- **HUD** (`lib/game/game_view.dart`): your place and lap, the standings, the lap and race times, the last and the best, the speed; 3, 2, 1, GO!, the lap times, WRONG WAY. **Esc** pauses: resume, restart, the other mode, the camera. The results show every car's time and best lap.
- **Sound** (`lib/game/game_audio.dart`, every sound made by `tool/make_sounds.dart`): every car's engine, its note following its revs (the others' heard from where they are); your tyres squealing in a slide and rumbling on the grass; the countdown's beeps and the green light; a lap, the last lap, the flag; a place gained; the wrong way; back on the road; knocks against walls and cars; music (the scene's `Music` entity).

## The track

Coral Bay, 1.24 km, run clockwise from the start-finish straight between two grandstands: a fast right at the end of the straight, a long sweeping right, a slow left-hander, a run of four rights round the far end, two quick lefts, and a tight right and a faster one back onto the straight. The road is 14 m wide with kerbs on the corners, grass beyond, a concrete barrier all round and tyre stacks outside the tightest corners. A lap is about 40 s for the computer's best.

## Controls

| | Keyboard | Gamepad | Touch |
|---|---|---|---|
| Throttle | W or ↑ | right trigger, A / Cross | GAS |
| Brake (stopped: reverse) | S or ↓ | left trigger, X / Square | BRAKE |
| Steer | A, D or ←, → | left stick | ◀ ▶ |
| Drift (the hand brake; a mini-turbo when it lets go) | Space | B / Circle, right shoulder | DRIFT |
| Back on the road | R | Select | RESET |
| Camera | C | left stick press | CAM |
| Look back | Q | right stick press | |
| Pause | Esc or P | Start | II |

## Run

```
flutter run -d windows                              # the game
flutter run -d <android device>
flutter run -t lib/main_editor.dart -d windows      # the game with the editor
```

With the `just` tool (`ju` is the same): `just game run`, `just game run --editor`, `just game build windows`, `just check`.

Flutter GPU is switched on in each runner (`windows/runner/main.cpp`, `linux/runner/my_application.cc`, the Android manifest, the iOS and macOS `Info.plist`s). Where it can't run — the web for now, a phone without Vulkan — the game shows why instead.

## The editor

`lib/main_editor.dart` is the authoring entry point: the game with `just_game_engine_editor` over it, desktop only. Open `circuit` from the start card or the Scenes panel. The kit's module (`RacingModule`) puts racing line points, grid slots, item boxes, boost pads and TV cameras in a 3D scene's viewport menu and the Level Designer ("Racing"), with their icons in the scene tree. **Play** races the open scene's own cars (the game's module, `lib/editor/race_play_module.dart`): the human car yours, the rest the computer's, the countdown and the chase camera; **Stop** puts everything back. Move the waypoints to change the racing line, the grid slots to change the start, a car's `skill` to change its pace, the track's `laps`. **F1** hides and shows the editor.

The road is one model and the barriers are box segments along its sides: reshape the circuit in `tool/circuit.dart` and make it again (below) to keep the road, the barriers, the line and the grid together.

The editor never ships: `lib/main.dart` never imports it (`test/release_imports_test.dart`), `lib/main_editor.dart` is the game outside a debug build (`test/main_editor_release_gate_test.dart`), the editor packages are dev dependencies, and after a release build `dart run tool/check_release_build.dart --platform windows` checks the build itself.

## The Asset Store

The shop button under the editor's transform tools (top right of the viewport), or Ctrl+Shift+G, opens the Asset Store; `just store ...` is the same in a terminal. The first-party packages are **linked** items (checkouts found through `pubspec_overrides.yaml`): the editor, the store's core and `just_racing_kit`. Items register through two generated files — never edit them: `lib/game/store_extensions.g.dart` and `lib/editor/store_modules.g.dart`. After changing the lockfile by hand: `dart run just_asset_store:just_plugin store generate`.

## Where things are

| | |
|---|---|
| `lib/main.dart` | the app: starts the game and shows it |
| `lib/main_editor.dart` | the editor over the game (debug builds; the game otherwise) |
| `lib/editor/editor_wiring.dart` | the editor's modules, wired again after each hot reload |
| `lib/editor/race_play_module.dart` | the game's own module: Play races the open scene |
| `lib/game/racing_game.dart` | the engine set up for 3D on Jolt, the kit's systems, races and time trials, the ghost, pause, the camera |
| `lib/game/game_view.dart` | the view: the HUD, the pause menu, the results |
| `lib/game/game_audio.dart` | the race's sounds |
| `assets/scenes/circuit.scene.json` | the circuit (written by `tool/make_track.dart`: running it again starts it over) |
| `assets/prefabs/cars/` | the five cars, one prefab each (`tool/make_track.dart`) |
| `assets/models/` | the cars and the track's models (`tool/make_models.dart`) |
| `assets/input/game.input.json` | the controls, the on-screen buttons among them |
| `assets/audio/` | the sounds (`tool/make_sounds.dart`) |
| `tool/circuit.dart` | the circuit's shape, shared by the models and the scene |

Make the assets again after changing the tools:

```
dart run tool/make_models.dart              # the cars and the track's models
dart run tool/make_sounds.dart
flutter test tool/make_track.dart           # the car prefabs and the scene
```

## Tests

```
flutter test                                # headless, on Jolt: a whole race, the controls, the time trial, the release checks
flutter test integration_test -d windows    # the game in a window: screenshots into build/
```
