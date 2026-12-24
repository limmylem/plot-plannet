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

## Milestone 3: Co-op — done

The owner confirmed that it works.

| Done when | Status |
| --- | --- |
| Two copies on one PC can play together, then two PCs | Two copies on one computer pass, tested with `--coop-test`. The owner confirmed that co-op works; whether that was on one computer or two wasn't noted |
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

## Milestone 4: Plots and money — done

The owner confirmed that it works.

| Done when | Status |
| --- | --- |
| Price formula matches hand-worked examples | Passes, 7 examples |
| Buying and reselling can never make a profit from the bank | Passes. Also 4,000 random purchases, sales and deals between three players |
| A visitor can't dig, build or take items on someone's plot | Passes for digging, chopping, picking and dropping, also with two copies of the game. Building comes in Milestone 5 and has to use the same check, `Host.is_allowed` |
| Two players buying the same chunk at once: only one succeeds and only one pays | Passes. The requests were made directly after each other on the host, which is how it handles them |

### What works

- Everyone starts with $1,000 and one free plot: any wild meadow chunk within 12 chunks of the start.
- P shows the plot you stand on. More chunks need a claim flag, $20 at the trading post.
- Chunks next to each other become one plot. Glowing lines show the borders: green for yours, orange
  for others, blue for sale.
- Sell to the bank for 70%, or offer a chunk to other players.
- Rent out a plot. The tenant is a Builder there and pays every in-game day, even when away.
- Blocked, Visitor, Helper, Builder and Co-owner, for everyone or for one player. Blocked players
  are pushed to the border, and put outside after 12 seconds if something is in the way.
- Trading posts at the start and across the map. Prices fall 5% per 100 units sold, down to 40%, and
  recover 10% a day.
- Worlds from earlier milestones still open. Everyone in them gets $1,000 and a free plot.

### Known limits

- Helper does nothing extra yet, because there are no machines or chests.
- Selling and renting to others needs the buyer to stand on the plot. The map and phone come later.
- The bank and loans need a phone, so there is only cash.
- In a world from an earlier milestone, a trading post can stand over a hole dug before.
- A sale works per chunk, but renting works for the whole plot.
- The Windows and Mac builds were exported but not run.

### How to test it yourself

1. Open a world, walk to a meadow you like, press P and take your free plot.
2. Gather some wood and sell it at the trading post beside the start. Buy a claim flag.
3. Hold the flag on the chunk next to your plot, click, and buy it. The line between them goes away.
4. Sell a chunk to the bank and check that you get 70% back.
5. With a friend: let them try to dig on your plot, then make them Builder, then Blocked.

### Decisions

- Money is counted in whole cents, so rounding never makes or loses any.
- Not in the plan, so chosen here: sand pays $0.20; biome prices are swamp 0.8, desert and snow 0.9,
  meadow and forest 1.0, jungle 1.1, mountains 1.2, coast 1.5; the trader sells wood, stone, fibre,
  clay, sand and claim flags. All of it is in `data/economy.json` and `data/materials.json`.
- Richness is 1.0 at $7,400 of ore, which a typical meadow has, so an average meadow costs about $400.
- When players sell a chunk to each other, the bank later pays 70% of the lower of what the owner
  paid and what the bank first got. Otherwise friends could make money out of nothing.
- When plots with different permissions merge, the stricter ones win.
- An owner who sends a tenant away pays back that day's rent.
- Nobody can dig within 11 m of a trading post.

## Milestone 5: Free building — done

The owner confirmed that it works, then asked for parts to lock together better. That is done under
Milestone 6, below.

| Done when | Status |
| --- | --- |
| A new player can build a small house within 15 minutes | The owner says it works, but no time was noted. A test builds a floor, four walls, a doorway and a roof with the real tools in 7 clicks |
| 4,000 parts in a chunk still runs at 60 FPS | **Needs a real graphics card.** Run `--build-test`. Without drawing, it runs at 145 FPS, and a change in a full chunk takes the host 8 ms |
| Materials used and returned always match | Passes, also over 100 random edits, falling, undo and co-op |
| 100 undos and redos leave the build unchanged | Passes. Parts, welds and materials are exactly the same |

### What works

- 13 basic shapes, plus outlines you draw yourself and pull or spin. 5 cm to 8 m per side.
- Place, remove, resize, turn (90° to start with, or 45°, 15°, 1° or freely), snap, mirror, select, copy, paste, undo, redo,
  paint, change material, and cut holes with any shape.
- 1 m³ costs 20 units. Removing gives everything back, and so does cutting a hole.
- Parts that touch are welded. Whatever loses its connection to the ground falls as one piece, also
  when the ground is dug away. Undo puts it back up.
- The panel in build mode shows cost, mass, what's wrong and how full the chunk is.
- Building works in co-op with the same land rules as digging: Builder level on plots, everyone on
  wild land.
- Worlds from earlier milestones still open. They are upgraded to save format 4.

### Known limits

- Painting pictures on faces isn't built. The plan doesn't list it under Milestone 5.
- Taking a fallen piece apart can't be undone. Its materials do come back.
- Fallen pieces collide as if holes cut in them were filled.
- Fallen pieces can't be welded to a build again.
- At most 16 cuts in one part, and 500 parts in one paste.
- The host doesn't check yet whether a friend walks through a wall.
- Undo is forgotten when the world closes.
- The Windows and Mac builds were exported but not run.

### How to test it yourself

1. Open a world, gather or buy wood, take your free plot and press B.
2. Place a floor, press 2 for plates, and put walls on it. R turns them.
3. Press C, look at a wall and click to cut a doorway.
4. Press P for shapes, materials and colours. Choose "Drawn: pull" and draw something.
5. Remove the only thing that holds something up. Then press Ctrl+Z.
6. Press F to fly over your plot, X to select, Ctrl+C and Ctrl+V to copy.
7. Run the game with `-- --build-test`.

### Decisions

- Every edit is "take these parts away, add these", and all of it happens or none of it. Painting,
  cutting, pasting and undo all use that one path in `build/build_host.gd`.
- Part prices are worked out by the host from the exact volume and rounded up to a whole unit.
- Parts weld within 2 cm, and count as on the ground within 15 cm.
- Not in the plan, so chosen here: C cuts, Q changes the side that the wheel resizes, P opens the
  building window in build mode, and density of each material (`data/materials.json`).
- Ctrl doesn't crouch in build mode, because it's also used to copy and undo.

## Milestone 6: Crafting and power — done

The owner confirmed that it works.

### 0.6.1: a crash fixed

The game closed when build mode asked about a fallen part that was already gone, for example after
opening build mode again. Versions 0.5.0 and 0.6.0 both did this. The same crash was brought about
on purpose in exported Linux builds of both, and 0.6.1 survives it. A test covers it.

| Done when | Status |
| --- | --- |
| Every recipe can be reached from an empty start (test this with code) | Passes. A test starts with nothing and works out what can be gathered, dug and made until every recipe, material and machine is reached |
| Power made always equals power used plus stored and wasted | Passes, over 3,000 steps in a network that keeps changing, and for 5,000 random mixes of power |

### Locking parts together (asked for by the owner)

- Turning goes in steps of 90° to start with, and is exact. P has 45°, 15°, 1° and free.
- What you place lines up with the part beside it: edges level, walls flush at the outside of a
  corner, and bottoms at the same height, also on uneven ground.
- It also takes over the angle of that part, so a room at 30° closes as neatly as a straight one.
- White lines show the grid where you look. The grid starts at 0.5 m; G changes it or turns it off.
- Tested with 12 rooms of four walls, aimed at carelessly on open ground. Every one is exactly
  4 × 4 m on the outside.

### What works

- Six stations: workbench, furnace, machine workshop, arc furnace, refinery and electronics lab,
  besides your hands. They work through a queue, also while you're away, but only while the world is
  open. A bigger closed room makes them up to 25% faster.
- New materials: brick, glass, rubber, steel, oil, plastic and silicon. Rubber comes from the tall
  kapok trees in the jungle, oil from a pump on a dark puddle in a desert or swamp.
- Iron and steel tools. They work faster, iron picks dig tier 2 ore and steel picks tier 3.
- Power from a hand crank, coal, sun, wind and water. Batteries. L joins machines with a cable, which
  costs 1 copper wire per metre, up to 20 m.
- Doors, lamps, campfires, and chests for 1,200 units and 24 kinds of item.
- Machines are parts: they can be resized, turned, copied, undone, and they fall.
- Machines say what's wrong, like "No power. It needs 200 W".
- Shift + E on a door lets everyone use it. On other machines it lets your helpers use them.
- Worlds from earlier milestones still open. They are upgraded to save format 5.

### Known limits

- A machine has to be emptied before it can be removed.
- Removing a battery loses the energy in it. Removing a generator loses the coal that's burning.
- Water wheels only work in the sea, because there are no rivers.
- Wheels, axles, processors, screens and antennas can be made, but do nothing until later
  milestones. Aluminium, titanium and uranium have no recipes yet either.
- The design bench (Milestone 8), fabricator and quantum forge aren't built, because what they make
  belongs to later milestones.
- Cables hang through walls and other things.
- At most 24 lamps and fires near you give real light at once.
- The Windows and Mac builds were exported but not run.

### How to test it yourself

1. Press B, then 2, and put four walls around you. Press R before each next one.
2. Make a workbench by hand (Tab). Choose it in a quick slot, press the left mouse to start placing
   and again to place it. Press E to use it.
3. Make an iron pick, a furnace, a hand crank and a machine workshop.
4. Make copper wire. Press L, click the crank and then the workshop. Hold E on the crank.
5. Make a lamp and a door, and light up your room at night.

### Decisions

- Not in the plan, so chosen here: the arc furnace and refinery as stations, and the hand crank as
  the first source of power. Without it the machine workshop, which makes the other generators, could
  never start.
- Free power is used first, then batteries, and coal only burns for what's still missing.
- With too little power, everything runs slower by the same share.
- All the numbers are in `data/items.json`, `data/recipes.json` and `data/power.json`.

## Milestone 7: Things that move — done

The owner confirmed that it works.

| Done when | Status |
| --- | --- |
| A player can build a drivable kart, a lift and a secret door | Passes. A kart was also built and driven with only simulated keys and mouse. N, "Kart", "Lift" or "Secret door" puts one in front of you |
| Two players in one vehicle both see smooth movement | Passes with two copies on one computer, `--ride-test`. Each drives once and every frame's speed is compared with the frames around it: none jumped. **Not tested over a real network** |
| A looped wire never freezes the game | Passes. A loop takes one step per update, 20 times a second. 1,000 logic parts in one loop take about 7 ms per update |

### What works

- Joints: hinge, slider, piston, motor, axle, ball joint, spring, rope and vehicle stand. The orange
  side moves, and what you build on it moves along. What a joint moves is centred on it.
- E on a joint lets it move, and E again puts everything back exactly where it was built.
- Wheels, seats and steering wheels. The seat closest to a steering wheel drives; others are for
  passengers. A stand with a power cable charges the vehicle on it.
- Signal wires: press L twice. Levers, buttons, keypads with a code, nine kinds of sensor, and logic
  parts (and, or, not, compare, add, multiply, random, counter, timer, memory, switch).
- Signals run motors, pistons, sliders, wheels, doors, lamps, pumps and coal generators.
- Conveyors carry people and things, empty the chest they start at and fill the one they lead to.
- Worlds from earlier milestones still open. They are upgraded to save format 6.

### Creative mode (asked for by the owner)

- Choose it for a new world in the menu, or press N in any world. Only the host turns it on or off.
- Free building, every machine in the building window, any item, money, digging with your hands,
  flying anywhere with F (Shift is faster), time of day, places to go, and free power.
- Everything else follows the normal rules. Turning it off keeps what you took and built.

### Known limits

- Something that moves can't be changed. Press E on its joint first, to put it back.
- What hangs from a joint passes through what stands around it, so that doors always fit. It does
  bump into loose things and pushes players.
- Friends who stand on something fast, instead of sitting, can be put back by the host.
- At most 40 things can move at once, and joints on joints go 8 deep.
- The Windows and Mac builds were exported but not run.

### How to test it yourself

1. Make a new world with creative mode on. Press N and choose Kart. Press E on the seat. Drive with
   W A S D, brake with Space, get out with E.
2. Press N and choose Lift. Stand on it and press E on the lever.
3. Press N and choose Secret door. The code is 1234. Stay close: it closes when nobody is near.
4. Build your own kart: B, then a vehicle stand, a floor on its orange side, wheels on the sides,
   a seat, a steering wheel in front of it, and a battery. Press E on the stand.
5. Join a friend and drive together, or run the game with `-- --ride-test`.

### Decisions

- Everything that hangs from one joint is worked out by the host. Friends get its place 20 times a
  second and see it 0.12 seconds late, which is what makes it smooth.
- The host shows moving things between two physics steps, so that they're smooth on every screen.
- The machines of one vehicle share power without cables.
- Not in the plan, so chosen here: the vehicle stand, and that things go back when you press E again.
- Numbers are in `data/moving.json`, `data/items.json` and `data/power.json`.

## Milestone 8: Custom items and blueprints — built, waiting for the owner to play it

| Done when | Status |
| --- | --- |
| A sword, drill, chair and backpack can all be designed and used | Passes. All four are built on a bench, made and used in tests |
| Saving and placing a blueprint gives an identical build | Passes. The secret door, with its cables, wires, settings and moving wall, comes out the same after being turned a quarter |
| Broken or huge blueprint files are refused without a crash | Passes for 36 kinds of bad content, 300 randomly damaged files, too many parts and too many bytes |

### What works

- A design bench, made at a workbench. Build on top of it in building mode, where steps are 5 cm. Its
  window (E) says what the parts become and how good that is, and makes the item.
- Swords and other cutters chop trees, drills dig with energy from cells, chairs can be placed and sat
  on, and bags give more room when worn. Friends see all of them.
- Things made at the bench wear out and drills run empty. The bench mends and charges them.
- Blueprints (K): save what's selected, place it as a ghost, put in materials with E, and it builds
  itself. What wasn't used comes back when it's stopped with Shift + E.
- Selling copies for a price, with the creator's name on them forever, and a lock against selling on.
- `.plotbp` files to send to friends.
- Pictures of 256 × 256 pixels on any flat side: brush, line, fill, text and eraser.
- Creative mode gives a ready-made sword, drill, chair and backpack.
- Older saves open. The save format is now 7.
- Since 0.8.1, sizes also change with a Mac's trackpad or Magic Mouse, and with the up and down arrows.

### Known limits

- A sword's or hammer's damage is only shown. Barrels and triggers wait for fights too.
- The lock stops selling and sharing a design. It can't stop someone who has built it from selecting
  the parts and saving them as their own.
- The Windows and Mac builds were exported but not run.
- Codes of keypads are never in a blueprint, so a new one has to be set.
- Running machines have to be put back before they can be saved.
- A blueprint from a file has only its creator's name, so its creator counts as a stranger too.
- To sell a painting, paint a part, make it into an item on the bench, and offer its design.

### How to test it yourself

1. Turn on creative mode (N) and take the four ready-made items. Chop a tree, dig, sit down, and wear
   the backpack by clicking it and then the place under "On your back" (Tab).
2. Take a design bench, place it, and press B. Build something on it with the shapes under "Parts of
   items" (P). Press B, look at the bench and press E to make it.
3. Build a small house. Press X, click its parts, press K and save it. Choose "Place it".
4. Turn creative mode off, place it again, and bring materials to it with E.
5. In building mode choose Picture (P) and click a wall.
6. Save a blueprint as a file, delete it, and open the file again.

### Decisions

- An item's or blueprint's id comes from everything in it, so it can never change afterwards and all
  computers agree on it. A new version of a design is a new one.
- Blueprints that are being built belong to the host's world and follow the same rules as building by
  hand, part by part.
- A buyer also gets the designs of the items in a blueprint, or they could never finish it.

## Next: Milestone 9
