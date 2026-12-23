# Progress

## Milestone 0: Set up — done

The menu, test runner and exports work. The exported game was confirmed working on the owner's
computer.

## Milestone 1: World and walking — done

The owner confirmed that it runs well on their computer.

| Done when | Status |
| --- | --- |
| The same seed gives the same world twice | Passes, tested in code |
| Walk in a straight line for 10 minutes at 60 FPS with no fall-through | 2,610 m in 10 minutes with no fall-through and no frame over 17 ms, but without drawing anything. It took 4 straight legs, because cliffs, caves and sea block any longer line. **Frame rate with graphics on still needs a real graphics card** |
| Digging works and stays after moving away and back | Passes, tested in code by going 700 m away and back |
| The terrain add-on works in the exported `.exe` and Mac app | An exported Linux build passes the smoke test. The Windows and Mac exports include the add-on, but **haven't been run yet** |

### What works

- An 8 × 8 km planet made from a seed, with eight biomes, caves, sea and a deep-ocean edge.
- Ground that can be dug anywhere, down to bedrock at -128 m.
- Six kinds of tree. Trees near the player are solid.
- A 24-minute day with 16 minutes of light, sunset, and moonlight.
- Walk, sprint, crouch, jump and swim. Left mouse digs. Esc goes back to the menu.
- The host checks every dig for reach, valid numbers, bedrock and speed.

### Known limits

- Going back to the menu loses anything dug. Saving is Milestone 2.
- Digging needs no tool and gives nothing. Trees can't be cut, and stay in place if the ground
  under them is dug away. Gathering is Milestone 2.
- Ores and landmarks from section 3 of the plan aren't placed yet.
- No stamina, health or oxygen yet, so sprinting and diving are unlimited.
- Trees and colours are placeholders. Pines have 100 triangles, under the art target of 300.

### How to test it yourself

1. Open the game, type a seed or leave it empty, and choose Play.
2. Walk with WASD, sprint with Shift, jump with Space, crouch with Ctrl, dig with the left mouse.
3. Dig a hole, walk a few hundred metres away, come back, and check it's still there.
4. Run the walk test described in `README.md` and note the frame rate it shows.
5. Play the same seed twice and check that the world is the same.

### Decisions

- Godot 4.7.2, not 4.8, because the newest GUT release (9.7.1) targets 4.7.
- Mac was added on request; the original plan was Windows only. The Mac app isn't notarized. That
  needs a paid Apple developer account.
- Voxel Tools 1.7, GDExtension version, with small changes listed in
  `addons/zylann.voxel/PLOT_PLANET_NOTES.md`.
- `VoxelLodTerrain.is_area_meshed` says ground is ready long before it's solid. Always use
  `GameWorld.is_ground_ready`.
- Terrain noise must be `ZN_FastNoiseLite`. Godot's own noise is much slower in the add-on.
- Dug ground is kept in memory by `VoxelStreamMemory`. Milestone 2 replaces that with files.
- Biomes follow from height, temperature and rainfall, so they never change the ground's shape.

## Next: Milestone 2, Gathering, items and saving
