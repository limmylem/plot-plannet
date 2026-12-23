# Progress

## Milestone 0: Set up — built, one check left on Windows

| Done when | Status |
| --- | --- |
| The game opens and closes with no errors | Passes on Linux (menu, test world, menu, quit) |
| One command runs all tests | Passes on Linux with `tools/run_tests.sh`: 16 tests |
| A Windows `.exe` can be exported and run | Exports, and its packed contents run in the Linux engine. **Not yet run on Windows** |

### What works

- Main menu with a test world and a quit button; Esc returns to the menu.
- The test world is ground, sky and one marker block, all set in `data/test_world.json`.
- Test runner that also fails when a script doesn't compile.
- Windows export, without the tests or test tool inside.

### Not checked yet

- Launching `PlotPlanet.exe` on Windows.
- `tools\run_tests.bat` and `tools\export_windows.bat`.
- The Forward+ renderer. Only the OpenGL renderer could be used where this was built.

### How to test it yourself

1. Follow `README.md` to open the project in Godot and press F5.
2. Open the test world, press Esc, then choose Quit.
3. Run `tools\run_tests.bat`. It should end with "All tests passed!".
4. Run `tools\export_windows.bat`, then open `exports\windows\PlotPlanet.exe`.

### Decisions

- Godot 4.7.2, not 4.8, because the newest GUT release (9.7.1) targets 4.7.

## Next: Milestone 1, World and walking

Prove the voxel terrain add-on in an exported `.exe` first. Everything else depends on it.
