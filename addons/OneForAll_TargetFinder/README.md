# OneForAll - Target Finder

Target Finder from [CrazyJackUtils](https://github.com/jackmcguire1/CrazyJackUtils), as an extension of OneForAll - Forever. The logic is CrazyJackUtils' (`Finder.lua`, and its tests); what's new is where it shows: a page and a settings page in OneForAll's window through `OneForAll_API`, and an info bar element.

`DESCRIPTION.md` is the CurseForge page, `CHANGELOG.md` the notes for the version being released.

## Files

| File | What it holds | Tested |
|---|---|---|
| `Core.lua` | Saved variables, events, `ns.Safe`, on/off, bringing a CrazyJackUtils find list over | yes |
| `Finder.lua` | Everything the finder decides: the macro, the list, search, quests, QuestieDB, rares nearby and in your zone, services, pins, sharing, `/tf` | yes |
| `FinderUI.lua` | The floating secure button and its services menu, the target frame's button and menu, tooltips, minimap and world map pins, the share prompt | no |
| `Page.lua` | The page: a line on how it works, then search and the find list beside what to pick from (quests, rares nearby and in your zone, history, seen mobs, services). The magnifying glasses are secure buttons on `UIParent` laid over it, hidden while their row is scrolled out of view | no |
| `Host.lua` | The only file that touches OneForAll: `RegisterPanel` (the page, and the settings as rows OneForAll draws), `RegisterInfoBarElement`, `OpenPanel`. Without OneForAll, a window of its own | registration, the settings rows and the info bar, against a fake API that applies API.md's limits |

## OneForAll's API

OneForAll 6.10.0 added `OneForAll_API`; its `API.md` ships in OneForAll's addon folder and is the only part of OneForAll to rely on. What this addon uses:

- `RegisterPanel({ create = ... })` for the finder page: two columns sized to fit OneForAll's plugin area (about 830 x 535 at its smallest window) without scrolling. API.md gives plugins no widgets for a page of their own, so this one is drawn with the game's own templates.
- `RegisterPanel({ settings = rows })` for the settings: OneForAll draws the switches, drop-down and buttons in its own look. `RefreshPanel` when `/tf on|off` changes a setting outside the page, `OpenPanel` for `/tf` and the info bar.
- `RegisterInfoBarElement` and `RefreshInfoBarElement` for the find list on the info bar.
- `IsWindowShown` and `ToggleWindow`, so `/tf` closes the window when the page is already up.

API.md's rules that shape the code:

- **OneForAll is optional** (`## OptionalDeps`), and the addon must work with it off: `Host.lua` falls back to its own window.
- **No secure frames on the page.** OneForAll's window opens in combat. The magnifying glasses stay children of `UIParent`, placed over the rows and hidden in combat, as in CrazyJackUtils.
- **Don't anchor to OneForAll's frames.** The glasses are placed by screen position and follow the page while it's open.
- **Settings stay in our own SavedVariables** (`OneForAllTargetFinderDB`); the rows only `get` and `set` them.

## Pinging the mob found

`ping` (on by default) adds `/ping [@target,exists,nodead] Ping` to both macros, after the marker. `Ping` is what players already use in their own macros: it's no ping type the game knows, so the game picks one for the mob, as it does for the ping key. The line costs 35 of the macro's 255 characters, so with it on the main macro holds one fewer long name. The game rate limits pings, so:

- the condition means a miss never pings;
- when the target changes to a mob on the list, or the one a magnifying glass last went for, `Pinged` takes the line out of both macros for 5 seconds, or until `C_Ping.GetCooldownInfo` says the game's cooldown ends (at most 30). Pressing the macro again on the same mob then targets and marks it without pinging;
- in combat the macro can't change, so nothing is taken out and the game's own limit applies. A wait that ends in combat puts the line back on `PLAYER_REGEN_ENABLED`.

The edit waits a frame after the target changes, so it never lands while the macro is running. Untested in game: whether Forever's `/ping` takes `@target`, whether `C_Ping.GetCooldownInfo` exists there and what clock its `endTimeMs` uses (read as `GetTime()` in ms, and ignored if missing or failing).

## Differences from CrazyJackUtils

- The macros are `OFAFind` and `OFAFindOne`, not `FUFind` and `FUFindOne`, so both addons can be installed.
- The window and the options panel are one OneForAll page, the settings under the finder. `/tf on|off|errors|debug` replace `/fu finder ...`.
- Sharing uses the same addon message prefix and format (`CJUFind`, version 1), so players of either addon can share.
- Frames, bindings and globals are named `OneForAllTargetFinder...`.
- **Rares nearby now**: the game's own vignettes (`C_VignetteInfo`), the same source RareScanner watches. RareScanner has no public API and its data isn't ours to use, so nothing reads it. Rares are the `VignetteKill` and `VignetteKillElite` atlases on a creature. Skipped inside instances; `VIGNETTE_MINIMAP_UPDATED` and `VIGNETTES_UPDATED` redraw the page at most twice a second.
- **Rares in your zone**: QuestieDB's NPCs of rank 2 (rare elite) and 4 (rare) whose spawn points are on the zone map you're on (`C_Map.GetBestMapForUnit`, climbing from a town or cave map to its zone). Skipped inside instances (`IsInInstance`, a secret or failing answer counting as inside), where the map and your position aren't given and QuestieDB has no spawn points.
