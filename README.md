# Plot Planet

A first-person, low-poly building game for Windows and Mac. The full design is in `PLAN.md`, and what works
so far is in `PROGRESS.md`.

## Open the project

1. Download [Godot 4.7.2](https://github.com/godotengine/godot/releases/tag/4.7.2-stable)
   (standard version, not .NET).
2. In Godot, choose **Import** and pick `project.godot`.
3. Press F5 to play.

## Run the tests

In a Command Prompt in this folder, with your own path to the Godot **console** exe:

```bat
set "GODOT=C:\Godot\Godot_v4.7.2-stable_win64_console.exe"
tools\run_tests.bat
```

On a Mac, in Terminal:

```bash
GODOT=/Applications/Godot.app/Contents/MacOS/Godot tools/run_tests.sh
```

## Export the game

In Godot, choose **Editor > Manage Export Templates** and install the 4.7.2 templates once. Then:

```bat
tools\export_windows.bat
```

The game is written to `exports\windows\`. Keep `PlotPlanet.exe` and the `.dll` file next to it
together, because the terrain needs both.

On a Mac:

```bash
GODOT=/Applications/Godot.app/Contents/MacOS/Godot tools/export_macos.sh
```

The game is written to `exports/macos/PlotPlanet.zip`. It isn't signed with an Apple developer
account, so another Mac blocks it the first time. Try to open it once, then go to
**System Settings > Privacy & Security** and choose **Open Anyway**.

## Check the speed on your computer

This walks across the world by itself for 10 minutes, then shows the frame rate. On Windows, in a
Command Prompt in the game's folder:

```bat
PlotPlanet.exe -- --walk-test
```

On a Mac, in Terminal in the app's folder:

```bash
open "Plot Planet.app" --args -- --walk-test
```

Use `--walk-test=1` for a one-minute version.

To check the speed with 4,000 parts in one chunk, which takes about a minute, use `--build-test` instead.

## Building

Press **B**. The panel at the bottom lists every key. **P** opens shapes, materials and colours. On a
Mac, Cmd works like Ctrl. Parts lock to a grid and to the parts beside them. **G** changes the grid.
Scroll, on a wheel or trackpad, or press the **up** and **down arrows** to change the size, and **Q** for another
side.

## Machines and power

Make a workbench by hand (**Tab**), choose it and press the left mouse to place it. **E** uses a
machine. **L** joins two machines with a power cable, which needs copper wire. A hand crank is the first
source of power: hold **E** to turn it.

## Things that move

Build on the orange side of a joint, a motor or a vehicle stand, then press **E** on it to let it move,
and again to put it back. Press **L** twice for signal wires, from a lever, button, keypad, sensor or
logic part to what it should run. **Q** chooses the input. **E** on a seat sits down.

## Your own items, blueprints and pictures

Place a **design bench**, build on top of it, and press **E** on it to turn that into an item. **K** saves
selected parts (**X**) as a blueprint, places it, sells it, or writes it to a `.plotbp` file. Look at a
blueprint that's being built and press **E** to put in materials. To paint, press **P** in building mode,
choose **Picture** and click a flat side.

## Creative mode

Press **N** to turn it on, or choose it for a new world. It has every item, free building, flying with
**F**, the time of day, places to go, a ready-made kart,
lift and secret door, and a sword, drill, chair and backpack.

## Plots and money

Press **P** to see the plot you stand on, take your free one, and set what others may do there. Look
at the trading post and press **E** to trade. More plots need a claim flag from the trading post.

## Play with friends

Everyone needs the same version. The host chooses **Friends can join my world: Yes**, then opens a
world. The address to share is shown in the chat. Friends type it under **Friend's address** and
choose **Join**. Allow the game through the firewall if the computer asks.

To check co-op on one computer, run the game with `--coop-test`, or `--ride-test` for two players in one
kart. On Windows:

```bat
PlotPlanet.exe -- --coop-test
```

On a Mac:

```bash
open "Plot Planet.app" --args -- --coop-test
```
