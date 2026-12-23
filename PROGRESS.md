# Progress

## Milestone 0: Set up — done

The menu, test runner and exports work. The exported game was confirmed working on the owner's
computer.

## Milestone 1: World and walking — done

The owner confirmed that it runs well on their computer.

| Done when | Status |
| --- | --- |
| The same seed gives the same world twice | Passes, tested in code |
| Walk in a straight line for 10 minutes at 60 FPS with no fall-through | 2,610 m in 10 minutes with no fall-through and no frame over 17 ms, but without drawing anything. It took 4 straight legs, because cliffs, caves and sea block any longer line. The owner says it runs well with graphics on, but no frame rate was noted |
| Digging works and stays after moving away and back | Passes, tested in code by going 700 m away and back |
| The terrain add-on works in the exported `.exe` and Mac app | An exported Linux build passes the smoke test. The owner ran the game on their computer; which system it was wasn't noted, so the other one may be untested |

### What works

- An 8 × 8 km planet made from a seed, with eight biomes, caves, sea and a deep-ocean edge.
- Ground that can be dug anywhere, down to bedrock at -128 m.
- Six kinds of tree. Trees near the player are solid.
- A 24-minute day with 16 minutes of light, sunset, and moonlight.
- Walk, sprint, crouch, jump and swim.

### Decisions

- Godot 4.7.2, not 4.8, because the newest GUT release (9.7.1) targets 4.7.
- Mac was added on request; the original plan was Windows only. The Mac app isn't notarized. That
  needs a paid Apple developer account.
- Voxel Tools 1.7, GDExtension version, with small changes listed in
  `addons/zylann.voxel/PLOT_PLANET_NOTES.md`.
- `VoxelLodTerrain.is_area_meshed` says ground is ready long before it's solid. Always use
  `GameWorld.is_ground_ready`.
- Terrain noise must be `ZN_FastNoiseLite`. Godot's own noise is much slower in the add-on.
- Biomes follow from height, temperature and rainfall, so they never change the ground's shape.

## Milestone 2: Gathering, items and saving — done

The owner confirmed that it works on their computer.

| Done when | Status |
| --- | --- |
| Items can't be duplicated by dropping, saving or quitting at any moment | Passes. Tested with 600 random requests, by stopping a save at every step, and by force-closing a saving program 25 times. Totals never changed |
| Save, quit and load gives back the exact same world | Passes. Time, player, items, drops, plants and every piece of ground around a hole match |
| A damaged save falls back to a backup | Passes for deleted, cut short, empty, changed and zeroed files |

### What works

- Loose sticks, rocks and fibre plants, picked up with E. Trees give 20 wood after 6 hits with an
  axe or 24 by hand. Everything grows back after 3 in-game days, unless its ground is gone.
- Digging needs a pick or shovel and gives 20 units per m³ of ground, or 10 per m³ of ore.
- Eight ores in veins, placed by depth and biome, painted on the ground where they show.
- A backpack with 400 units and 24 slots, nine quick slots, and dropped things that fall and land.
- Crafting by hand: stone axe, pick, shovel, and torches that give light when held.
- Worlds save every 5 minutes, when going to the menu, and when closing the game. The menu lists
  them. Each keeps its newest save and three backups.
- `world/host.gd` is the only place that changes the world. It checks every request.

### Known limits

- A full backpack stops digging. A scoop gives up to about 50 units, so drop some first.
- The campfire and workbench aren't craftable yet. They are placed objects with their own uses,
  so they wait for building and workstations (Milestones 5 and 6).
- Aluminium, lithium, gold, titanium and uranium can be found but need better picks than stone.
- No landmarks, oil, stamina, health or oxygen yet.
- Worlds can't be renamed or deleted in the game. Tools never wear out.
- Models are placeholders.

### How to test it yourself

1. Choose New world. Pick up sticks, rocks and fibre plants with E.
2. Press Tab, make an axe and a pick, and choose them with 1 to 9. Hold the left mouse to use them.
3. Chop a tree, dig, and drop some things from the Tab screen.
4. Close the game from inside the world. Open it again, pick the world from the list, and check that
   everything is as you left it.

### Decisions

- Each save is a whole new folder that gets its real name only when it's complete, so all its files
  always belong together. Every file has a checksum.
- The host copies dug ground into the save data in the same step as it gives out the materials.
- The host rehearses each scoop on a copy of the ground, so it pays for exactly what is removed.
- Extra materials needed for gathering: sand is separate from stone, as in the gathering table.
- Hills aren't a biome, so coal appears wherever the land is at least 18 m high.
- `WorldGen.is_in_vein` and `ground.gdshader` share one formula. Change both together.

## Milestone 3: Co-op — built, needs a check with two real computers

| Done when | Status |
| --- | --- |
| Two copies on one PC can play together, then two PCs | Two copies on one computer pass, tested with `--coop-test`. **Two computers haven't been tried yet** |
| A joining player sees every change made before they arrived | Passes. Dug ground, picked plants and dropped items match exactly |
| A fake request for free items is refused | Passes. All 21 kinds of fake request are refused, and nobody can send messages as the host |
| A disconnected player keeps their items when they return | Passes, in the same place and also through a save and load |

### What works

- Up to 8 players. The host picks "Friends can join my world: Yes" before opening a world. Friends
  type the host's address and choose Join.
- Everyone sees the others move, crouch and hold things, with names above their heads, and sees all
  digging, chopping, picking and dropping as it happens.
- Text chat with Enter.
- `Host.handle` is the only way in for a request, including the host's own. It checks distance, land
  (everyone is allowed until Milestone 4), items, values and speed.
- The host puts back players who move in impossible ways.
- Worlds from Milestone 2 still open. They are upgraded to save format 2.

### Known limits

- Friends on another network can only join if the host's router forwards UDP port 24565.
- The connection isn't encrypted. Only play with people you trust on networks you trust.
- Nothing was tested over a slow or lossy connection.
- Players pass through each other, and other players don't have walking animations.
- When the host leaves, everyone returns to the menu. Friends can't save the world.
- A friend's key is in `user://profile.json`. Losing that file makes them a new player.
- Fresh holes far from the player may not show until someone comes within about 128 m. The add-on
  then reports "Destination block not found", which is harmless.

### How to test it yourself

1. Run the game with `-- --coop-test`. It starts a second copy by itself and shows the result.
2. Open the game twice. In one, choose "Friends can join my world: Yes" and open a world. In the
   other, type `127.0.0.1` and choose Join.
3. Do the same on two computers on one network, with the address shown in the host's chat.
4. Dig, drop and pick things up on both. Leave and join again, and check that the items are kept.

### Decisions

- Joining sends the whole list of changes, then live events. Digs can be repeated or arrive in any
  order without changing the result, so nothing is missed while a player is loading.
- A player proves who they are with a secret key, scrambled differently for each world. The save
  holds only a second scramble of it.
- `core/coop_test.gd` and `core/coop_bot.gd` ship with the game, so any build can be checked.

## Next: Milestone 4, Plots and money
