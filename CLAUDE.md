# Arcane Concierge: project context for Claude Code

The user writes in Polish. Reply in Polish. Code, comments, log lines and UI text are in English.

## What this is

A World of Warcraft **Forever** addon (Blizzard's Classic+, modern client and modern addon API, interface **16001**) that helps a **mage sell portals**. It listens to chat, turns "wtb port to org" style messages into requests, and gives the mage a client window with one-click actions. A later version may also sell water and food (the architecture treats a "service" as a replaceable module; portals are the first one).

Full product spec (flows, UX, risks, roadmap): https://claude.ai/artifact/DJk1VYnidn6cct5MYNpY6t

## Hard rules

1. **Nothing is automatic, except what the user turns on.** The addon reads chat and records requests. Whisper, cast and remove-from-group happen only when the user clicks a button or runs a slash command. The one exception is **auto-invite** (`db.autoInvite`, off by default, toggled in the client window and the General tab; requested by the user 2026-12-01). It invites a new client only for an offered destination that is not my current city (or a whisper "inv"), only when the group is not full and I am the leader, and at most `autoInviteMaxPerMinute` (6) per minute. With `autoInviteKnownOnly` ("only clients in my zone") the client must be known to stand in my zone (General channel, say / yell, "from X", "X -> Y"; /who cannot run without a click), because a client in another city cannot reach my portal. The check runs again when something new is known about a queued client (`S.RecheckAutoInvite`: the location from a /who click, the destination from a repeat message or a whisper reply). The second exception is **auto messages** (`db.autoMessages`, Messages tab, each off by default; requested 2026-12-01): a whisper to the client after my invite, when the client joins, after a tip. Each has one `text` (variants were removed in version 5). When the text needs {destination} and the destination is unknown, the invite / join message is replaced by the Ask message (once per client, `req.askedAt`) and the tip message is skipped. Each is sent once per request after a random delay (`delayMin`..`delayMax`, 1-3 s), re-checked before sending (the invite message is cancelled if the invite failed or the client already joined), at most `maxPerMinute` (10). Whispering from a `C_Timer` callback is not verified in game yet. Do not add other automatic sending without being asked (auto announcing on channels is a planned future feature).
2. **Log every action.** `AC.Log(category, fmt, ...)` writes to `ArcaneConciergeDB.log` (persisted on /reload or logout). The user pastes this log to get help, so every user action, game API result, decision of the matcher and error must be logged. Categories: SYS, CHAT, MATCH, REQ, ACT, EVT, TRADE, PRICE, PORTAL, UI, ERR.
3. **Secret values.** Forever has Midnight's "secret values". Wrap anything read from the game in `U.isSecret()` / `U.S()` before string operations or comparisons. Chat in cities was verified NOT secret, but combat data can be.
4. **Names are opaque strings.** Forever characters can have a surname, so a name has a space ("Name Surname"). Never split names. Use the sender string from the event as is; compare with `AC.SameName`.
5. **Spell casting is protected.** The portal is cast by a `SecureActionButtonTemplate` button that the user clicks. Attributes can only be changed out of combat. The button must register `"AnyDown", "AnyUp"` (the CVar `ActionButtonUseKeyDown` is 1 in Forever; with `AnyUp` only, a click does nothing).
6. Use the modern API (`C_Item`, `C_SpellBook`, `C_PartyInfo`, `C_Map`, `C_ChatInfo`, `C_MerchantFrame`). Old globals `InviteUnit`, `GetMerchantItemInfo`, `GetItemCount` do not exist in Forever.

## Verified in the real game (ACProbe test addon, 2026-12-01)

- Client 1.60.1 (build 71139), TOC 16001, locale enUS. Test character: Horde mage, level 42.
- Spellbook via `C_SpellBook`: "Portal: Orgrimmar" = 11417, "Portal: Undercity" = 11418, teleports 3567/3566/3563. Generic stubs named just "Portal" (249) and "Teleport" (251) exist with `known=false`; ignore them. Tooltip reagents: Rune of Portals (portal), Rune of Teleportation (teleport).
- Items: Rune of Portals = itemID 17032, Rune of Teleportation = 17031. `C_Item.GetItemCount` works.
- Vendor: `GetMerchantNumItems`, `GetMerchantItemLink`, `C_MerchantFrame.GetItemInfo(i)` (table with `price`, `stackCount`) work. Rune of Portals cost 20s, Rune of Teleportation 10s (copper 2000 / 1000), no extended cost.
- Chat: `CHAT_MSG_CHANNEL` in Undercity is readable (no secret text or senders). Channel names look like "Trade - French 16" and "Trade (Services) - French 16". The same message appears on both, so it is deduplicated. Sender strings look like "Name Surname".
- Whisper and invite from code work, including from a chat event handler without any click: `C_ChatInfo.SendChatMessage(msg, "WHISPER", nil, name)` and `C_PartyInfo.InviteUnit(name)`. Tested on yourself ("You can't invite yourself" came from the server, so the call itself was not blocked).
- Secure cast button works with `type=spell`, `spell=<spellID number>` after `RegisterForClicks("AnyDown", "AnyUp")`.
- UI templates that exist: BasicFrameTemplateWithInset, ButtonFrameTemplate, PortraitFrameTemplate, TabSystemTemplate, WowScrollBoxList, WowTrimScrollBar, MinimalScrollBar, UIPanelScrollFrameTemplate, UIPanelButtonTemplate, UIPanelCloseButton, SecureActionButtonTemplate, UICheckButtonTemplate, InputBoxTemplate, UIDropDownMenuTemplate. APIs present: `CreateDataProvider`, `ScrollUtil.InitScrollBoxListWithScrollBar`, `CreateScrollBoxListLinearView`, `Settings.RegisterCanvasLayoutCategory`, `C_FriendList.SendWho`, `C_Map.*`.
- `GetNormalizedRealmName()` returns an empty string. `UnitFullName("player")` returned (name, surname) and whisper targets look like "Name Surname": the second value is probably a surname, not a realm. Matching code accepts `name`, `name surname`, `name-surname` forms.

## Verified with the real addon (first selling session, Undercity, 2026-12-01)

- One full request ran end to end with no `[ERR]`: yell, match, Invite button, joined, Cast Portal, trade 60s tip, completed (profit 40s).
- The UI (both windows, all tabs, the ScrollBox table) runs in the real client.
- Invite to another real player works. `GROUP_ROSTER_UPDATE` fires, `party1` names match the chat sender (two-word names too), `C_Map.GetBestMapForUnit("party1")` gives Undercity (mapID 1458).
- The secure Cast Portal button works from inside our window. `UNIT_SPELLCAST_SUCCEEDED` comes about 8 s after the click.
- Trade: `TRADE_ACCEPT_UPDATE` args are numbers 0/1, `GetTargetTradeMoney` is correct, the partner name via the "NPC" unit token matches, and the money change equals the window amount. **`TRADE_CLOSED` fires twice** per window (handled in `Trade.lua`). **When I accept first and the partner second, there is no "both accepted" `TRADE_ACCEPT_UPDATE`** (only me=1 them=0, then the window closes), so a completed trade is detected by the "Trade complete." info message, the both-accepted event, or my money changing by exactly the offered amount (`Trade.lua`).
- System messages: "X declines your group invitation.", "X is already in a group.", "You have invited X to join your group.", "X joins the party.", "X leaves the party."
- `C_FriendList.SendWho` needs a hardware event: from a typed slash command it works, from a `C_Timer` callback it is blocked (`ADDON_ACTION_BLOCKED addon=ArcaneConcierge function=UNKNOWN()`, while `pcall` still returns true). A small /who result is printed to chat ("|Hplayer:X|h[X]|h: Level 37 Undead Rogue <Guild> - Grom'gol Base Camp") and does not fire `WHO_LIST_UPDATE`. With `C_FriendList.SetWhoToUi(true)` it fires `WHO_LIST_UPDATE` after about 0.3 s, shows no window and no chat line, and `C_FriendList.GetWhoInfo(i)` returns a table with `fullName`, `area`, `level`, `classStr`, `raceStr`, `fullGuildName`. A name with a surname works as a plain filter ("Name Surname").
- In Undercity many portal requests are posted in "General - Undercity", not only Trade. Channel names look like "1. General - Undercity", "2. Trade - French 16", "4. Trade (Services) - French 16".

- The addon's own icons work: `Media/Icon.tga` (TOC IconTexture, window headers) and `Media/IconRound.tga` (minimap button), 64 x 64 32-bit TGA written by Pillow (`Tools/make_logo.py`). New files need a full client restart, not only /reload.
- Minimap button geometry: the classic LibDBIcon numbers (53 x 53 border, icon at 7, -6) put the icon off the hole in Forever; the modern-client numbers work (31 x 31 button, 50 x 50 `MiniMap-TrackingBorder` at TOPLEFT, 24 x 24 background and 18 x 18 icon centered).

## NOT verified in the real game yet

- The flat look (2026-12-01): windows, buttons and edit boxes use `BackdropTemplate` (not in the ACProbe list; the Liminal Passage addon uses it on Forever), the secure Cast buttons are `SecureActionButtonTemplate,BackdropTemplate`. Palette and helpers in `UI/Widgets.lua` (`UI.C`, `UI.Backdrop`, `UI.StyleButton` with kinds primary / quiet, `UI.SetActive`, `UI.Panel`, `UI.Card`, `UI.Badge`, `UI.Toggle`, `UI.Tooltip`). Window header: 32 px bar, close is a "×" (U+00D7) quiet button. Client window (2026-12-01 UX pass): header Listening switch + Auto-invite toggle, two cards; the In progress card resizes to its rows and the queue card fills the rest (`Client.Layout`, out of combat only because the card holds the secure Cast buttons); status chips (IN GROUP, MY CITY, AUTO 12s); wait time turns orange / red before expiry.

- Whisper / Ask buttons to another player, Remove from group, Done / Cancel, changing the destination in the client window.
- Portal duration (`db.portalSeconds`, 60 s, editable in General): 1 minute per Wowhead, not timed in game; the countdown starts at `UNIT_SPELLCAST_SUCCEEDED`.
- Guild / friend detection (2026-12-01): `IsGuildMember(guid)`, `C_FriendList.IsFriend(guid)`, `C_BattleNet.GetGameAccountInfoByGUID`, the guid as the 12th chat event argument, roster names from `GetGuildRosterInfo` (format with surnames unknown).
- Alliance portals (Stormwind, Ironforge 40, Darnassus 50) come from Wowhead only. Forever has no Silvermoon, Exodar, Theramore, Stonard, Shattrath, Dalaran portals (removed 2026-12-01). An unlearned portal is never offered.
- Behaviour of the client window in combat (it holds a protected button, so Show/Hide may be blocked).

## Layout

```
ArcaneConcierge/          the addon and the git repo (lives in World of Warcraft\_forever_\Interface\AddOns\)
  ArcaneConcierge.toc     load order lives here (paths with backslashes)
  README.md               what the addon does, for players
  AGENTS.md               code conventions and how to extend the addon (read it before changing code)
  Core/
    Core.lua              namespace AC, utils (U.*: isSecret, S, str, recent, trim, money), defaults, migrations,
                          event dispatcher AC.On / AC.OnInit / AC.OnLogin, name helpers, AC.Print, AC.RefreshUI
    Log.lua               AC.Log, persistent log in SavedVariables, filters for the Log tab
  Data/
    Destinations.lua      the 6 Forever portal cities (3 per faction, with learn level and icon) and chat aliases;
                          the user can replace a city's aliases (db.portals.aliases). Spell IDs are NOT stored
  Domain/                 state and rules; nothing here sends anything
    Portals.lua           spellbook scan, AC.Portals.CanOffer / SpellFor / OfferedList (unlearned = never offered)
    Pricing.lua           rune cost (vendor read or manual; 0 with `pricing.noReagent`, the Legacy Tree talent),
                          AC.Pricing.MinPrice (modes: off, percent, flat)
    Matcher.lua           pure matching logic, no game API (testable offline)
    Requests.lua          request registry, statuses, expiry (R.Sweep)
    Social.lua            guild member / friend of a client (GUID, guild roster, friend list, /who guild name)
  Session/                reacting to the game and to my clicks
    ChatMonitor.lua       chat events -> filters -> matcher -> requests (read only)
    Session.lua           model (InProgress / Queue), switches (AC.SetEnabled, S.SetAutoInvite), auto-invite rules,
                          user actions (whisper, invite, kick, finish), S.Evaluate (status from cast + tip), trade result
    Messages.lua          placeholders (AC.FormatMessage), manual texts (S.OfferKey, S.ManualText), automatic whispers
                          (S.AutoText, S.AutoMessage: delay, re-check, rate limit, Ask when the destination is unknown)
    Group.lua             who of my clients is in my party (S.RefreshGroup), clients leaving, invite results
    Casting.lua           portal casts: one portal serves the whole party, rune cost split, open portal countdown
    Who.lua               silent /who for one client on a click (SendWho is protected): exact n-"Name" query, server
                          cooldown, previous Who route restored, a foreign /who cancels ours (ideas from Liminal Passage)
    Trade.lua             trade window events -> tip
  UI/
    Widgets.lua           the look (palette UI.C) and every widget: window, card, button kinds, toggle, segmented,
                          badge, edit / number / money fields, confirm button, separator, tooltip, scrolling table
    ClientWindow.lua      client window: header (runes, Listening, Auto-invite), "In progress" = clients in my party
                          (max 4): destination button (or Ask + pick), 2 phase columns, one secure Cast Portal button
                          per destination, open portal countdown; "Queue" = everyone else, oldest first
    ClientDemo.lua        /ac demo: fake clients in every state for checking the layout
    Settings/
      Settings.lua        the settings window, tab registry (Config.RegisterTab) and helpers shared by the tabs (Config.H)
      GeneralTab.lua ... LogTab.lua   one file per tab: General, Messages, Portals, Chat, Pricing, Requests, Log
    Minimap.lua           minimap button: left = listening on / off, shift + left = client window, right = settings
    Slash.lua             /ac and /arcane commands, addon compartment entry
  Tests/
    harness.lua           runs the whole addon in Lua 5.1 against a stubbed WoW API (not in the TOC)
    run_harness.py        test runner (needs `pip install lupa`)
```

Request lifecycle: detected, whispered, invited, joined, paid or cast, then completed. Other final states: declined, timeout, cancelled, skipped. Completed means the portal was cast and a tip was received (`Session.lua`, `S.Evaluate`). A request is "in progress" while the person is in my party (`req.inGroup`, set by `S.RefreshGroup` on `GROUP_ROSTER_UPDATE`); everything else active is the queue. A completed client stays in progress until Next (`S.Dismiss`) or until they leave the group. A client who leaves after the portal or tip becomes completed, before the portal cancelled. One portal serves every client in the group going to that city, so a cast marks all of them and the rune cost is split between them. Skip ignores the player in the addon for `chat.repeatMinutes` (all sources, whispers too); Cancel does not. The client location ("From") comes from "from <city>", "<city> -> <city>" (also ">", "=>") or "<city> to <city>" (only when a known city follows "to") in the message, the "General - <Zone>" channel, or my zone for say / yell, and the real zone after joining. Row buttons ignore clicks for 0.5 s after their list changed (misclick guard). Expiry (`R.Sweep`, every second): an invited client who has not joined within `inviteTimeoutSeconds` (15) disappears (status timeout, `timeoutReason = "invite"`; if they join within 2 minutes the request comes back as joined); detected / whispered requests disappear after `expireSeconds` (60) without activity (the message, a repeat message, my whisper). Clients in my group never expire. Money is stored in copper.

## Testing

```
pip install lupa
python Tests/run_harness.py      # add --log out.txt to save the addon log of the run
```

The harness checks the matcher on real chat samples, the whole chat to request to whisper to invite to join to cast to trade to completed flow, that nothing is sent automatically, expiry, secret values, every UI tab and the slash commands, and that no `[ERR]` line is logged. Run it after every change and extend it with new cases. It cannot find layout or template problems in the real client.

Slash commands useful while developing: `/ac test <message>` (matcher only, no side effects), `/ac sim <name> <message>` (fake chat message that creates a real request), `/ac debug on` (log every evaluated message), `/ac log` (copyable log).

## Known gaps and ideas (not done yet)

- No blacklist, per-player cooldown or rate limit (not needed while nothing is automatic; needed before any auto-whisper).
- Settings are not registered in Blizzard's Settings panel.
- Saved lists are not merged with new defaults automatically. When changing `AC.defaults.chat` lists, bump `AC.defaults.version` and add a step to `migrate` in `Core.lua` (version 2 added the General channel and the intents buy and buying; version 3 replaced `expireMinutes` with `expireSeconds` and `inviteTimeoutSeconds`; version 4 turned each auto message `text` into `texts`, 3 variants; version 5 went back to one `text`, the first non-empty variant).
- Auto-invite exists but is not yet tested in the real game ("X is already in a group." usually means another mage was faster, so speed matters).
- Location lookup (/who) cannot run in the background (protected). It runs on clicks: Whisper / Inv in the queue when the location is unknown, or a click on the From cell.
- Planned: automatic announcing on channels, water and food services, optional auto remove-from-group after the trade, a dry-run mode, location from `/who` before the invite.
