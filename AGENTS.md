# Working on Arcane Concierge

This file is for anyone who changes the code, people and AI agents alike.

- What the addon does for a player: [README.md](README.md).

## The rules that keep the addon safe

1. **Nothing is sent automatically** unless the user switched it on. Auto-invite and the automatic whispers are the
   only exceptions, and both are off by default. Every other whisper, invite, kick or cast needs a click or a slash
   command. If a change needs another automatic action, ask first.
2. **Log every action and decision** with `AC.Log(category, fmt, ...)`. Players paste the log to get help.
   - Categories: SYS, CHAT, MATCH, REQ, ACT, EVT, TRADE, PRICE, PORTAL, UI, ERR.
   - An `[ERR]` line also prints to chat, so use ERR only for real errors.
3. **Distrust every value the game returns.**
   - Forever has secret values. Check strings with `U.str(v)` (a readable non-empty string or nil) or `U.isSecret(v)`
     before you compare them or call string functions on them.
   - Wrap risky game calls in `pcall`.
4. **Names are opaque.** A character can have a surname ("Name Surname"). Never split a name. Compare names with
   `AC.SameName`.
5. **Protected things.**
   - The portal is cast by a `SecureActionButtonTemplate` button. Its attributes, `Show` / `Hide` and position can
     change only out of combat, so check `InCombatLockdown()` first and redo the change on `PLAYER_REGEN_ENABLED`.
   - `C_FriendList.SendWho` works only from a click.
6. **No real player names** in code, tests, demo data or docs. Logs pasted for help contain real names: replace them
   with invented ones ("Lumi Ödmark", "Name Surname") before they go into a test or an example.
7. **Use the modern API**: `C_Item`, `C_SpellBook`, `C_PartyInfo`, `C_ChatInfo`, `C_Map`, `C_FriendList`.

## Where things go

| Folder | What lives there |
|---|---|
| `Core/` | the namespace, utilities, defaults and migrations, events, the log |
| `Data/` | static game data (the portal cities and their chat words) |
| `Domain/` | state and rules that send nothing: portals known, prices, the matcher, the request registry, guild / friends |
| `Session/` | reacting to the game and to clicks: chat, actions, whispers, group, casts, /who, trade |
| `UI/` | widgets, the client window, the minimap button, slash commands |
| `UI/Settings/` | the settings window (`Settings.lua`) and one file per tab |
| `Tests/` | the offline harness |
| `Tools/`, `Media/` | the logo generator (`python Tools/make_logo.py`) and the logo for the project page |

- **A new file** goes into the folder that matches its job. Add it to `ArcaneConcierge.toc` in the right place: a file
  may only use, at load time, files listed above it.
- **A new settings tab:**
  1. Create `UI/Settings/<Name>Tab.lua` with a `build(page)` function that ends with
     `Config.RegisterTab("<Name>", build)`.
  2. Add the name to `TABS` in `Settings.lua` and the file to the TOC.
  3. Shared row helpers are in `Config.H`.

## Code conventions

- **One module per file.** Each file starts with `local ADDON, AC = ...` and puts its table on `AC`:
  `AC.Requests`, `AC.Session`, `AC.UIClient`...
- **No globals.** Everything is `local` or lives on `AC`.
  - The only globals are the saved variables `ArcaneConciergeDB`, `ArcaneConcierge` (the namespace for debugging),
    the slash command and `ArcaneConcierge_OnCompartmentClick`.
  - The harness fails when a file creates any other global.
- **Load order is the TOC order.** A file may use another module's functions at run time (inside functions) even
  when that module loads later. At load time it may only use files above it in the TOC.
- **Events** go through `AC.On(event, fn)`.
  - Every handler is `pcall`ed and its errors are logged.
  - `AC.OnInit(fn)` runs after the saved variables are loaded, `AC.OnLogin(fn)` at `PLAYER_LOGIN`.
- **Requests change only through `Requests.lua`**: `R.New`, `R.Update` (logs every field), `R.SetStatus`, `R.SetDest`.
  These functions notify the listeners, which redraw the windows once, on the next frame (`R.Notify` is coalesced;
  `R.NotifyNow` redraws at once).
- **Speed of the auto-invite path.** Keep the path from a chat event to `C_PartyInfo.InviteUnit` free of window work:
  `S.OnNewRequest` invites first and shows the window after. A hidden window does not redraw. Measured with 5000
  requests in the history and the windows open: about 3 ms from the chat event to the invite (it was 55 ms before
  the redraws were deferred).
- **Settings switches have one owner**: `AC.SetEnabled`, `S.SetAutoInvite`, `AC.Portals.SetOffer`, `AC.SetAliases`.
  After changing a setting from code, call `AC.RefreshUI()` so every window shows it.
- **Money is copper** (numbers). Show it with `U.formatMoney`, parse it with `U.parseMoney`.
- **Rate limits** ("at most N per minute") keep `GetTime()` stamps in a list and prune it with `U.recent(list, 60)`.
- **Small functions with one job.** Name them after what they return or do (`clientLocation`, `isDuplicate`,
  `tradeRequest`). Put a short comment above anything whose reason is not obvious from the code: game quirks,
  verified behaviour, why a check exists.
- **Text:**
  - Code, comments, log lines and UI text are in English.
  - Use plain words in the UI. The game font has Latin-1 only, so write `->`, not an arrow sign. `·` (`UI.DOT`) and
    `×` work.

## UI conventions

All widgets are in `UI/Widgets.lua`, so the look stays consistent. Use them instead of raw templates.

| Need | Use |
|---|---|
| a window | `UI.NewWindow` (header with icon, title, × close; starts hidden) |
| a section | `UI.SettingsCard(page, title, x, y, w, h)` (settings) or `UI.Card` |
| an action | `UI.Button(parent, text, w, h, onClick, kind)`. kind `"primary"` = the main action (violet), `"quiet"` = secondary or destructive (gray text, red on hover) |
| a destructive action | `UI.ConfirmButton` (two clicks within 5 s) |
| on / off | `UI.Toggle(parent, label, get, set, w, labelLeft)`. In settings rows only the switch is clickable. `"knobFirst"` puts the switch before the label |
| one of a few values | `UI.Segmented(parent, {{value, label}, ...}, w, get, set)` |
| text / number / money | `UI.Edit`, `UI.NumberEdit`, `UI.MoneyEdit`. The setter returns true (saved, green flash) or false (rejected, red flash, old value back) |
| a status chip, counter | `UI.Badge` and `badge:Set(text, color)` |
| an explanation | `UI.Tooltip(frame, title, lines)` or a muted `UI.Label(..., "GameFontDisableSmall")` under the option |

- Colors come from `UI.C`. Do not hard-code new colors.
- Settings pages register a refresh function for each widget in `page.refresh`. `Config.Select` and `refreshPage(page)`
  run them all.
- An option that depends on another one is indented under it and grayed out (`SetDisabledLook`) while the other one
  is off.
- Keep a page calm: a short label, one muted line of explanation, and only the field the selected mode needs.

## How to extend

- **A new setting:**
  1. Add it to `AC.defaults` in `Core.lua`. New scalar keys are merged into old saved variables automatically.
  2. Add its widget to the right card of its tab in `UI/Settings/<Name>Tab.lua`.
  3. Log the change.
- **Changing a default list** (channels, phrases): bump `AC.defaults.version` and add a step to `migrate` in
  `Core.lua`. Existing saved lists are not merged automatically.
- **A new automatic whisper:**
  1. Add it to `autoMessages` in the defaults and to `AUTO_KINDS` in `Messages.lua`.
  2. Call `S.AutoMessage(req, kind)` from the event that should send it.
  3. Add a row in the Messages tab.
- **A new service** (water, food): treat it like portals. Put the destinations and products in a data file, use the
  matcher rules for the chat words, and reuse the request lifecycle in `Domain/Requests.lua` / `Session/Session.lua`.
- **A new destination:** add it to `AC.destinations` in `Destinations.lua` with its faction, level, icon and aliases.

## Development setup

Keep the repo outside the game folder: the CurseForge app replaces `AddOns\ArcaneConcierge` completely on every
install or update, so a repo there gets wiped.

```
C:\src\ArcaneConcierge\                          the git repo
...\Interface\AddOns\ArcaneConcierge\            the release, managed by the CurseForge app
...\Interface\AddOns\ArcaneConcierge_Dev\        a junction to the repo: the development copy
```

- **Create the junction once**, in PowerShell:
  ```
  New-Item -ItemType Junction -Path "<WoW>\_forever_\Interface\AddOns\ArcaneConcierge_Dev" -Target "C:\src\ArcaneConcierge"
  ```
  A change in the repo is in the game after `/reload`. A new file needs a client restart.
- **TOC:** the game loads the TOC named like the folder, so the development copy uses `ArcaneConcierge_Dev.toc`. It is
  generated from the main TOC by `python Tools/make_dev_toc.py`, which you run after any change to the main TOC. The
  harness fails when the two list different files. The package leaves it out.
- **What differs in the development copy:**
  - it shows as "Arcane Concierge [DEV]";
  - its version is "dev";
  - it keeps its own saved variables (`ArcaneConcierge_DevDB`): tests do not touch the real history and log.
  `AC.isDev` and `AC.SAVED_VARIABLES` tell them apart.
- **Enable one copy at a time** in the AddOns list. If both run, the one that loads second (the dev copy) stays off and
  says so in chat (`AC.duplicate`): two copies would fight over the same windows, `/ac` and the minimap button.

## Testing

```
pip install lupa
python Tests/run_harness.py      # --log out.txt saves the addon log of the run
```

- The harness loads every TOC file into Lua 5.1 with a stubbed WoW API and runs more than 350 checks: the matcher,
  the whole request flow, expiry, auto-invite, auto messages, trade, every settings tab, the client window, slash
  commands, migrations.
- It also checks that no `[ERR]` line was logged and no global leaked.
- Run it after every change and add a check for every new behaviour or fixed bug.
- The harness cannot see layout. A changed window needs a look in the game: `/ac demo` fills the client window with
  fake clients, `/ac sim <name> <message>` creates a real request from a fake chat line, `/ac test <message>` runs
  only the matcher.

## Release

1. The version comes from the git tag: the TOC has `## Version: @project-version@`, the packager fills it in, and
   `AC.version` reads it from the TOC (it shows "dev" in an unpackaged copy). Push a tag `vX.Y.Z` to release.
2. Run `python Tests/run_harness.py`: it must pass with no failures.
3. Check that no real player names slipped in (demo data, tests, docs) and that debug options are off by default.
4. The package is the addon folder without the developer files. `.pkgmeta` leaves out `Tests/`, `Tools/`, `Media/Logo.png`,
   `.github`, `README.md`, `AGENTS.md` and `ArcaneConcierge_Dev.toc` for the CurseForge / Wago packager. When you zip it by hand, leave out the same files and `.git`.
