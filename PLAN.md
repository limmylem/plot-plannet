# Plot Planet: full build plan

Dec 23, 2026 · liam

## 1. The game on one page

Plot Planet is a first-person, low-poly building game for PC. You start with $1,000 and one
empty plot in a procedurally generated world, and you can build anything you can design: a
house, a phone, a go-kart, a shop, a robot, a rocket.

**The one rule for every decision:** if a feature makes building more free and more fun, it goes
in. If it gets in the way of building, it gets cut or simplified.

### What the player does

1. Gather wood, stone and ore by hand.
2. Shape those materials into parts and build things from them.
3. Add machines, power, logic and code so builds do real work.
4. Save builds as blueprints to reuse, share or sell.
5. Open a business that NPCs and friends visit.
6. Spend the money on more chunks, better machines and skills.
7. Build a rocket, reach other planets and bring back rare materials.
8. Use those materials to make the most advanced things in the game.

### Fixed decisions

| Topic | Decision |
| --- | --- |
| Platform | Windows PC and Mac, keyboard and mouse. No VR, no mobile, no companion app. |
| Camera | First person |
| Players | Single player, or co-op with friends (1 to 8, one player hosts) |
| Art | Low-poly with good lighting and decent detail |
| World | One procedurally generated world per planet. A chunk is a plot. |
| Start | $1,000, one free plot, empty hands. Everything else is made or bought. |
| Roads and laws | None. Players can build their own paths and roads. |
| Portals | None in V1. The whole world is connected, so you walk, drive or fly. |
| Real money | No in-app purchases, NFTs or real crypto |
| Betting | In-game money and items only, never real cash |
| Endgame | Rockets, a small solar system, rare ores, top-tier technology |

### Key features that must be in V1

- Procedural world with biomes, caves and day and night
- Chunks you can buy, sell, merge and share
- Free-form building with resizable parts, joints, power and logic
- Custom items: tools, weapons, phones and vehicles built from parts
- Blueprints you can save, share and sell
- Gathering, crafting, farming and cooking
- Businesses with NPC customers and staff
- Combat with animals and night monsters
- The full skill tree with prestige
- Player-built rockets and five other planets
- Co-op with friends

### Rules for the AI building this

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

## 2. Tech setup

Build it in Godot. It’s free, its project files are plain text that an AI can read and edit, and it
runs automated tests from the command line.

| Need | Choice | Why |
| --- | --- | --- |
| Engine | Godot, latest stable (4.6 or newer) | Free, with no royalties |
| Language | GDScript, with types on everything | The terrain add-on works poorly with C# |
| Physics | Jolt | Default for new 3D projects in Godot 4.6 |
| Terrain | Voxel Tools for Godot, GDExtension version | Smooth, diggable terrain with distance detail |
| Multiplayer | Godot’s built-in multiplayer; direct connection first, Steam lobbies later | Friends join by invite, no servers to pay for |
| Tests | GUT (Godot Unit Test) | Runs without opening the game |
| 3D models | Blender, or models built from the game’s own parts | Low-poly suits both |
| Version control | Git, one commit per finished task | Lets you undo anything the AI breaks |

The GDExtension version of the terrain add-on needs Godot 4.4.1 or later, and is less tested
than the custom-engine version. Milestone 1 has to prove it works before anything is built on
top. If it fails, switch to the custom-engine version.

### Folder layout

```
plot-planet/
  AGENTS.md        rules from section 1, read by the AI every session
  PLAN.md          this document
  PROGRESS.md      what is done and what is broken
  data/            materials, parts, recipes, crops, creatures,
                   skills, planets, prices (all JSON)
  core/            saving, events, money, items, IDs
  net/             hosting, joining, requests, syncing
  world/           generation, chunks, biomes, ores, plants, time
  plots/           ownership, prices, permissions
  build/           shapes, parts, joints, wires, blueprints
  script/          PlotScript reader and runner
  player/          movement, inventory, tools, health
  life/            animals, monsters, NPCs, customers
  business/        shops, staff, reputation
  skills/          XP, tree, prestige
  space/           rockets, flight, planets
  ui/              menus, HUD, phone and computer apps
  assets/          models, sounds, fonts, shaders
  tests/           one folder per system
```

### Who is in charge

The host’s game holds the real state. A client never says “I now have 50 wood”; it says “I hit
this tree”. The host checks the request and tells everyone the result.

Every request goes through the same five checks:

1. Is the player close enough?
2. Are they allowed to do this on this plot?
3. Do they have the items, money or skill?
4. Are the numbers valid?
5. Are they sending requests too fast?

Movement is the exception. Each player moves instantly on their own screen, and the host
corrects impossible positions.

### Saving

- Save the world seed plus the changes, never the whole terrain.
- Use one file per 8 × 8 chunks per planet, plus one file each for players, money, plots and
  blueprints.

- Autosave every 5 minutes, on quit and before any large purchase.
- Write to a temporary file first, then swap it in. Keep the last three backups.
- Joining friends keep their character inside that host’s world, so nobody can bring in
  cheated items.

### Speed targets

The game should hold 60 FPS at 1080p on a mid-range PC (GTX 1660 or similar, 16 GB
RAM), with full detail to 128 m and simplified terrain to 768 m. Terrain, meshes and saving
run on background threads. No single frame may take longer than 50 ms while exploring.

## 3. World, plots and planets

Each planet is one seeded, procedurally generated map divided into square chunks. Every
chunk can be owned, so the wild and the plots are the same place.

### World basics

| Setting | Value |
| --- | --- |
| Chunk (one plot) | 64 × 64 m, from bedrock to sky |
| Home planet | 128 × 128 chunks, about 8.2 × 8.2 km |
| Other planets | 64 × 64 chunks, about 4.1 × 4.1 km |
| Terrain | Smooth voxels at 1 m resolution, diggable everywhere |
| Depth | 128 m below sea level, then unbreakable bedrock |
| Map edge | Deep ocean on the home planet, impassable mountains on the others |
| Full day | 24 real minutes: 16 of daylight, 8 of night |

Planets are flat maps, not round balls. Round planets make building, plots and saving far
harder and add little on the ground.

### How the world is generated

Run these steps in order, all from the world seed, so the same seed always gives the same
world.

1. **Height:** large noise for oceans and continents, medium noise for hills, ridged noise for
  mountains.
2. **Climate:** two more noise maps for temperature and rainfall.
3. **Biome:** look up height, temperature and rainfall in the biome table. Blend over 24 m at
  the borders.
4. **Caves:** 3D noise for tunnels, plus a few large caverns below 40 m.
5. **Ores:** veins placed by depth and biome.
6. **Surface:** trees, rocks, plants and animals from each biome’s spawn table.
7. **Landmarks:** about one per 150 chunks, never within 5 chunks of the start.

### Home planet biomes

| Biome | Good for | Watch out for |
| --- | --- | --- |
| Meadow | Flat land, easy farming, starting area | Few ores |
| Forest | Lots of wood, mushrooms, animals | Hard to clear |
| Jungle | Rubber, fruit, rare plants | Dense, tough animals |
| Desert | Sand, oil, strong solar power | No crops without irrigation |
| Snow | Ice, wolves for hide | Slow crop growth |
| Mountains | Iron, coal, copper, lithium, titanium | Steep, little flat land |
| Swamp | Clay, fibre, oil | Slow movement, more monsters |
| Coast and islands | Fish, sand, holiday businesses | Needs a boat |

### Owning chunks

- Your first chunk is free. You pick it from any unowned meadow chunk near the spawn
  point.

- Buy a chunk by standing in it and using a **claim flag** ($20 at the trading post), or from
  the map once you own a phone.

- Side-by-side chunks with the same owner merge automatically into one plot. Borders
  vanish and builds can cross them.

- You can own chunks that don’t touch.
- Nobody can build, dig or take things on your plot without permission.

**Price of an unowned chunk:**

```
price = 400 × biome × richness × 1.12 ^ (chunks you own)
```

`biome` runs from 0.8 (swamp) to 1.5 (coast). `richness` runs from 0.8 to 2.0, based on the
ore underneath. The free first chunk doesn’t count in the power, so your first purchase in an
average meadow costs $400.

**Selling:** sell back to the bank for 70% of what you paid (the free chunk sells for $0), or list it
for any price to other players. A sale includes everything built on it unless you pack your
builds into blueprints first.

### Permissions

Set these per plot, for each friend or for everyone:

| Level | Can do |
| --- | --- |
| Blocked | Cannot enter; pushed gently to the border |
| Visitor | Walk around, use doors marked public, buy from shops |
| Helper | Also use machines and chests you mark as shared |
| Builder | Also build, dig and place items |
| Co-owner | Everything except selling the plot |

The default is Visitor. A plot can also be **rented**: the tenant gets Builder rights and pays
automatically each in-game day.

### Unowned land

Anyone can gather, dig, hunt and place temporary camps on unowned chunks. Trees and
plants grow back after 3 in-game days. Ore never grows back, but digging elsewhere always
finds more. Camps on unowned land have no protection.

### Landmarks

Landmarks can’t be bought at first. Each has a quest, and the first player to finish it may buy
that landmark chunk.

| Landmark | What’s there |
| --- | --- |
| Trading post | One at spawn, others across the map; sells basics and buys goods |
| Old workshop | A broken machine to repair, gives a blueprint |
| Ruined tower | Combat floors and a chest at the top |
| Crystal cavern | Rare crystals guarded by a boss |
| Crashed probe | Starts the rocket story |

## 4. Building anything

This is the most important system in the game. “Make anything” works because everything
is built from five layers that stack: **shapes → working parts → joints → logic → code**. The
game never checks what a build is meant to be; it works out what it does from its parts.

### Layer 1: Shapes

| Shape | Used for |
| --- | --- |
| Block, plate, beam | Walls, floors, frames |
| Wedge, corner wedge | Roofs, ramps, car bodies |
| Cylinder, half cylinder, tube | Wheels, pipes, pillars, barrels |
| Sphere, half sphere, cone | Domes, nose cones, decoration |
| Arch, curve | Doorways, tracks |
| Draw your own: pull | Draw a 2D outline of up to 24 points and pull it into a solid |
| Draw your own: spin | Draw half an outline and spin it into a bowl, vase, wheel or nozzle |

Every shape can be:
  resized from 0.05 m to 8 m on each side
  rotated in 15° steps, 1° steps or freely
  snapped to a grid of 1 m, 0.5 m, 0.25 m, 0.1 m or 0.05 m, or placed with no snapping
  made of any material you own, in any colour, with a matte, gloss, metal, glass or glowing
  finish
  used to cut a hole in another shape

**Cost:** 1 m³ of any shape uses 20 units of its material. A 4 × 3 × 0.1 m wooden wall is 1.2 m³,
so it costs 24 wood. Hollow shapes only pay for the solid part. Removing a part gives back
100% of its material, so experimenting is free.

### Layer 2: Working parts

These do things. They’re crafted at a workbench, then placed and scaled within limits.

| Group | Parts |
| --- | --- |
| Power | Hand crank, solar panel, wind turbine, water wheel, coal generator, battery, nuclear reactor, fusion core |
| Movement | Motor, wheel, propeller, thruster, piston, rocket engine, hover pad |
| Control | Seat, steering wheel, lever, button, keypad, touch screen, remote |
| Sensors | Distance, touch, light, weight, player, item, speed, height, timer |
| Output | Lamp, speaker, screen, sign, siren, particle emitter |
| Items and fluids | Chest, conveyor, item arm, sorter, pipe, pump, tank, vending slot, till |
| Making | Furnace, saw, press, assembler, 3D printer, oven, stove, mixer |
| Electronics | Circuit board, processor, memory, antenna, camera |
| Handheld | Grip, blade edge, hammer face, drill bit, barrel, trigger, energy cell |
| Farming | Sprinkler, planter, harvester arm, feeder, seed merger |

### Layer 3: Joints

| Joint | Example |
| --- | --- |
| Weld | Fixed together (the default when parts touch) |
| Hinge | Doors, lids, robot elbows |
| Slider | Lifts, drawers, sliding doors |
| Axle | Wheels, fans, gears |
| Ball joint | Trailers, robot shoulders |
| Spring | Suspension, trampolines |
| Rope | Cranes, swings, bridges |

**Falling:** a part must connect to the ground through welded parts. Cut that connection and
the loose section becomes a moving object. There is no other structural stress, so floating-
looking designs are fine as long as something holds them.

### Layer 4: Logic

Players join parts with wires using a wire tool. A wire carries a number, a yes/no, text or an
item count.

- **Logic parts:** AND, OR, NOT, compare, add, multiply, random, counter, timer, memory,
  switch.

- **Power** uses separate, thicker cables measured in watts.
- Logic updates 20 times a second.
- If wires form a loop, that loop runs one step per update, so it can’t freeze the game.

*Example:* player sensor → AND ← keypad correct → piston = a secret door.

### Layer 5: Code (PlotScript)

A processor part runs **PlotScript**, a small, easy language for controlling machines, robots,
screens, phones and NPCs.

```
on start:
    set screen.text to "Welcome!"

on door_sensor.player_enters:
    lamp.on = true
    speaker.play("bell")
    counter = counter + 1
    screen.text = "Visitors: " + counter

every 60 seconds:
    if chest.count("lemonade") < 5:
        phone.notify("Low on lemonade")
```

Build requirements for PlotScript:

- Write a real interpreter: text → tokens → syntax tree → run. **Never** pass player text to the
  game engine’s own scripting, because shared blueprints could then run harmful code.

- Limit each processor to 2,000 steps per update. Over that, it pauses and shows “too
  busy”.

- Scripts can only reach parts wired to their own processor. No files, no internet.
- Errors name the line and explain the fix in plain words.
- Include variables, lists, if/else, loops, functions and events.
- Players who don’t want to type can use **block mode**, which shows the same code as
  drag-and-drop blocks.

### Making custom items

At a **design bench** you build at small scale and save the result as an item you can hold, wear,
sit in or drive. The game works out what it does:

| If a build has… | It becomes… |
| --- | --- |
| A grip + blade edge | A melee weapon or cutting tool |
| A grip + drill bit + motor + energy cell | A power drill |
| A grip + barrel + trigger + energy cell or ammo box | A ranged weapon |
| A screen + processor + antenna + battery, under 0.2 m | A phone |
| A larger screen + processor + memory + power | A computer |
| A seat + control + moving parts | A vehicle |
| Processor + moving parts, no seat | A robot |
| Sealed cabin + rocket engine + tank | A rocket |

Stats come from the design, not a fixed list:

```
melee damage     = edge material power × (0.7 + edge length in m) × quality
swing time (s)   = 0.35 + mass in kg × 0.05
durability       = material strength × solid volume in litres × 10
battery life (s) = stored energy in joules ÷ total watts used
vehicle speed    = found by the physics engine from power, mass and wheel
size
```

Edge length counts up to 1.3 m. Quality is 1.0 normally and rises with skills and better
machines, up to 2.0.

### The building tools

| Key | Action |
| --- | --- |
| B | Open or close build mode |
| Left click / right click | Place / remove |
| R, T, Y | Rotate on each axis |
| Mouse wheel | Resize along the highlighted side |
| G | Change grid size |
| M | Mirror mode |
| X | Box select |
| Ctrl + C, V, Z, Y | Copy, paste, undo, redo (100 steps) |
| F | Fly while in build mode on your own plot |
| P | Paint and materials |
| L | Wire tool |

Build mode must show the material cost, the total mass and any problem (“no power”, “not
connected”) in plain words.

### Painting

Any flat face, canvas or sign can hold a painted picture of 256 × 256 pixels, with brush, line,
fill, text and eraser. Paintings can be framed, sold and shown in museums.

### Blueprints

Select a build and save it as a blueprint with a name, picture and description. Place it later as
a ghost, and it builds itself as you supply materials.

- **Build cost** is always the real materials. A blueprint never creates free items.
- **Selling:** set a design price per copy. The creator’s name stays on it forever.
- **Lock:** a creator can stop buyers from reselling the design, but buyers can always edit
  their own placed copy.

- **Skills:** you can place any blueprint you own, but some working parts need an unlock to
  craft.

- **Sharing outside the game:** export a `.plotbp` file and send it to a friend. Check every
  imported file for size, unknown parts and bad numbers before loading.

```
{
  "format": 1,
  "name": "Lemonade stand",
  "author": "player name",
  "parts": [
    {"id": 1, "shape": "block", "mat": "wood", "size": [2, 1, 0.1],
     "pos": [0, 0.5, 0], "rot": [0, 0, 0], "color": "#F2C94C", "finish":
"matte"},
    {"id": 2, "part": "till", "pos": [0.6, 1.1, 0], "rot": [0, 180, 0]}
  ],
  "joints": [{"type": "weld", "a": 1, "b": 2}],
  "wires": [],
  "scripts": []
}
```

### Limits that keep it running well

| Limit | Target |
| --- | --- |
| Fixed parts per chunk | 4,000 |
| Parts in one moving build | 500 |
| Moving builds active near a player | 40 |
| Logic parts per chunk | 1,000 |
| Processors per chunk | 50 |

Show a friendly meter in build mode. Fixed parts of the same material are joined into one
mesh per 16 m section. Moving builds use one physics body per rigid group, with simple
collision shapes. Builds out of range go to sleep.

## 5. Resources, crafting and farming

Materials set what a build can do. A better material makes the same design lighter, stronger,
sharper or more heat-proof.

### Materials

Prices are what the trading post pays per unit. It sells at three times that price.

| Material | Tier | Found or made | Density kg/m³ | Strength | Edge power | Sells for |
| --- | --- | --- | --- | --- | --- | --- |
| Wood | 0 | Trees | 600 | 10 | 6 | $0.20 |
| Stone | 0 | Digging | 2,500 | 25 | 9 | $0.20 |
| Fibre | 0 | Plants | 300 | 4 | 0 | $0.20 |
| Clay / brick | 0 | Swamps, coast; bake into brick | 1,900 | 22 | 0 | $0.30 |
| Copper | 1 | Shallow veins | 8,900 | 30 | 11 | $1.00 |
| Coal | 1 | Hills, mountains | 1,300 | 5 | 0 | $0.50 |
| Iron | 1 | Veins below 15 m | 7,800 | 45 | 16 | $1.50 |
| Glass | 1 | Sand in a furnace | 2,500 | 12 | 10 | $0.80 |
| Rubber | 1 | Jungle trees | 1,100 | 8 | 0 | $1.20 |
| Steel | 2 | 4 iron + 1 coal → 4 steel | 7,850 | 65 | 22 | $3 |
| Aluminium | 2 | Clay veins below 30 m | 2,700 | 40 | 13 | $3 |
| Plastic | 2 | Oil in a refinery | 1,000 | 15 | 2 | $2 |
| Silicon | 2 | Sand + coal in an arc furnace | 2,300 | 10 | 0 | $4 |
| Lithium | 2 | Mountain and desert flats | 530 | 2 | 0 | $6 |
| Gold | 2 | Deep veins | 19,300 | 12 | 5 | $15 |
| Titanium | 3 | Mountains below 80 m | 4,500 | 80 | 28 | $20 |
| Uranium | 3 | Deep caverns | 19,000 | 35 | 0 | $40 |
| Moonglass | 4 | Pebble | 2,000 | 70 | 32 | $80 |
| Ferrox | 4 | Rusk | 3,000 | 120 | 40 | $100 |
| Cryonite | 4 | Frostholm | 1,500 | 60 | 35 | $140 |
| Biolume | 4 | Mycora | 700 | 55 | 20 | $160 |
| Pyrium | 5 | Cinder | 3,500 | 160 | 50 | $300 |
| Voidstone | 5 | Deep core of Cinder | 100 | 200 | 60 | $1,000 |

### Gathering

| Source | Gives | Tool needed |
| --- | --- | --- |
| Loose sticks and rocks | 1 to 3 wood, stone or fibre | Hands |
| Tree | 20 wood | Axe, or hands at quarter speed |
| 1 m³ of ground | 20 stone, sand or clay | Any pick or shovel |
| 1 m³ of ore vein | 10 ore | Pick at most one tier below the ore |
| Oil spot | 5 oil per second | Pump |

A backpack holds 400 units and 24 item slots. Bigger bags, carts, vehicles and chests carry
more. **Digital chests** (tier 3) share one storage across all chests linked to the same
computer.

### Workstations

| Station | Needs | Makes |
| --- | --- | --- |
| Hands | Nothing | Stone tools, torch, campfire, workbench |
| Workbench | 40 wood, 10 stone | Basic parts, hinges, chests, signs |
| Design bench | 60 wood, 20 iron | Custom items and tools |
| Furnace | 80 stone | Metal, glass, brick |
| Machine workshop | 80 iron, 40 copper, 200 W | Motors, wheels, pistons, generators |
| Electronics lab | 40 steel, 60 glass, 500 W | Circuits, screens, processors, batteries |
| Fabricator | 100 titanium, 20 processors, 5 kW | Rocket parts, hover pads, tier 4 parts |
| Quantum forge | 200 ferrox, 100 cryonite, 50 kW | Tier 5 endgame parts |

A larger workshop room gives up to 25% faster crafting. Quality comes from the player’s
skills, the station’s tier and the materials used.

### Key recipes

| Item | Recipe |
| --- | --- |
| Stone axe or pick | 5 wood, 5 stone, 3 fibre |
| Hinge, wheel axle | 2 iron |
| Copper wire × 10 | 1 copper |
| Small motor | 6 iron, 8 copper |
| Wheel | 4 iron, 6 rubber |
| Solar panel | 6 glass, 4 silicon, 2 copper |
| Battery | 3 lithium, 2 copper, 2 plastic |
| Circuit board | 2 copper, 1 plastic, 1 silicon |
| Processor | 2 circuit boards, 4 silicon, 1 gold |
| Screen | 4 glass, 1 circuit board |
| Antenna | 3 copper, 1 circuit board |
| Phone | Screen, processor, antenna, battery and any case you design |
| Computer | Large screen, processor, 2 memory, any case and a power supply |
| Rocket engine (basic) | 60 steel, 20 titanium, 4 circuit boards, 1 processor |
| Hover pad | 20 ferrox, 10 cryonite, 2 processors |
| Fusion core | 40 pyrium, 30 cryonite, 10 moonglass, 8 processors |

Players who don’t want to craft a phone can buy a plain one at the trading post for $600.

### Farming

Crops grow in tilled soil, need water, and prefer certain biomes. In the right biome they grow
at full speed; elsewhere at half speed unless they’re in a greenhouse.

| Crop | Grow time (days) | Best biome | Used for |
| --- | --- | --- | --- |
| Wheat | 1 | Meadow | Bread, animal feed |
| Tomato, lettuce | 1 | Meadow | Meals |
| Lemon tree | 2, then every day | Coast | Lemonade |
| Potato | 1.5 | Meadow, snow | Chips, fuel |
| Cotton | 2 | Desert edge | Clothes |
| Sugar cane | 2 | Jungle, swamp | Sweets, fuel |
| Berries | 1, then every day | Forest | Juice, dye |
| Glowcap | 3 | Caves | Night vision food |
| Alien crops | 3 to 5 | Other planets | Supercharged food |

### Merging seeds

Put two seeds in a seed merger to make a new one. Every plant has five traits scored 0 to 5:
**yield, speed, flavour, toughness** and **power** (the strength of its food effect).

- Each trait takes a random parent’s score.
- There’s a 15% chance to gain 1 and a 5% chance to lose 1.
- Merging two different crops makes a hybrid that yields both.
- Merging uses up both seeds. Name your hybrid and sell its seeds.

### Animals

Tame animals by feeding them, or buy them at the trading post.

| Animal | Gives |
| --- | --- |
| Chicken | Eggs, feathers, meat |
| Sheep | Wool, meat |
| Cow | Milk, leather, meat |
| Pig | Meat, finds truffles |
| Horse | Riding, pulling carts |
| Dog | Follows you, warns of monsters |

Fed and housed animals breed once every two days. Pens hold at most 20 animals per
chunk.

### Cooking and supercharged food

There is no starvation. Eating gives bonuses, so food is worth making but never a chore. A
meal can hold up to five ingredients, and its effects come from what’s in it. One meal effect
and one drink effect can be active at a time.

| Effect | Typical source | Strength | Lasts |
| --- | --- | --- | --- |
| Extra health | Meat | +20 to +60 | 10 min |
| Faster running | Berries, fruit | +10% to +25% | 8 min |
| More XP | Honey, cake | +5% to +20% | 15 min |
| Night vision | Glowcap | On | 10 min |
| Stronger mining | Potato dishes | +10% to +30% | 10 min |
| High jump, slow fall, invisibility | Alien crops | On | 1 to 5 min |

## 6. Businesses, NPCs and money

Any build can become a business. Place a **till**, set what you sell and open the doors; NPC
customers and friends do the rest. No licence is needed.

### Business types

The game recognises a business by its parts, so players can combine types freely.

| Business | What it needs | Earns from |
| --- | --- | --- |
| Stand | Till + stock | Drinks, snacks, farm goods |
| Shop | Till + shelves | Any item or blueprint |
| Restaurant | Till + kitchen + seats | Meals |
| Arcade | Playable machines | Fee per play |
| Go-kart track | Start gate, checkpoints, karts | Entry fee |
| Sports ground | Goals, hoops, holes or a ring | Entry, spectators |
| Theme park | Moving rides with seats | Fee per ride |
| Hotel | Rooms with beds and doors | Nightly rent |
| Museum | Framed art or display stands | Entry fee |
| Hairdresser or clothes shop | Chair and mirror, or racks | Looks and outfits |
| Workshop or factory | Machines + a delivery box | NPC orders |
| Arena | Marked fight area | Entry, spectators, prizes |

Sports use real physics balls and simple scoring zones, so a player can invent a new sport by
placing zones and setting the rules.

### How customers behave

NPCs appear at the edge of the chunk, walk in, look, buy, react and leave. They need a clear
walking path at least 1 m wide.

```
customers per minute = 0.5 + 3.5 × appeal × (reputation ÷ 5)
chance to buy        = 2 − (your price ÷ fair price), kept between 0 and 1
fair price           = material value × 1.5 × quality + work value
```

- **Appeal** (0 to 1) is the average of looks, cleanliness, light, variety and advertising.
- **Reputation** (0 to 5 stars) starts at 2.5. Every visit nudges it up or down through quality,
  price, waiting time and cleanliness.

- **Work value** is $1 for simple goods, up to $200 for complex machines.
- Businesses only run while the world is open. There’s no offline income.
- A plot shows at most 12 customers at once; the rest queue off-screen.

*Example:* a new stand with 0.3 appeal and 2.5 stars gets about one customer a minute.

### NPCs

| Type | Job |
| --- | --- |
| Traders | Buy and sell goods at trading posts |
| Customers | Visit businesses, each with likes, dislikes and a budget |
| Quest givers | Offer jobs, story and landmark quests |
| Staff | Work for you: cashier, cook, cleaner, guard, farmer, builder, driver |
| Your own NPCs | Characters you design and control with PlotScript |

Staff cost $40 to $200 per in-game day. They have a skill level from 1 to 5, a profile you can
read before hiring, and they get better with practice. Robots can do the same jobs with no
wage, but need power and code.

### Money

| Way to pay | How it works |
| --- | --- |
| Cash | What you start with; carried on you, and never lost on death |
| Bank account | Opens free with a phone; needed for online sales |
| Loan | Up to 50% of your land value, 2% interest per in-game day |

If a loan isn’t paid within 10 in-game days, the bank takes 25% of income until it’s cleared. It
never takes your plot.

**Prices react to supply.** Every 100 units of one material sold to traders drops its price by 5%,
down to 40% of normal. It recovers 10% of normal each in-game day. This keeps players
trying new things.

### Phone and computer apps

| App | Phone | Computer |
| --- | --- | --- |
| Map and buy chunks | Yes | Yes |
| Bank | Yes | Yes |
| Market: materials, items, blueprints | Yes | Yes |
| Messages and party chat | Yes | Yes |
| Business dashboard | View | Full control |
| PlotFeed: post pictures, promote your business | Yes | Yes |
| Camera | Yes | No |
| Fundraisers and competitions | Yes | Yes |
| PlotScript editor | No | Yes |
| Exchange: stocks and PlotCoin | View | Full |
| Games you make in PlotScript | Small | Yes |

In single player, NPCs also post on PlotFeed, list items and buy yours, so every app works
offline.

### Exchange and PlotCoin

- Stocks are 12 invented NPC companies. Prices move every in-game hour, partly at
  random and partly from world events such as “steel shortage”.

- PlotCoin is made-up money inside the save file. A computer with mining cards turns
  power into coins: 1 kW earns about $4 of coin per in-game day at the starting price.

- Neither connects to anything outside the game.

### Betting

Players can bet in-game money or items on races, sports and arena fights, and can build
prize machines.

- Every game shows its real odds.
- The most you can bet at once is 10% of your cash.
- Money can never be bought with, or turned into, real cash.
- A world setting switches betting off completely, and the rest of the game must work
  without it.

## 7. Combat and creatures

Combat exists to protect trips into the wild and to reward good weapon design. Your owned
plots are safe, so nobody loses a build to a random attack.

### Player basics

| Stat | Value |
| --- | --- |
| Health | 100, heals 2 per second after 8 seconds without damage |
| Stamina | 100, used by sprinting, heavy swings, dodging and climbing |
| Walk / sprint | 4.5 / 7 m per second |
| Jump | 1.2 m |
| Oxygen | 60 seconds underwater or with no air |

**Death:** you wake at your bed or first plot. Your materials stay in a marked bag where you fell
for 24 real minutes. You always keep tools, weapons, clothes and money.

### Fighting

- Light attack, heavy attack (double damage, slower, uses 25 stamina), block and dodge.
- Blocking just before a hit lands stuns the enemy for one second.
- Ranged weapons have travel time and drop, and ammo comes from materials.
- Headshots and weak spots do 1.5 times damage.
- Armour is a wearable custom item. Reduction = strength ÷ (strength + 100), using the
  material’s strength.

- Damage types: normal, fire, cold, electric and poison. Creatures have weaknesses.

### Home planet creatures

| Creature | When and where | Health | Damage | Drops |
| --- | --- | --- | --- | --- |
| Rabbit, deer | Day, meadow and forest | 10 / 40 | None | Meat, hide |
| Boar | Day, forest | 60 | 12 | Meat, tusk |
| Wolf pack (3) | Night, snow and forest | 70 each | 15 | Hide, fang |
| Gloomling | Night, everywhere unowned | 50 | 10 | Gloom dust |
| Stone crawler | Caves | 120 | 18 | Ore, crystal |
| Mire spitter | Night, swamp | 80 | 14 poison, ranged | Venom |
| Gloom giant | Night, rare | 600 | 40 | Giant core |
| Crystal warden (boss) | Crystal cavern | 2,500 | 50 | Warden heart |

### Spawning

- Monsters appear at night on unowned land, 30 to 80 m from a player, at most 8 per
  player.

- They never spawn on or walk into an owned chunk, unless the owner turns on **raid mode**
  for extra rewards.

- Danger rises with distance from the first trading post: +10% health and damage per 1
  km, with better drops.

- At dawn, surface monsters burn away. Caves stay dangerous all day.

### Player against player

Off by default. It only works in three places: a duel both players accept, a marked arena, or a
world where the host turned it on everywhere. Owned plots stay protected in all three.

Arenas can run ranked matches against friends or AI fighters across five leagues: Wood,
Iron, Steel, Titanium and Void. AI fighters let single players climb the leagues too.

## 8. The skill tree

The tree has 8 branches of 12 skills, 96 in total, plus silver, gold and platinum prestige for
every branch. Skills either unlock something new or improve something you already do.

### Rules

| Row | Skills per branch | Points each | Needs first |
| --- | --- | --- | --- |
| 1 | 4 | 1 | Nothing |
| 2 | 4 | 2 | Any 2 from row 1 |
| 3 | 3 | 3 | Any 2 from row 2, plus the branch’s practice goal |
| 4 (master) | 1 | 5 | All of row 3 |

A full branch costs 26 points and the full tree costs 208.

- You get 2 points per level. Level 100 gives 198 points.
- The first landing on each of the five other planets gives 2 more, which makes exactly
  208.

- XP to the next level is `100 + 40 × (level − 1)` up to level 100, then 4,100 for every
  level after. There is no level cap.

- Reaching level 100 takes about 204,000 XP, or roughly 68 hours at 50 XP a minute.
- Resetting one branch costs $500 and gives the points back.

### Prestige

Once you own a branch’s master skill, you can prestige that branch. Its bonuses reset to
zero and you buy them again with new points, but at a higher strength. **Anything you**
**unlocked stays unlocked.**

| Tier | Bonus strength | Reward |
| --- | --- | --- |
| Bronze (start) | × 1 | None |
| Silver | × 1.5 | Silver title and tool skin |
| Gold | × 2 | Gold title, special part style |
| Platinum | × 3 | Platinum title, glowing name, unique trophy |

Percentages below are bronze values. Cost and time reductions can never pass 60% in
total.

### Builder

*Practice goal: place 2,000 parts.*

| Row | Skill | Effect |
| --- | --- | --- |
| 1 | Steady hands | Build reach +20% |
| 1 | Tidy cuts | Building materials cost 5% less |
| 1 | Colour sense | Unlocks gloss, metal and glowing finishes |
| 1 | Quick placing | Blueprints build themselves 20% faster |
| 2 | Shape drawing | Unlocks draw-and-spin shapes |
| 2 | Interior design | Business looks score +8% |
| 2 | Landscaping | Terrain tools dig and fill a 50% larger area |
| 2 | Strong joints | Parts are 15% stronger |
| 3 | Big thinker | Moving builds can have 750 parts (from 500) |
| 3 | Bulk builder | Building materials cost another 10% less |
| 3 | Architect | Blueprints you make sell for 15% more to NPCs |
| 4 | Master builder | Copy any selection up to 32 m wide in one click, and unlock the blueprint printer machine |

### Engineer

*Practice goal: craft 300 working parts.*

| Row | Skill | Effect |
| --- | --- | --- |
| 1 | Tool maker | Tools and weapons get +8% quality |
| 1 | Motors | Unlocks motors, wheels and pistons |
| 1 | Electronics | Unlocks circuits, screens, batteries and phones |
| 1 | Repair | Repairs cost 15% less |
| 2 | Tuning | Motors are 10% stronger |
| 2 | Efficient power | Generators make 10% more power |
| 2 | Suspension and drift | Unlocks adjustable suspension, tyres and handbrake |
| 2 | Automation | Unlocks conveyors, item arms and assemblers |
| 3 | Nitro | Unlocks boost tanks for vehicles |
| 3 | Nuclear power | Unlocks the nuclear reactor |
| 3 | Fine parts | Working parts get +10% quality |
| 4 | Master engineer | Unlocks hover pads and the fabricator’s top recipes |

### Coder

*Practice goal: run 20 different PlotScript programs or logic machines.*

| Row | Skill | Effect |
| --- | --- | --- |
| 1 | Logic basics | Unlocks sensors and logic parts |
| 1 | Block code | Unlocks the processor and block mode |
| 1 | Screens | Scripts can draw pictures and buttons |
| 1 | Gadgeteer | Phones and computers use 10% less power |
| 2 | Text code | Unlocks functions and lists |
| 2 | Robot brain | Unlocks robot movement and item commands |
| 2 | Wireless | Processors can message each other within 200 m |
| 2 | Game maker | Unlocks sprites, sound and score saving for games |
| 3 | Faster chips | Processor step limit +20% |
| 3 | NPC director | Unlocks NPC scripts |
| 3 | Miner | PlotCoin mining earns 10% more |
| 4 | Master coder | Robots can build blueprints, and wireless range covers the whole planet |

The step limit never passes 5,000, whatever the prestige tier, so scripts can’t slow the game
down.

### Gatherer

*Practice goal: collect 10,000 units.*

| Row | Skill | Effect |
| --- | --- | --- |
| 1 | Lumberjack | Trees give 10% more wood |
| 1 | Digger | Dig 10% faster |
| 1 | Forager | Plants give 15% more |
| 1 | Strong back | Backpack holds 15% more |
| 2 | Ore sense | Nearby ore glows within 8 m |
| 2 | Deep miner | Ore gives 10% more |
| 2 | Smelter | Furnaces work 15% faster |
| 2 | Fisher | Unlocks fishing rods and nets |
| 3 | Power tools | Drills and chainsaws use 15% less energy |
| 3 | Prospector | Unlocks a scanner that shows a chunk’s ore before you buy it |
| 3 | Rare finds | 5% chance of double ore |
| 4 | Master gatherer | Unlocks giant mining machines and off-world drills |

### Farmer and chef

*Practice goal: harvest 500 crops or cook 100 meals.*

| Row | Skill | Effect |
| --- | --- | --- |
| 1 | Green thumb | Crops grow 10% faster |
| 1 | Home cook | Food effects last 15% longer |
| 1 | Animal friend | Taming is 20% faster |
| 1 | Vet basics | Unlocks medicine for sick animals |
| 2 | Seed merger | Unlocks the seed merger |
| 2 | Big harvest | Crops give 10% more |
| 2 | Drinks maker | Unlocks juices, coffee and drink effects |
| 2 | Breeder | Animals inherit the better parent’s traits |
| 3 | Lucky genes | Chance to gain a seed trait goes from 15% to 20% |
| 3 | Greenhouse | Unlocks greenhouses with full speed anywhere |
| 3 | Supercharger | Food effects are 10% stronger |
| 4 | Master chef | Meals can carry two effects at once |

### Tycoon

*Practice goal: serve 300 customers.*

| Row | Skill | Effect |
| --- | --- | --- |
| 1 | Haggling | Traders pay you 5% more |
| 1 | Friendly service | Customers wait 20% longer |
| 1 | Signs and posters | Advertising is 10% more effective |
| 1 | Hiring | You can employ staff (up to 3) |
| 2 | Stylist | Unlocks the full hair, dye and clothing tools |
| 2 | Sports manager | Unlocks scoring zones, custom balls and spectator stands |
| 2 | Billboards | Unlocks billboards and PlotFeed ads |
| 2 | Team leader | Employ up to 10 staff |
| 3 | Sponsors | NPC companies pay to advertise at your busy businesses |
| 3 | Investor | Exchange fees are 15% lower, and stock graphs show more history |
| 3 | Franchise | Copy a whole business with its staff setup |
| 4 | Master tycoon | Start your own company on the exchange and employ up to 30 staff |

### Fighter

*Practice goal: defeat 200 monsters or win 20 arena matches.*

| Row | Skill | Effect |
| --- | --- | --- |
| 1 | Tough | Maximum health +10% |
| 1 | Swordplay | Melee damage +6% |
| 1 | Sharpshooter | Ranged damage +6% |
| 1 | Fists and feet | Unlocks punch and kick combos |
| 2 | Shield wall | Blocking uses 15% less stamina |
| 2 | Quick dodge | Dodging uses 15% less stamina |
| 2 | Bombs | Unlocks grenades and mines; they never damage plots |
| 2 | Monster hunter | Monsters drop 10% more |
| 3 | Counter | A perfect block also hits back for 50% damage |
| 3 | Armourer | Armour gets +10% quality |
| 3 | Weak spots | Weak-spot damage +15% |
| 4 | Master fighter | Once every 5 minutes, survive a killing blow with 25 health |

### Explorer

*Practice goal: visit 100 different chunks.*

| Row | Skill | Effect |
| --- | --- | --- |
| 1 | Runner | Sprint speed +6% |
| 1 | Climber | Unlocks climbing on rock and rope |
| 1 | Quest seeker | Quest rewards +5% |
| 1 | Fast learner | All XP +5% |
| 2 | Swimmer | Oxygen lasts 20% longer |
| 2 | Glider | Unlocks glider and parachute parts |
| 2 | Survival gear | Unlocks space suits and heat and cold protection |
| 2 | Map maker | Reveals landmarks within 1 km |
| 3 | Pilot | Aircraft and rockets handle 10% better |
| 3 | Rocket science | Unlocks basic and advanced rocket engines |
| 3 | Light packing | Rocket cargo counts as 10% lighter |
| 4 | Master explorer | Unlocks plasma engines and orbital scanning |

Pilot and Light packing are capped so rockets still need real design work.

### How XP is earned

| Activity | XP |
| --- | --- |
| Gather 1 unit | 0.2 |
| Craft an item | 2 to 200, by complexity |
| Place a new blueprint of your own (first time) | 1 per part, up to 300 |
| Serve a customer | 3 |
| Defeat a creature | Its health ÷ 5 |
| Harvest a crop / cook a meal | 3 / 8 |
| Discover a chunk | 10 |
| Finish a quest | 100 to 2,000 |
| First landing on a planet | 3,000 |

Placing and removing the same part gives no XP, so it can’t be farmed.

### What happened to the original skill lists

| Original | Now lives in |
| --- | --- |
| Engineering, go-karting | Engineer |
| Programming | Coder |
| Vet | Farmer and chef |
| Marketing, hairdressing, cleaning | Tycoon |
| PvP, boxing | Fighter |
| Levelling bonuses | Explorer (Fast learner, Quest seeker) |
| Basketball, tennis, golf, soccer | Player skill, not upgrades; Tycoon unlocks the equipment |
| Arcade games, PC gaming | Player skill; Coder lets you make the games |
| Tool box (custom wheels, weapon skins, custom balls) | Engineer, Builder and Tycoon unlocks |

Sports stay fair because winning depends on how well you play.

## 9. Rockets, the solar system and endgame

The endgame is a loop: build a better rocket, reach a harder planet, bring back a rarer
material, and use it to build something that wasn’t possible before.

### The solar system

Gravity is compared with the home planet. Δv is how much total speed change a rocket
needs to get there from home.

| Planet | Gravity | Δv needed | Best things about it | Hard things about it | Unique find |
| --- | --- | --- | --- | --- | --- |
| Verda (home) | 1.0 | None | Air, water, farms, customers | No tier 4 or 5 ores | None |
| Pebble (moon) | 0.17 | 1,500 m/s | Closest, low gravity, easy take-off, great solar | No air, no water, few creatures | Moonglass |
| Rusk (desert) | 0.4 | 2,500 m/s | Huge flat plots, strongest metal, cheap land | Thin air, dust storms cut solar by 80% | Ferrox |
| Frostholm (ice) | 0.8 | 3,000 m/s | Endless water, cheap cooling, tourist resorts | −60 °C, crops only in greenhouses | Cryonite |
| Mycora (fungus jungle) | 0.9 | 3,500 m/s | Crops grow twice as fast, alien animals and seeds | Toxic air, the most dangerous wildlife | Biolume |
| Cinder (lava) | 1.3 | 4,000 m/s | Free heat power, richest ores | 200 °C ground, eruptions, high gravity | Pyrium, Voidstone |

Every planet has chunks to buy, its own biomes, caves, creatures, landmark quest and boss.
NPC customers arrive on a planet once a player builds a landing pad and a sealed building
with air.

### What the rare materials make possible

| Material | Special property | Lets you build |
| --- | --- | --- |
| Moonglass | Carries light and data | Faster processors, holograms, laser tools |
| Ferrox | Very strong and light | Large rockets, giant machines, top armour |
| Cryonite | Carries power with no loss | Hover pads, huge batteries, plasma engines |
| Biolume | Heals itself | Self-repairing builds, living lights, best medicine |
| Pyrium | Holds enormous energy | Fusion cores, energy weapons |
| Voidstone | Pushes against gravity | Floating bases, anti-gravity vehicles, teleport pads |

### Building a rocket

A rocket is a normal build that has a sealed cabin, a control seat, a tank and an engine. The
builder shows a live checklist using these two formulas:

```
thrust ratio = total engine thrust ÷ (full mass × 9.81 × planet gravity)
Δv           = engine efficiency × 9.81 × ln(full mass ÷ mass with empty
tanks)
```

The thrust ratio must be at least 1.2 to launch. The Δv must beat the planet’s number.

| Engine | Thrust | Efficiency | Made from |
| --- | --- | --- | --- |
| Basic | 50 kN | 250 s | Steel, titanium |
| Advanced | 120 kN | 350 s | Titanium, moonglass |
| Plasma | 200 kN | 900 s | Ferrox, cryonite, moonglass; needs 500 kW |

*Example for Pebble:* a rocket with an empty mass of 4,000 kg, 3,400 kg of fuel and two
basic engines has a thrust ratio of 1.38 and a Δv of about 1,510 m/s. It just makes it.

**Fuel:** 1 oil + 1 water makes 2 kg of rocket fuel in a refinery. Fuel can also be made from
potatoes, sugar cane or off-world ice.

**The trip home** needs 60% of the listed Δv. Carry the fuel, or bring a small refinery and make
it there. Rockets can have stages that drop away, and dropped stages stop counting
towards mass.

### Flying

1. **Launch:** the player flies the real rocket up to 3 km. Off-centre engines make it tilt, so
  balance matters.
2. **Travel:** a map of the solar system. Pick a target; the trip takes 1 to 3 real minutes, and
  players can walk around the cabin.
3. **Landing:** the player flies the last 2 km down. Over 8 m/s on touchdown causes damage,
  and over 20 m/s destroys the rocket.

If a rocket is destroyed, players wake at home, half the cargo is lost, and the rocket’s
blueprint is saved automatically. An emergency beacon returns a stranded player home for
free, without the rocket or its cargo.

### Staying alive off-world

- Space suits hold 10 minutes of oxygen. Sealed rooms with an air machine refill them.
- A room counts as sealed when the game can’t find a gap from inside to outside.
- Cold and heat drain suit power first, then health.
- Cinder needs a suit and hull with ferrox and cryonite.

### Endgame projects

These are the top builds. Each needs several planets’ materials and shows on your profile.

| Project | What it does | Main materials |
| --- | --- | --- |
| Teleport pads | Instant travel between two of your own plots | Voidstone, moonglass, fusion core |
| Floating island | Lifts a whole chunk into the sky | Voidstone, ferrox |
| Living building | Repairs itself and changes colour | Biolume, cryonite |
| Thinking robot | Runs a whole business alone | Moonglass, cryonite, 50 processors |
| Climate tower | Changes a chunk’s biome | Pyrium, biolume |
| Space station | A plot in orbit with zero gravity | Ferrox, all others |
| The Ark | Final story project: a ship that carries a full chunk | Everything |

## 10. Look, controls, sound and story

The style is clean low-poly: simple shapes with crisp edges, rich colour and very good
lighting. Lighting and atmosphere do most of the work.

### Art rules

- Flat or softly shaded faces, with visible edges and slight bevels on built parts.
- Colour comes from a shared palette of 64 colours, plus free colour on player builds.
- Materials have small detail: wood grain, brushed metal, stone speckle.
- Trees use 300 to 1,500 triangles, creatures 1,000 to 4,000, held tools up to 3,000.
- Use soft shadows, ambient shading, light fog, glow on lights and a moving sky with
  clouds.

- Each biome and planet has its own sky colour, fog, plants and sound.
- Grass and leaves move in the wind. Rain and snow collect on surfaces for a while.
- Players see their own hands, sleeves and held item.

### Controls

| Key | Action |
| --- | --- |
| W A S D, Space, Shift, Ctrl | Move, jump, sprint, crouch |
| Left / right mouse | Use or attack / block or aim |
| E | Interact |
| Tab | Inventory and crafting |
| B | Build mode |
| K | Skill tree |
| J | Quests |
| Up arrow | Take out phone |
| 1 to 9 | Quick slots |
| V | Push to talk |
| Enter | Text chat |
| Esc | Menu |

Every key can be changed.

### On screen

Keep it nearly empty: health and stamina (only when not full), quick slots, a small compass
and the current quest. The map only appears after the player makes a compass, paper map
or phone. Money shows for a few seconds when it changes.

### Settings to include

- Graphics presets, view distance, field of view (70° to 110°), head movement on or off.
- Text size, colour-blind modes, subtitles, hold or toggle for each action.
- Separate volumes for music, effects, voice and interface.
- World settings: monsters off/easy/normal/hard, player fights, raids, betting, day length.
- **Creative mode:** free materials and all parts unlocked, saved as a separate world type.

### Voice, chat and characters

- Proximity voice fades out by 30 m. Party voice works anywhere, and either can be
  switched off or muted per player.

- Characters have body, face, hair and skin options. Clothes are made or bought.
- The hairdresser tool cuts and dyes hair with the mouse, using hair made of movable
  strands.

- A profile shows level, skills, blueprints sold, businesses, trophies and endgame projects.

### Music and instruments

Sound changes with the biome, time of day and danger. Players can build working
instruments from sound parts, play notes on the keyboard, record a loop of up to 60
seconds and use it in a business.

### Story and quests

The story teaches the game without forcing it. A crashed probe on the home planet is
sending a signal, and each chapter leads to the next stage of play.

| Chapter | Player learns |
| --- | --- |
| 1. Empty land | Claiming a plot, gathering, first shelter |
| 2. First customer | Building a stand and selling |
| 3. The signal | Exploring, fighting, finding the probe |
| 4. Wake the machine | Power, motors, logic |
| 5. A voice in the static | Phone, computer, first script |
| 6. Leaving home | Building and flying a rocket |
| 7. Five worlds | One key piece from each planet |
| 8. The Ark | The final project and ending |

After the ending the world keeps going. Daily and weekly quests, seasonal events and timed
competitions (most stone mined, best build by vote, fastest lap) work in single player against
NPCs, too.

## 11. Build order

V1 is everything up to milestone 16, built in this order. Each milestone ends with something
you can play, so problems show up early. The first proper playtest is after milestone 5: if
building isn’t fun by then, fix that before going on.

### Milestone 0: Set up

**Build:** the project, folders, `AGENTS.md` , `PROGRESS.md` , test tool, Git and a main menu with
an empty test world.

- The game opens and closes with no errors
- One command runs all tests
- A Windows `.exe` and a Mac app can be exported and run

### Milestone 1: World and walking

**Build:** voxel terrain, eight biomes, caves, trees, water, day and night, first-person movement.

- The same seed gives the same world twice
- Walk in a straight line for 10 minutes at 60 FPS with no fall-through
- Digging works and stays after moving away and back
- The terrain add-on works in the exported `.exe` and Mac app

### Milestone 2: Gathering, items and saving

**Build:** trees, digging, ore, inventory, dropped items, hand crafting, saving and loading.

- Items can’t be duplicated by dropping, saving or quitting at any moment
- Save, quit and load gives back the exact same world
- A damaged save falls back to a backup

### Milestone 3: Co-op

**Build:** hosting, joining, player syncing, the five request checks, text chat.

- Two copies on one PC can play together, then two PCs
- A joining player sees every change made before they arrived
- A fake request for free items is refused
- A disconnected player keeps their items when they return

### Milestone 4: Plots and money

**Build:** claiming, buying, selling, merging, permissions, the trading post, the free first plot and
$1,000 start.

- Price formula matches hand-worked examples
- Buying and reselling can never make a profit from the bank
- A visitor can’t dig, build or take items on someone’s plot
- Two players buying the same chunk at once: only one succeeds and only one pays

### Milestone 5: Free building

**Build:** all basic shapes, resizing, snapping, rotation, materials, colour, undo, copy, mirror, cut-
outs, draw-your-own shapes, falling when cut loose.

- A new player can build a small house within 15 minutes
  4,000 parts in a chunk still runs at 60 FPS

- Materials used and returned always match
  100 undos and redos leave the build unchanged

### Milestone 6: Crafting and power

**Build:** workstations, material tiers, recipes, generators, cables, batteries, lights, doors,
chests.

- Every recipe can be reached from an empty start (test this with code)
- Power made always equals power used plus stored and wasted

### Milestone 7: Moving machines and logic

**Build:** joints, motors, wheels, vehicles, sensors, wires, logic parts, conveyors.

- A player can build a drivable kart, a lift and a secret door
- Two players in one vehicle both see smooth movement
- A looped wire never freezes the game

### Milestone 8: Custom items and blueprints

**Build:** design bench, item stats from parts, saving, placing, selling and sharing blueprints,
painting.

- A sword, drill, chair and backpack can all be designed and used
- Saving and placing a blueprint gives an identical build
- Broken or huge blueprint files are refused without a crash

### Milestone 9: Farming, animals and cooking

**Build:** crops, water, seed merging, animals, meals, food effects.
  10,000 test merges match the 15% and 5% chances

- Crops grow by the right amount after a long time away

### Milestone 10: NPCs and businesses

**Build:** walking NPCs, customers, tills, shops, restaurants, karting, sports zones, staff,
reputation.

- A stand, a restaurant and a kart track each run for a full in-game day
  40 NPCs on screen at 60 FPS

- Blocked paths make a customer leave politely, not get stuck

### Milestone 11: Combat

**Build:** weapons, armour, creatures, night spawning, death, duels, arenas, AI fighters.

- No monster ever enters an owned chunk with raid mode off
- A starter weapon beats one Gloomling but struggles with three

### Milestone 12: Skills and quests

**Build:** XP, all 96 skills, prestige, quests, story chapters 1 to 4, competitions. Until this
milestone, every part is unlocked for testing.

- A code test confirms every skill can be reached and the total is 208 points
- Every skill has a test proving its effect works at all four tiers
- Resetting gives back the exact number of points

### Milestone 13: Phones, computers and code

**Build:** phone and computer apps, PlotScript in block and text form, robots, player NPCs,
exchange, PlotCoin.

- A script that loops forever pauses without slowing the game
- A script can’t reach files, the internet or another plot
- A robot can harvest a field and fill a chest by itself

### Milestone 14: Rockets and Pebble

**Build:** rocket parts, live checklist, launch, travel, landing, suits, oxygen, the first planet.

- The Pebble example rocket reaches Pebble and gives the numbers in section 9
- Friends on two different planets can play at the same time
- A stranded player can always get home

### Milestone 15: Other planets and endgame

**Build:** Rusk, Frostholm, Mycora, Cinder, tier 4 and 5 materials, bosses, all endgame projects,
story chapters 5 to 8.

- Each planet can be reached using only materials from earlier planets
- Every endgame project can be built and works

### Milestone 16: Polish and release

**Build:** full art and sound pass, betting, instruments, hair tools, settings, tutorial tips, Steam
invites and voice.

- Five people who have never seen it can play for an hour without help
- Four players for three hours with no crash or lost items
- The game plays fine with betting switched off

### How to give this to an AI

Use a coding agent that can edit files and run commands on your PC, such as Claude Code.
Export this doc as Markdown, save it as `PLAN.md` in the project folder and start with this:

```
Read PLAN.md fully. Then read PROGRESS.md if it exists.

Work only on Milestone [number].

1. List the small tasks needed, in order. Ask me about anything unclear.
2. Wait for my OK.
3. Do one task at a time. After each: run all tests, fix failures,
   then commit with a clear message.
4. When finished, check every "done when" box and show me proof.
5. Update PROGRESS.md and tell me exactly how to test it myself.

Do not start the next milestone. Do not add features not in the plan.
```

When something breaks, tell it what you did, what you expected and what happened, and
paste the full error:

```
Bug: [what happened]
I expected: [what should happen]
Steps: [1, 2, 3]
Error text: [paste]

Find the real cause first and explain it. Write a test that fails
because of this bug. Then fix it and run all tests.
```

Start a fresh chat for each milestone, and play the game yourself before moving on. The AI
can check that code runs, but only you can tell if it’s fun.

## 12. After V1, risks and open choices

### Saved for after V1

- Pets from common to legendary, with small boosts
- Free and earned passes with challenge steps
- Always-on servers for bigger groups
- An in-game library for sharing blueprints with every player
- More planets, biomes and creatures
- Modding support

### Biggest risks

| Risk | What to do |
| --- | --- |
| The game is huge | Follow the milestones. After milestone 5 you already have a small game. |
| Moving builds lag or shake in co-op | Test with two players from milestone 7; lower the 500-part limit if needed |
| The terrain add-on has a serious bug | Prove it in milestone 1, before anything depends on it |
| The AI forgets earlier decisions | Keep PLAN.md and PROGRESS.md updated, one milestone per chat |
| Money becomes too easy | Run a test that simulates 20 hours of play and adjust prices |
| Betting affects the age rating | In Australia, games with simulated gambling must be rated at least R18+. Check how that applies to in- game-money betting before release. It’s built last so it can be removed easily. |

### Choices made for you

These weren’t in the original idea, so change any that feel wrong.

| Choice | Set to |
| --- | --- |
| First plot | Free, in a meadow, picked by the player |
| Plot size | 64 × 64 m |
| Monsters | Never enter owned plots unless raid mode is on |
| Hunger | None; food only gives bonuses |
| Death | Drop materials, keep tools and money |
| Planets | Five others, plus home |
| Friends per world | Up to 8 |
| Fast travel | Only late, by building teleport pads |
| Betting | Included, with an off switch |
