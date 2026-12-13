# Configurable Hunger

A Project Zomboid (Build 42) mod that lets you choose how fast you get hungry, or turn hunger off.

- **Hunger Rate:** from 1% to 1000% of normal. 100% is vanilla, 50% makes a meal last twice as long, 1% makes it last 100 times as long, and 1000% gets you hungry 10 times as fast. Calories, carbs, fat and protein burn at the same rate, and the Full moodle wears off at the same rate, so eating when you're hungry keeps your weight steady.
- **Only Get Hungry While Sleeping:** off by default. While you're awake you don't get any hungrier; you only get hungrier while you sleep, at the Hunger Rate.
- **Disable Hunger:** you never get hungry or starve. Calories, fat and protein never drop below healthy levels, so you don't lose weight and your Strength and Fitness XP isn't reduced. You can still eat, and overeating can still put weight on.
- **Full Status:** with hunger off, choose how the green Full moodle works: always full and hidden (the default), always full and shown, only after eating as in vanilla, or never.
- **Disable Food Spawns:** off by default and not recommended unless you want no food whatsoever. Stops all food spawning, foraging included.

Requires Build 42.22 or later. Works in single-player and multiplayer.

## Sandbox options

You'll find them under **Configurable Hunger** in the sandbox settings. You pick them when you create a world. In multiplayer, admins can change them later from the Admin Panel, and the mod picks up the new values straight away.

| Option | Default | What it does |
| --- | --- | --- |
| Hunger Rate (%) | 100 | How fast you get hungry, from 1 to 1000. Stacks with the vanilla Stats Decrease setting. Ignored while hunger is disabled. |
| Only Get Hungry While Sleeping | off | Awake, your hunger doesn't rise; asleep, it rises at the Hunger Rate. Sleep makes you hungry about a tenth as fast as being awake, so you'll need far less food; raise the Hunger Rate if you want more. Calories, fat and protein still burn at the Hunger Rate but are held at healthy levels, as with Disable Hunger. Ignored while hunger is disabled. |
| Disable Hunger | off | Hunger stays at zero, and calories, fat and protein are held at healthy levels. |
| Full Status (When Hunger Is Disabled) | Always Full, Hidden | **Always Full, Hidden:** always Well Fed, a level the game doesn't show, and you can still eat. **Always Full, Shown (Can't Eat):** always Stuffed, so the moodle stays on screen; as in vanilla, you can't eat or drink anything filling while stuffed. **Only After Eating:** vanilla. **Never:** no Full moodle. |
| Disable Food Spawns | off | No food in buildings, fridges, vending machines, vehicles, on zombies, in world stories, or from foraging (berries, mushrooms, insects and worms included). That's everything in the game's Food category, drinks like soda, juice, milk and alcohol too. Water and water ration cans still spawn, and farming, fishing, trapping, hunting and cooking still work. |

For less food rather than none, lower the vanilla **Perishable Food** and **Non-Perishable Food** loot settings instead of turning on Disable Food Spawns.

## How it works

- **Hunger Rate:** the game raises hunger a little every tick. The mod watches each player's hunger, calories, carbs, fat, protein and Full moodle timer, and scales each tick's natural change by the rate. Changes the other way, such as eating, are left alone, and so are sudden jumps in hunger (over 5% in one tick, which the game never does on its own). The game stores these stats with limited precision, too coarse for a 1% step, so the mod keeps its own exact running totals and writes them back.
- **Only Get Hungry While Sleeping:** while the player's asleep flag (the one the game checks to pick its awake or sleeping hunger) is off, the natural rise in hunger is scaled by zero; while it's on, by the Hunger Rate. Calories, carbs, fat, protein and the Full moodle timer follow the Hunger Rate all the time, so a big meal still burns off during the day. Sleep burns calories and nutrients faster, compared with how hungry it makes you, than being awake does, so eating only when you're hungry would slowly starve you of them. That's why they're held at the same healthy levels as with Disable Hunger.
- **Disable Hunger:** hunger is set back to zero every tick. Calories are kept just above the point where you'd start losing weight, and carbs, fat and protein are kept at zero or above. Nutrition is only touched when the vanilla Nutrition setting is on.
- **Full Status:** the Full moodle comes from a timer that eating while full adds to, and it speeds up healing while it lasts. The mod holds that timer at Well Fed (hidden) or Stuffed (shown), clears it (never), or leaves it alone (only after eating).
- **Disable Food Spawns:** food is taken out of containers as the game fills them (buildings, vehicles, zombies, bags), off the ground and out of furniture in newly generated areas after world stories have spawned, and out of the foraging tables when the map loads.
- **Multiplayer:** hunger, nutrition and the Full moodle timer are worked out on the server, so that's where the mod changes them, and the server sends the results to each player every few seconds.

### Known quirks

- **Disable Food Spawns mid-game:** food that has already spawned stays, including in areas you've already explored. Foraging changes after the save is reloaded.
- **Underweight characters with hunger disabled or only while sleeping:** you won't lose more weight, but you only gain it back by eating more than you need, as in vanilla. In those modes you can't lose weight by eating less, either.
- **Only while sleeping, and no sleep:** if you never sleep, you never get hungry. That includes multiplayer servers where sleeping isn't allowed: the server setting `SleepAllowed` is off by default.

## Install for local testing

Link the mod folder into your local mods folder, then enable **Configurable Hunger** in the Mods menu:

```bash
ln -s "$PWD/Contents/mods/ConfigurableHunger" ~/Zomboid/mods/ConfigurableHunger
```

## Development

Unit tests run the mod's Lua against stand-in game objects (Lua 5.1, the same dialect as the game):

```bash
lua5.1 tests/run_tests.lua
```

The engine smoke test boots a throwaway dedicated server with the mod and an in-engine self-test, then shuts it down. It writes only to the work dir you give it:

```bash
PZ_DIR=/path/to/ProjectZomboid/projectzomboid tests/server_smoke.sh /tmp/pz-configurable-hunger-test
```

The icon, poster and Workshop preview are drawn by `art/make_art.py` (needs Python 3 and `rsvg-convert`). Run it again after changing the drawing:

```bash
python3 art/make_art.py
```

## Publishing to the Steam Workshop

The repository root is laid out as a Workshop item folder: `workshop.txt` (title, description, tags, visibility), `preview.png` (512×512, under 1 MB) and `Contents/mods/ConfigurableHunger`. Only `Contents/` and `preview.png` are uploaded. The game refuses `.sh`, `.zip`, `.exe` and similar files inside `Contents/`.

Before the first upload:

1. Accept the [Steam Workshop legal agreement](https://steamcommunity.com/sharedfiles/workshoplegalagreement) if you haven't already. Until you do, your items stay hidden from everyone else.
2. Commit your work, so the upload matches a commit.

To upload:

1. Link the repository into the game's Workshop folder. The game also loads mods from there, so remove the local-testing link first to avoid two copies of the same mod:

   ```bash
   rm ~/Zomboid/mods/ConfigurableHunger
   ```

   ```bash
   ln -s "$PWD" ~/Zomboid/Workshop/ConfigurableHunger
   ```

2. Start Project Zomboid through Steam. On the main menu, choose **Workshop**, then **Create and update items**.
3. Pick **ConfigurableHunger** from the list of item folders.
4. Check the title, description, tags, visibility and preview image. They come from `workshop.txt` and `preview.png`. Choose **Hidden** or **Unlisted** if you want to look the page over before anyone else can find it.
5. When asked whether this is a new or existing item, choose **This is a new workshop item**.
6. Optionally add change notes, then click **Upload to Steam Workshop now!** and confirm.
7. When it finishes, click **Open Steam Overlay to this item** to see the page. Add screenshots there if you like, and switch visibility to Public when you're happy.
8. The game writes the new Workshop ID into `workshop.txt` as an `id=` line. Commit that file. Server admins need both the Workshop ID and the mod ID (`ConfigurableHunger`), so add a line with each to the end of the description in `workshop.txt` and upload again.

To publish an update later, bump `modversion` in `Contents/mods/ConfigurableHunger/42/mod.info`, commit, and repeat steps 2 to 7. Because `workshop.txt` now has the ID, the game updates the existing item. Write change notes so subscribers know what changed.
