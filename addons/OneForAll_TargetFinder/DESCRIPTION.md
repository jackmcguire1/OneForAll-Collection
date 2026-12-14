# OneForAll - Target Finder

**Pick the mobs you're looking for and one button targets the nearest one. Built into OneForAll's window, so it sits with the rest of your WoW Forever companion.**

Target Finder keeps a targeting macro up to date for you, so you never edit one by hand again. It is an extension for [OneForAll - Forever](https://www.curseforge.com/wow/addons/oneforall-forever): its page and its settings page live in OneForAll's **3rd party plugins** tab (the jigsaw at the right of the tab bar).

## What it does

- **No more editing macros.** Target Finder creates a macro called `OFAFind` and rewrites it whenever your find list changes. Put it on an action bar once and it always targets what you're currently looking for, and marks it with the raid marker you pick.
- **Search instead of typing exact names.** Type part of a name and pick from the matches. With QuestieDB installed, the search covers every mob it knows.
- **Your quests, ready to pick from.** Open **Quests** on the page to see your unfinished quests with their mobs, including the mobs that drop items you need. Shift-click a quest to find all its mobs at once.
- **Rares nearby now.** Rares the game is showing on your minimap appear on the page, just under your quests, as they turn up, nearest first. Click one to target it. Needs no other addon, and sits happily alongside RareScanner.
- **Rares in your zone.** Open **Rares in <zone>** on the page to see the rare mobs known to spawn where you are, nearest first, with how far away. Click one to find it, or shift-click the heading to find them all. Needs QuestieDB; not shown inside dungeons and raids.
- **History and recently seen mobs.** The last ten mobs you looked for, and the mobs you've hovered or targeted, are a click away.
- **Set it from the mob in front of you.** Target a mob and click **Find** on the target frame, pick **Find this mob** from its right-click menu, or hover a mob and press a key you've bound.
- **Several mobs at once.** The macro tries each in turn. Use the arrows to change the order, or the magnifying glass beside a mob to go for just that one.
- **Pings it for you.** The macro pings the mob it finds with the game's own ping, so you and your group can see where it is. It only pings a mob it found, and not again for a few seconds, to stay inside the game's limit on pings. Turn off **Ping the mob found** if you'd rather it didn't.
- **Skips corpses, and unmarks tagged mobs.** Dead mobs are ignored unless you ask for them, and a mob someone else has tagged loses its marker.
- **A button if you'd rather click.** A floating button targets with a click, opens the page with a right-click and finds a service with a shift-click. Shift-drag to move it. Lost it? **Show the button** in Target Finder settings, or `/tf button`, brings it back to the middle of your screen.
- **Find the nearest vendor, repairer or trainer.** Shift-click the floating button and pick a service, a kind of vendor or a profession trainer. Target Finder tells you how far away it is and which way. Needs QuestieDB.
- **Spawn points on the minimap and world map.** Where your mobs are known to spawn, with the nearest one on the minimap's rim when none is in range. Needs QuestieDB.
- **Share your list** with your party, raid or target. They're asked first. Works with CrazyJackUtils players too.
- **On OneForAll's info bar.** Shows the mob you're finding; right-click to drop a mob or clear the list.

## Requirements

- **[OneForAll - Forever](https://www.curseforge.com/wow/addons/oneforall-forever) 6.10.0 or later** for the pages and the info bar. Without it, `/tf` opens a window of its own with the same page and settings.
- **QuestieDB** (comes with Questie) is optional but recommended: it adds every mob to the search, the mobs for your quests, rares in your zone, the nearest services and spawn points.

## Getting started

1. Install OneForAll - Forever and OneForAll - Target Finder, and log in.
2. Type `/tf`, or open OneForAll's **3rd party plugins** tab and pick **Target Finder**.
3. Type a mob's name and press Enter, or open one of your quests or the zone's rares and click a mob.
4. Click **Show target button** and click the button to target.

## Commands

- `/tf`: open or close the page
- `/tf <name>`: find one mob; `/tf + <name>` adds one, `/tf - <name>` removes one
- `/tf button`: bring the floating target button back to the middle of your screen
- `/tf hover`: find the mob under your cursor, or your target
- `/tf list`, `/tf clear`: show or empty the find list
- `/tf share [player]`: share your list with a player, or your group
- `/tf nearest <service>`: find the nearest vendor, repair, banker, trainer and more
- `/tf on`, `/tf off`: turn Target Finder on or off

## Coming from CrazyJackUtils?

Log in once with both installed: your find list, history and settings come over. Then turn off CrazyJackUtils' Target Finder with `/fu finder off`, since both answer `/tf`.
