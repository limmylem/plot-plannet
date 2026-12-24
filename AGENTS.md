# Plot Planet: rules for AI agents

Read `PLAN.md` fully, then `PROGRESS.md`, before writing any code.
Work on one milestone only, the one the person names.

## Rules (from section 1 of the plan)

1. Build one milestone at a time, in the order in section 11. Do not start the next one until
  every test passes.
2. Read this whole plan before writing code. If two parts conflict, stop and ask.
3. Keep all game numbers in data files, never typed into scripts. Every number here is a
  starting value for playtesting.
4. The host decides everything that matters: money, items, damage, plots and building.
  Clients only send requests.
5. Single player runs as a host with nobody else connected, so there is only one version of
  the code.
6. Write an automated test for every rule that touches money, items, saving or ownership.
7. Use simple placeholder shapes until a milestone works, then improve the look.
8. Never add a feature that isn’t in the current milestone. Put ideas in `IDEAS.md` .
9. After each milestone, update `PROGRESS.md` with what works, what doesn’t and how to
  test it.
10. Keep old saves loading. Every save file carries a version number and gets upgraded
  when the format changes.

## Working in this repo

- Engine: Godot 4.7.2. Tests: GUT 9.7.1, in `addons/gut` (don't edit it).
- Run all tests: `tools/run_tests.sh`, or `tools\run_tests.bat` on Windows.
  They must pass before every commit. Make one commit per finished task.
- The game ships on Windows and Mac. Any add-on must support both.
- Export: `tools/export_windows.sh` (or `.bat`) and `tools/export_macos.sh`. Then prove each build
  works by running it with `-- --smoke-test`, which opens every screen and exits with 0.
- Every variable, parameter and return value needs a type. Untyped code won't compile.
- A script error only prints a message in the editor, but can close the exported game. Never keep a ray
  hit or a node between frames without checking that it still exists.
- Data files in `data/` are JSON with a `format` number. Read them with `DataFile.load_dict`.
- Tests go in `tests/<system>/test_<name>.gd`.
