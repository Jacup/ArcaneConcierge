# Arcane Concierge

A World of Warcraft **Forever** addon (interface 16001) for mages who sell portals. It reads chat, spots people asking
for a portal ("wtb port to org", "lf mage uc -> og"), and gives you one window to serve them with a click: whisper,
invite, cast the portal and get the tip.

Nothing is sent on your behalf unless you switch it on. Auto-invite and the automatic whispers are both off by default.

Turning listening on starts a work session. When you turn it off, a summary goes to chat: how long you listened, how
many clients you served and your profit (only when the session earned something).

## Install

Copy the `ArcaneConcierge` folder to `World of Warcraft\_forever_\Interface\AddOns\` and reload the game (`/reload`).

## Using it

- **Minimap button**:
  - left-click: listening on / off;
  - Shift + left-click: the client window;
  - right-click: settings;
  - drag: move it.
- **Client window** (`/ac client`):
  - **Header**: runes in your bags (yellow below 5, red below 3), the Listening switch, the Auto-invite switch.
  - **In progress**: clients in your group.
    - The destination button changes the city. A client with an unknown destination gets an **Ask** button instead.
    - **Cast Portal** buttons: one per destination, because one portal serves everyone going there.
    - A countdown shows how long each open portal lasts.
    - The Zone column follows each client. When a client reaches the destination, the row says **arrived** and the
      Kick button lights up: one click frees the slot for the next client.
    - **Done** / **Next** takes a finished client off the list.
  - **Queue**: everyone else, oldest first, with where they stand, where they want to go and how long they have waited
    (orange or red near expiry).
    - **Whisper** sends your offer, **Inv** invites, **skip** ignores the player for a while, **cancel** removes them.
    - Names are in their class color, like in the chat. Guild members have a green border, friends a blue one.
    - Mages get a **MAGE** chip. By default they are never auto-invited (General tab, "Mage requests": Normal,
      No auto or Hide), because their odd messages about portals sometimes look like a request.
- **Settings** (`/ac`):

| Tab | What is there |
|---|---|
| General | listening, requests to your own city and from mages, auto-invite, timings, interface, diagnostics |
| Messages | the offer and "where to?" whispers, the automatic whispers after your invite, when the client joins and after a tip |
| Portals | your portals from the spellbook, which ones you offer, the chat words for each city |
| Chat | sources (say, yell, whispers, channels), keywords, filters, a message tester |
| Pricing | rune cost, "no rune needed" for the Legacy Tree talent, the minimum price in your offer |
| Requests | earnings, profit and a searchable history of clients: this session, 1 h, 24 h, 7 days or all time |
| Log | everything the addon did; copy it when you need help |

## Commands

```
/ac                    settings              /ac client          client window
/ac on | off           listening             /ac minimap         hide or show the minimap button
/ac test <message>     check a chat message (nothing is sent or recorded)
/ac sim <name> <msg>   fake chat message that creates a real request
/ac demo               fill the client window with fake clients (layout check)
/ac log                the log              /ac help             all commands
```

## Getting help

Open the Log tab and click **Select all**. Press Ctrl+C and paste the log together with a description of what
happened.

## License

Copyright (c) 2026 Iacobus. All rights reserved. You may use the addon for your own play and read its code. You may not
redistribute it or publish modified versions without permission. See [LICENSE](LICENSE).

## For developers

See [AGENTS.md](AGENTS.md) for the conventions and the test harness.
