# Progress

## Milestone 0: Set up — built, still to be run on Windows and Mac

| Done when | Status |
| --- | --- |
| The game opens and closes with no errors | Passes on Linux (menu, test world, menu, quit) |
| One command runs all tests | Passes on Linux with `tools/run_tests.sh`: 16 tests |
| A Windows `.exe` and a Mac app can be exported and run | Both export, and their packed contents run in the Linux engine. **Not yet run on Windows or Mac** |

### What works

- Main menu with a test world and a quit button; Esc returns to the menu.
- The test world is ground, sky and one marker block, all set in `data/test_world.json`.
- Test runner that also fails when a script doesn't compile.
- Windows and Mac exports (Apple silicon and Intel), without the tests or test tool inside.

### Not checked yet

- Launching `PlotPlanet.exe` on Windows, and the Mac app on a Mac.
- `tools\run_tests.bat` and `tools\export_windows.bat`.
- The Forward+ renderer. Only the OpenGL renderer could be used where this was built.

### How to test it yourself

1. Follow `README.md` to open the project in Godot and press F5.
2. Open the test world, press Esc, then choose Quit.
3. Run `tools\run_tests.bat`. It should end with "All tests passed!".
4. Run `tools\export_windows.bat`, then open `exports\windows\PlotPlanet.exe`.
   On a Mac, use the commands in `README.md`, then unzip and open the app.

### Decisions

- Godot 4.7.2, not 4.8, because the newest GUT release (9.7.1) targets 4.7.
- Mac was added on request; the original plan was Windows only. The voxel terrain add-on (1.7)
  includes Mac builds.
- The Mac app isn't notarized. That needs a paid Apple developer account.

## Next: Milestone 1, World and walking

Prove the voxel terrain add-on in an exported `.exe` first. Everything else depends on it.
