# OneForAll Collection

Addons that extend [OneForAll - Forever](https://www.curseforge.com/wow/addons/oneforall-forever), the WoW Forever companion, through its public API (`OneForAll_API`, added in OneForAll 6.10.0). Each addon is its own folder under `addons/`, released and uploaded to its own CurseForge project.

| Addon | What it does | CurseForge |
|---|---|---|
| [OneForAll - Target Finder](addons/OneForAll_TargetFinder) | Pick the mobs you're looking for; a macro and a button target them. A page and a settings page in OneForAll's window. | [1861650](https://www.curseforge.com/projects/1861650) |
| OneForAll - Collections | *Planned:* guides to collectables, such as the Scarlet Banner. | *planned* |

## Layout

```
addons/
  OneForAll_TargetFinder/      an addon: what ships in its zip
    OneForAll_TargetFinder.toc
    *.lua, Bindings.xml
    CHANGELOG.md               release notes for its next version (not shipped)
    DESCRIPTION.md             its CurseForge page (not shipped)
    README.md                  notes for working on it (not shipped)
spec/
  helpers/wow.lua              a fake WoW client for the tests
  target_finder/               one folder of busted specs per addon
tools/build.py                 checks, zips and installs the addons; lists them for CI
.github/workflows/             checks, drafts releases and uploads to CurseForge, per addon
```

An addon is any folder under `addons/` with a `.toc` of the same name. Tooling and CI find them on their own.

## Working on it

```sh
mise install && mise run setup   # once: Lua 5.1, luacheck, busted, LuaLS, the WoW API annotations
mise run lint                    # luacheck, lua-language-server, actionlint
mise run test                    # busted, every addon's specs
mise run build                   # checks every TOC lists its Lua files
WOW_ADDONS=".../_forever_/Interface/AddOns" mise run install   # copy the addons into WoW
uv run tools/build.py --addon OneForAll_TargetFinder --zip     # dist/OneForAll_TargetFinder.zip
```

## Releasing

Each addon has its own version (`## Version` in its TOC, calendar style: `<year>.<ISO week>.<release that week>`), its own tag (`<addon>-v<version>`, e.g. `OneForAll_TargetFinder-v2026.50.1`) and its own CurseForge project.

1. **Pull request** (`development.yml`): lint and test once, then build every addon's zip in a matrix.
2. **Push to `main`** (`production.yml`): the same checks, then a matrix job per addon drafts a GitHub release for its version, with its `CHANGELOG.md` as the notes, unless that version is already published. Bump an addon's version to release it; the others are left alone.
3. **Publish the draft** (`curseforge.yml`): the tag says which addon, its TOC's `## X-Curse-Project-ID` says which CurseForge project, and the zip is uploaded there. It can be re-run for any tag from the Actions tab.

### Setting up CurseForge for an addon

1. Create the project on CurseForge (WoW, Forever), using the addon's `DESCRIPTION.md` as its page.
2. Put the project ID in the addon's TOC: `## X-Curse-Project-ID: 123456`. Until then the upload is skipped with a notice.
3. Once for the repo: an API token from <https://legacy.curseforge.com/account/api-tokens> as the `CF_API_TOKEN` secret.
4. `## X-Curse-Relations: <slug>:<type>,...` adds relations to each upload, e.g. `oneforall-forever:optionalDependency`.

## Adding an addon

1. `addons/OneForAll_<Name>/OneForAll_<Name>.toc` with `## Interface`, `## Title: OneForAll - <Name>`, `## Version`, `## OptionalDeps: OneForAll` and `## X-Curse-Project-ID`.
2. Use OneForAll only through `OneForAll_API`, as its `API.md` describes, and keep working when OneForAll is off. `addons/OneForAll_TargetFinder/Host.lua` is the pattern.
3. Its own globals and saved variables, prefixed with its folder name, added to `.luacheckrc` and `.luarc.json`.
4. Specs in `spec/<name>/`, loading it with `spec/helpers/wow.lua`.
5. `CHANGELOG.md` and `DESCRIPTION.md` beside its TOC.

Nothing in the workflows needs changing.

## License

Apache-2.0. OneForAll itself is GPL-3.0-or-later by Smoergi; these addons only call its public API and copy none of its code.
