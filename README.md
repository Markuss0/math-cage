# Math Cage

[![Flutter CI](https://github.com/Markuss0/math-cage/actions/workflows/flutter.yml/badge.svg)](https://github.com/Markuss0/math-cage/actions/workflows/flutter.yml)

An offline arithmetic puzzle game built with native Flutter widgets for Android,
Windows and iOS. Fill the grid, satisfy each cage and find the one solution.

<p>
  <img src="docs/screenshots/menu.png" alt="Math Cage menu with board sizes from 3 by 3 to 9 by 9" width="220">
  <img src="docs/screenshots/game.png" alt="A 6 by 6 arithmetic puzzle with purple cage borders and number controls" width="220">
  <img src="docs/screenshots/statistics.png" alt="Statistics screen showing solved counts and completion times by board size" width="220">
</p>

## Features

- Boards from **3×3 to 9×9**, each with its own color theme.
- Fresh puzzles with connected arithmetic cages and **proven unique solutions**.
- Pencil notes, conflict highlighting, undo and redo.
- A separate saved game for each board size, stored on your device.
- A timer that pauses in the background, plus solved counts, best times and
  average times.
- Responsive phone and desktop layouts with touch, mouse and keyboard controls.
- Offline play with local saves and statistics; no account required.

## How to play

Choose a board size. On an N×N board, place the numbers **1 through N** exactly
once in every row and column. The numbers in each outlined cage must produce its
labelled target using addition, subtraction, multiplication or division. For
subtraction and division, use the larger number first. A cage with no operator
shows the value of its single cell.

Select a cell, then use the number buttons or your keyboard. Toggle pencil notes
to keep track of candidates. Returning to the menu keeps your progress.

| Key | Action |
| --- | --- |
| `1`–`9` (within the board's range) | Enter or toggle a value |
| Arrow keys | Move the selection |
| `N` | Toggle pencil notes |
| `Delete` / `Backspace` | Clear the selected cell |
| `Ctrl+Z` / `Cmd+Z` | Undo |
| `Ctrl+Y` / `Cmd+Y`, or `Ctrl+Shift+Z` / `Cmd+Shift+Z` | Redo |
| `Esc` | Return to the menu |

## Puzzle generation

Generation runs in a background isolate to keep the interface responsive:

1. Create a randomized Latin square, with each number appearing once per row
   and column.
2. Group adjacent cells into cages and assign arithmetic targets.
3. Search for solutions. If uniqueness cannot be proved, split cages and repeat
   until exactly one solution is proved. A search that reaches its limit is
   never accepted as proof of uniqueness.

## Development

Use the [Flutter SDK](https://docs.flutter.dev/install) and the platform tools for
Android, Windows or iOS. Development and verification used **Flutter 3.50.1** and
**Dart 3.14.0**.

```sh
flutter pub get
flutter analyze
flutter test
flutter run
```

The 41 tests cover puzzle generation and uniqueness, saved progress, statistics,
undo/redo, startup and lifecycle behavior, and phone and desktop layouts.
Android and Windows builds have been verified.

### Android

Install the Android SDK and Flutter's Android prerequisites, then build a debug
APK:

```sh
flutter build apk --debug
```

Output: `build/app/outputs/flutter-apk/app-debug.apk`.
For distribution, configure your own signing key and run
`flutter build apk --release`.

### Windows

Install Visual Studio with the **Desktop development with C++** workload:

```sh
flutter build windows --release
```

Distribute the complete `build/windows/x64/runner/Release/` directory, including
its DLLs and `data/` folder. PowerShell helpers are also available in
[`scripts/`](scripts/).

### iOS

The iOS project is included, but has not yet been built or tested on a Mac.
Building and signing require macOS, Xcode and Flutter's iOS prerequisites:

```sh
flutter build ios --no-codesign
```

For device installation, open `ios/Runner.xcworkspace` in Xcode and configure
your signing team.

## Source layout

| Path | Contents |
| --- | --- |
| `lib/game/` | Pure Dart puzzle generator, solver and game history |
| `lib/app_controller.dart` | Background generation, lifecycle, saves and statistics |
| `lib/ui/` | Flutter screens, controls and cage rendering |
| `test/` | Game logic, persistence, startup and UI tests |

## License

[MIT](LICENSE).
