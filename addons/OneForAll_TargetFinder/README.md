# OneForAll - Target Finder

Target Finder from [CrazyJackUtils](https://github.com/jackmcguire1/CrazyJackUtils), as an extension of OneForAll - Forever. The logic is CrazyJackUtils' (`Finder.lua`, and its tests); what's new is where it shows: one page in OneForAll's window through `OneForAll_API` (the finder, with its settings underneath), and an info bar element.

`DESCRIPTION.md` is the CurseForge page, `CHANGELOG.md` the notes for the version being released.

## Files

| File | What it holds | Tested |
|---|---|---|
| `Core.lua` | Saved variables, events, `ns.Safe`, on/off, bringing a CrazyJackUtils find list over | yes |
| `Finder.lua` | Everything the finder decides: the macro, the list, search, quests, QuestieDB, services, pins, sharing, `/tf` | yes |
| `FinderUI.lua` | The floating secure button and its services menu, the target frame's button and menu, tooltips, minimap and world map pins, the share prompt | no |
| `Page.lua` | The page, one centred column in a scroll frame: how it works, search, the find list, what to pick from, then the settings. The magnifying glasses are secure buttons on `UIParent` laid over it, hidden while their row is scrolled out of view | no |
| `Host.lua` | The only file that touches OneForAll: `RegisterPanel` (the page), `RegisterInfoBarElement`, `OpenPanel`. Without OneForAll, a window of its own | registration and the info bar, against a fake API |

## OneForAll's API

OneForAll 6.10.0 added `OneForAll_API`; its `API.md` ships in OneForAll's addon folder and is the only part of OneForAll to rely on. What this addon uses:

- `RegisterPanel({ create = ... })` for the page, settings included: one card, so the plugins tab isn't crowded. `OpenPanel` for `/tf`.
- `RegisterInfoBarElement` and `RefreshInfoBarElement` for the find list on the info bar.
- `IsWindowShown` and `ToggleWindow`, so `/tf` closes the window when the page is already up.

API.md's rules that shape the code:

- **OneForAll is optional** (`## OptionalDeps`), and the addon must work with it off: `Host.lua` falls back to its own window.
- **No secure frames on the page.** OneForAll's window opens in combat. The magnifying glasses stay children of `UIParent`, placed over the rows and hidden in combat, as in CrazyJackUtils.
- **Don't anchor to OneForAll's frames.** The glasses are placed by screen position and follow the page while it's open.
- **Settings stay in our own SavedVariables** (`OneForAllTargetFinderDB`); the page's checkboxes read and write them.

## Differences from CrazyJackUtils

- The macros are `OFAFind` and `OFAFindOne`, not `FUFind` and `FUFindOne`, so both addons can be installed.
- The window and the options panel are one OneForAll page, the settings under the finder. `/tf on|off|errors|debug` replace `/fu finder ...`.
- Sharing uses the same addon message prefix and format (`CJUFind`, version 1), so players of either addon can share.
- Frames, bindings and globals are named `OneForAllTargetFinder...`.
