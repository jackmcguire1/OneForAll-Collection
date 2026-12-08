# Working on OneForAll Collection

A repo of World of Warcraft addons for the WoW: Forever client (Interface 16001) that extend OneForAll through its public API. `README.md` describes the layout, tooling and release process; read it first, and the addon's own `README.md` before changing it.

## Commands

```sh
mise install && mise run setup   # once
mise run lint                    # luacheck, lua-language-server, actionlint
mise run test                    # busted
mise run build                   # checks every .toc lists every .lua file
```

Run lint and test before calling a change done. Both must pass in CI.

## OneForAll

- Use OneForAll **only** through `OneForAll_API`, as described in the `API.md` in OneForAll's addon folder (6.10.0 or later). Its tables, frames, functions and saved variables are private. There is no source repository for OneForAll; when the API matters, read `API.md` from an installed copy rather than guessing.
- OneForAll is an optional dependency. Every addon must load and work with it off.
- Keep everything that calls `OneForAll_API` in one file per addon (`Host.lua`), and test it against a fake API that enforces API.md's limits (`spec/target_finder/host_spec.lua`).
- No secure frames on a OneForAll page: its window opens in combat. Don't anchor to OneForAll's frames.

## Nothing here runs in a real client

There is no WoW client in CI. The tests run against a fake client in `spec/helpers/wow.lua`.

- Put logic where the tests can load it, and keep frames, textures and menus in UI files the tests don't load.
- Say plainly in your summary which parts are untested in game. Do not claim a UI change works.

## WoW rules that shape the code

- **Addons can't target units.** Targeting goes through a macro or a secure button the player presses.
- **Nothing protected changes in combat.** Check `InCombatLockdown()`, defer to `PLAYER_REGEN_ENABLED`.
- **Never create a macro at login.** Only edit one that exists; create on a player action. A macro holds 255 characters.
- **Values from the game can be secret** in instances and combat. Pass them through `ns.Plain` first.
- **Code the game calls often goes through `ns.Safe`.**
- **QuestieDB is optional.** Guard every use of `NpcDB`, `QuestDB`, `ItemDB` and `LibQuestieDB`.

## Conventions

- Lua 5.1, two-space indent, comments that say why.
- Globals and frame names start with the addon's folder name (`OneForAllTargetFinder...`). A new global goes in `.luacheckrc`, and in `.luarc.json`'s `diagnostics.globals` if lua-language-server doesn't know it.
- Settings live in the addon's own SavedVariables.

## With every player-facing change, in the addon's folder

- `README.md` where the change affects how it works.
- `DESCRIPTION.md`: the CurseForge page, written for players, pasted into CurseForge by hand.
- `CHANGELOG.md`: only the notes for the version being released; it becomes the release notes.
- `## Version` in its TOC: bump it if the current version has already been published.

## Releasing

Pushing to `main` drafts a GitHub release per addon whose version isn't published. Publishing one uploads it to that addon's CurseForge project. Commit, push and publish only when asked.
