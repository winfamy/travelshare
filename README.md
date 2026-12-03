# TravelShare

A **WoW Forever** add-on (it also loads on Classic Era) that remembers who's selling **warlock summons** and **mage portals**, and shares that list with your guild so you can find a summon even when you're out in the world. Warlocks also get a **Sell Summons** window and pop-up alerts for players asking for a summon.

**Download:** grab `TravelShare-<version>.zip` from the [latest release](https://github.com/winfamy/travelshare/releases/latest). See [Install](#install).

## How do I use this?

1. **Install it.** Unzip the release into `Interface/AddOns` (see [Install](#install)) and log in.
2. **Open the window.** Click the **minimap button** (the portal icon at the edge of your minimap), or type **`/ts`** (or `/travelshare`). Do the same again to close it. Right-click the minimap button, or type `/ts config`, for Settings.
3. **Let it listen.** TravelShare fills the list by itself from chat. Summon offers are picked up anywhere, and portal offers while you're in a capital. Guildmates running TravelShare share theirs with you automatically, and **Sync** pulls their lists right away.
4. **Find a ride.** Open the folder for where you want to go (or type it in the search box, e.g. `brd` or `kargath`) and pick a seller. Prices are listed cheapest first.
5. **Contact the seller.** **Left-click** a listing to whisper them. **Right-click** for more, such as **Invite to group**. **Middle-click** hides an ad you're not interested in.

That's it. Everything below explains the details.

## What it does

- **Records offers from chat.** It reads Trade, `/say`, `/yell` and every other public channel (General, LookingForGroup, Services, custom channels) for things like *"Summons to BRD 5g, inv me"* or *"WTS ports to SW/IF/Darn 2g"*.
  - **Summons** are recorded wherever you are.
  - **Portals** are recorded only while you're in Stormwind, Ironforge, Darnassus, Orgrimmar, Thunder Bluff or Undercity. Trade only exists in capitals, so Trade always counts.

  For each offer it saves:
  - the seller
  - portal or summon
  - the destinations
  - the price (parsed from `1g50s`, `5 gold`, `free`, `tips` and similar)
  - the original message, and where and when it was seen
- **Monitors summon channels everywhere.** If you've joined the `summon` or `summons` channel (`/join summons`), every offer posted there is recorded wherever you are, portals included. TravelShare can also join both channels for you (see Settings).
- **Filters out noise.** Buy requests (`WTB`, `LF port`, …) and questions about who sells (*"anyone selling summon to winterspring?"*, *"who's porting?"*, *"any locks online?"*) are ignored as offers; summon questions show up in Sell Summons instead. An ad from someone who isn't a mage (portals) or warlock (summons) only counts if it reads like an offer (`WTS`, `pst`, `inv`, `tips`, ...). You can also require that portal offers come from a mage and summon offers from a warlock (off by default).
- **Expires listings.** A listing stays for 60 minutes after the seller's last ad. You can set anything from 5 minutes to 24 hours, or keep listings forever. It's removed straight away if the seller says they're done (*"done porting for tonight"*).
- **Shares with your guild.**
  - *Addon users:* new sightings are sent automatically over a hidden guild addon channel. Anyone can click **Sync** to pull guildmates' caches, and a sync also runs automatically at login and when you open the window.
  - *Everyone else:* **Post to Guild** sends a short plain-text list of summon offers (seller, destinations, price), cheapest first, to guild chat. You can also turn on auto-reply, so that when someone types `!summons` or `!travel` in guild chat, one TravelShare user answers. Portals are never posted to guild chat. Guildmates running TravelShare still get them through the hidden add-on channel.

## The window

Open it with `/ts` or the minimap button. Close it with the **x**, Escape, or a right-click anywhere on the window outside a listing.

Listings are filed into collapsible folders. Click a folder to open or close it. Each folder shows how many listings it has and the cheapest price inside. **Expand all** / **Collapse all** sets every folder at once.

| Folder | Sub-folders | Example |
|---|---|---|
| Raids | Each raid | Raids › Molten Core |
| Dungeons | Each dungeon (including Blackrock Mountain) | Dungeons › Blackrock Depths |
| World bosses | Each boss | World bosses › Azuregos |
| Capital cities | Summons to a capital | Capital cities › Orgrimmar |
| Eastern Kingdoms / Kalimdor | Each zone; towns are filed under their zone | Eastern Kingdoms › Badlands (*Kargath*) |
| Other zones | WoW Forever's zones outside the two continents | Other zones › Mount Hyjal |
| Events | Gurubashi Arena, Darkmoon Faire | |
| No destination given | Summon ads that don't name a place | |
| Portals | First, portals leaving from where you are; then every other portal, by destination | Portals › From Orgrimmar (you're here), Portals › Ironforge |

Summon folders come first and portals are listed last. A listing with several destinations (*"summons Gadgetzan / ZF"*) appears in every matching folder.

The **From <your zone> (you're here)** folder holds portals that leave from the city or zone you're standing in, either because the mage said so (*"port to TB from UC"*, *"ports in Org"*, *"@ UC"*) or because you heard them on `/say` or `/yell` there. It follows you as you move, and those portals aren't repeated in the destination folders below it.

Ways to find a summon quickly:
- **Search box:** matches zones, towns, dungeons and raids, including their nicknames (`BRD`, `XR`, `LHC`, `ZF`), plus seller names and the ad text. Matching folders open automatically, and when you search a place, only that place's folder is shown.
- **Type filter:** **All**, **Summons**, **Portals**, **My cache**.
- **Region chips:** **All**, **Raids**, **Dungeons**, **E. Kingdoms**, **Kalimdor**, **Cities**.

| Seller | Type | From | To | Price | Seen | Shared |
|---|---|---|---|---|---|---|
| Class-coloured name | Portal / Summon icon | Portals: where the mage ports from | e.g. Kargath, Blackrock Depths | Shown in coins; free / tips / unknown | Time since the seller's last ad | *via You*, or *via* the guildmate who saw the ad, in their class colour |

**From** (portals only) is where the mage says they're porting from (*"port to Org from UC"*, *"ports in UC"*, *"at UC"*). If they don't say, and you heard them on say or yell, it's the zone you heard them in, shown in grey. Trade doesn't count, because every capital of your faction shares it. Otherwise it shows "-".

Guildmates' classes come from the guild roster and from chat. A name whose class isn't known yet shows in white.

- Inside each folder, listings are sorted by **price** by default, cheapest first, with "tips" and unknown prices last. Click any column header to sort by it; click again to reverse.
- **Settings › Display › Price format** picks how prices are shown: `1g10s`, `1g 10s`, or gold and silver coin icons (the default).
- Hover a row to see the seller's full message, the city and channel it came from, and when it expires.
- **Left-click** a row to open a whisper to the seller.
- **Middle-click** a row to hide that ad. From then on, the same seller posting the exact same text is ignored, whether you see it in chat or a guildmate syncs it. A different ad from them still shows. Only your list changes; guildmates keep theirs. A hidden ad is forgotten a day after it was last posted, and `/ts clear` forgets them all.
- **Right-click** a row for a menu: **Whisper "inv"** sends the seller the word *inv* so they invite you; **Open whisper** opens a whisper to type your own message. **Share in guild chat** posts that one listing to guild chat, like `[TravelShare] Summons BRD 2g - /w Linklock - seen 45s ago`. It is greyed out on portal listings, since only summons go to guild chat. **Right-click** it instead for **Share in party chat**, or **Copy text**, which shows the same line selected so you can press Ctrl+C and paste it anywhere. Click anywhere else or press Escape to close it.

## Selling summons

For warlocks: **Sell Summons** (button in the main window, or `/ts sell`) lists players asking for a summon, e.g. *"WTB summon to Kargath 1g"*, *"LF lock for a summon to BRD"* or *"can someone summon me to ZF"*.
- Requests are read from every chat source, anywhere, and kept for 10 minutes (change this in Settings).
- Requests are shared with guildmates running TravelShare (unless guild sharing is off), so a warlock out in the world sees asks heard in Trade. A shared request shows *via* the guildmate who heard it. **Sync** pulls guildmates' requests along with their offers.
- When someone says they're sorted (*"nvm got one"*), their request is removed, for your guildmates too. **Remove from list** only changes your list, and a guildmate syncing the same ask won't bring it back.
- **All requests** / **To <your zone>** switch between every request and the ones wanting the zone you're in.
- The top line shows the zone you're in and your price there.
- **Left-click** a row to whisper the player. **Right-click** for **Invite to group**, **Whisper offer + invite** (sends your whisper, see below, and invites them), **Open whisper** and **Remove from list**.

### Whisper & prices

**Whisper & prices** (Sell Summons window, or `/ts offer`) sets what you charge and what you whisper when you middle-click an alert.
- **Whisper:** the text sent to the player. `{cost}` becomes your price in the zone you're standing in and `{zone}` that zone's name. The default is *"Hi! I can summon you to {zone} for {cost}. Sending you an invite now."* **Reset to default** brings it back. The line under the box shows exactly what will be sent.
- **Summon price:** a price for the zone you're in, and one for every other zone. Type gold as `5`, `2.5`, `2g50s` or `free`; leave it empty for none. With no price set, `{cost}` says *tips*.
- Zones with their own price are listed below; **x** removes one.
- `/ts price 5` sets the price in the zone you're in, `/ts price default 2g` the price for every other zone, and `/ts price clear` / `/ts price default clear` removes them.

### Alerts

When someone asks for a summon, a card pops up near the top of the screen. It shows their name, then where they want to go in large green text, then what they're offering, the channel and the zone you heard it in. It plays a sound (only when the card actually appears), flashes the taskbar icon, and fades out after 20 seconds (it stays while your mouse is over it).
- Alerts are set per character. They're on by default for warlocks and off for every other class. Any character can switch them on with **Alert me about summon requests** in Settings, by ticking **Alert me in <zone>** in Sell Summons, or with `/ts alerts on`.
- Alerts only appear in zones you've allowed. Tick **Alert me in <zone>** in the Sell Summons window, type `/ts alerts here`, or turn on **Alert in every zone** in Settings.
- Turn on **Only requests to the zone I'm in** to skip requests for other places (for example, BRD requests while you're in Orgrimmar).
- Hover a request in the Sell Summons window to see why it didn't alert, or type `/ts debug` to get a chat line for each skipped alert.
- **Left-click** the card to invite the player, **middle-click** to whisper them your offer (see [Whisper & prices](#whisper--prices)) and invite them, **right-click** to dismiss it, **shift-right-click** to stop alerts until you log in again (or `/ts alerts on`). Drag it to move it. Hover the card to see the whisper it will send.
- Requests shared by a guildmate alert too, as long as they were heard in the last 2 minutes.
- The same player won't alert again for 5 minutes.
- **Test alert** (Sell Summons window or Settings) shows a sample so you can place it. If the card ever ends up somewhere you can't see it, `/ts alerts reset` puts it back at the top centre.

## Trade coverage

`/ts coverage` opens a breakdown of the Trade layers your guild is listening to. On WoW Forever, Trade chat is per layer: a channel named *Trade - English 42* is layer 42's Trade chat.

- **Trade layers:** each layer someone in the guild sees, by number, with how many TravelShare users are on it and who they are, you included. The header lists every covered layer (*3 covered: 7, 42, 46*). Only online guildmates count. Guildmates on an older TravelShare version show up as *Channels unknown*, because older versions don't report their channels.
- **Your channels:** every channel you're in, by number, with the Trade ones highlighted.
- **Guild roster:** every member, online first, with whether they have TravelShare, which version, and which Trade layer they see. Offline members who had it show when it was last seen.

Opening the window (or **Refresh**) asks the guild, and TravelShare users answer within a few seconds. Each user also tells the guild whenever they join or leave a Trade channel. A channel counts as Trade if its name starts with "Trade", or if it delivered Trade chat.

## Settings

Open settings with the **Settings** button, a right-click on the minimap button, `/ts config`, or the game menu under **Options > AddOns > TravelShare**.

- **Guild sharing:** share with guild, auto-reply to `!summons` (summons only), and new-listing notifications.
- **Filtering:** require mage/warlock, and record portals outside capitals.
- **Display:** minimap button, price format, and how long listings are kept (forever, or 5 minutes to 24 hours; default 60 minutes).
- **Chat sources:** Trade, say, yell, the summon channels, and other channels (General, LFG, Services, ...), each on or off.
- **Summon channels:**
  - *Join /summons and /summon for me* joins both channels as permanent channels, so the game rejoins them at every login on every character. Unticking it leaves only the channels TravelShare joined itself, never ones you joined yourself.
  - If you `/leave` one of them by hand, TravelShare won't rejoin it until you untick and re-tick the option.
  - At login it waits until the game has joined its own channels (General, Trade, LocalDefense, LookingForGroup, ...), so those keep their usual numbers and the summon channels come after them. If the game restored a summon channel TravelShare joined ahead of them, TravelShare leaves and rejoins it on your next click on a TravelShare control, so it moves to the end (the game only allows leaving a channel from a click).
  - *Show their messages in chat* puts those channels in your main chat window, or keeps them out of all chat windows while TravelShare still reads them.
  - If the game won't let an add-on join a channel outside a click, the join is retried on your next click on any TravelShare control.
- **Cache:** clear your local cache (click twice to confirm).
- **Summon request alerts:** alerts on or off, every zone or only the zones you picked, sound, how long the card stays, the list of alert zones (with **Clear alert zones**), and how long requests stay in the Sell Summons window.

## Commands

```
/ts                     toggle the window
/ts config              open settings
/ts sync                ask guildmates for their caches
/ts post                post cached summons to guild chat
/ts ttl <minutes>       listing lifetime (default 60; 0 = forever, up to 1440 = 24 hours)
/ts share on|off        guild addon sharing (default on)
/ts autoreply on|off    answer !summons in guild chat (default off)
/ts notify on|off       chat alert when a guildmate shares a new listing
/ts strict on|off       require mage/warlock class (default off)
/ts channel trade|say|yell|summon|other  toggle a chat source
/ts anywhere on|off     record portals outside capitals (testing)
/ts sell                open the Sell Summons window
/ts coverage            Trade channel coverage and who in the guild has TravelShare
/ts alerts on|off|here|test|reset  summon request alerts; "here" allows this zone, "reset" moves the card back
/ts offer               set the alert whisper and your summon prices
/ts price <gold>|clear  your summon price in this zone; /ts price default <gold>|clear for other zones
/ts debug               print why each portal/summon message was recorded or skipped
/ts minimap             toggle the minimap button
/ts test <message>      show how a message would be parsed
/ts clear               wipe your local cache
```

## Install

1. Download `TravelShare-<version>.zip` from the [latest release](https://github.com/winfamy/travelshare/releases/latest).
2. Unzip it into `World of Warcraft/_forever_/Interface/AddOns/` (WoW Forever), or `_classic_era_/Interface/AddOns/` for Classic Era, so you end up with `AddOns/TravelShare/TravelShare.toc`.
3. Restart the game, or `/reload` if it was already running.

Everyone in the guild should run the same version. Older versions on WoW Forever sent only first names, so guildmates' listings could show without a surname or class colour.

The `.toc` lists Interface `16001` (WoW Forever 1.60.1) and `11507` (Classic Era 1.15.7). After a client patch, check the new build in `World of Warcraft/.build.info`. Version `1.60.2`, for example, becomes Interface `16002`. Then update `## Interface:` in `TravelShare.toc`.

On the Forever client's modern engine, some chat data can arrive as protected "secret" values. TravelShare skips those messages rather than raising errors.

**Found a bug or a place TravelShare doesn't recognise?** [Open an issue](https://github.com/winfamy/travelshare/issues/new/choose) and pick the bug report or "missing place or nickname" form. For a bug, include the output of `/ts debug` if you can.

WoW Forever characters have a first and last name (*Panduh Ret*), and the surname sits where the realm name would be. TravelShare uses the full name everywhere: in chat, in sync, and when matching guildmates for class colours.

## How sharing works

Messages are tab-separated on the `TravelShare` addon prefix, sent on the `GUILD` channel:

| Type | Fields |
|---|---|
| `A` (announce) | seller, class, kind, destinations, age in seconds, price, city, channel, original observer, message |
| `R` (closed) | seller, kind, age |
| `Q` (sync request) | (no fields) |
| `H` (hello) | add-on version, the Trade channels you're in |
| `P` (coverage ping) | (no fields); everyone answers with `H` |

Times are sent as "seconds ago", so differences between players' clocks don't matter. Sending is rate-limited to stay under Blizzard's per-prefix addon-message throttle.

To keep guild traffic low:
- A seller who keeps re-posting the same ad is re-broadcast at most every 2 minutes, unless the price or destinations change.
- Sync replies wait a random delay. Any entry another guildmate has just sent is skipped, so ten addon users don't all send the same list.
- Messages for a listing that's already closed are dropped, so old copies can't bring it back.

## Development

`Parser.lua` is plain Lua with no WoW API calls. Cache and sync are tested against a stubbed WoW API in `tests/comm_spec.lua`.

```
pip install lupa        # bundles a real Lua 5.1, same as the game client
python tests/run.py
```

GitHub Actions runs these specs on every push to `main` and on every pull request (`.github/workflows/ci.yml`). It also checks that every file the `.toc` lists exists.

### Releasing

1. Bump `## Version:` in `TravelShare/TravelShare.toc` (and `## Interface:` after a client patch), then commit.
2. Tag that commit with the same version and push the tag:
   ```
   git tag v1.0.3
   git push origin main v1.0.3
   ```
3. `.github/workflows/release.yml` then:
   - runs the specs;
   - fails if the tag doesn't match the `.toc` version;
   - builds `TravelShare-<version>.zip`, which contains the `TravelShare/` folder;
   - publishes a GitHub release with that zip. The release notes are made from `.github/RELEASE_TEMPLATE.md`, filled in with the version, the Interface number and the commits since the previous tag.

Issues use the forms in `.github/ISSUE_TEMPLATE/`: bug report, feature request, and missing place or nickname. Blank issues are turned off.

## Locations

`TravelShare/Locations.lua` lists every place the parser recognises, with its zone, continent and nicknames:
- capital cities
- raids, dungeons and world bosses
- every zone in both continents
- the towns and flight-point hubs inside each zone (Kargath, Booty Bay, Everlook, Light's Hope, Crossroads, ...)
- WoW Forever's own places: Mount Hyjal (Nordrassil, Summit of Eternity, Hyjal Summit, The Barrow Deeps), Riverglades (Powderfuse Port, Farholde Keep, Rog'mar, Krol'dok Stronghold), Shen'dralas (Valanaar), Darkspear Islands and Zephras Isle, plus the new dungeons (Hall of Thanes, Ruins of Lordaeron, Excavation Site, City of Dalaran, The Drowned City, Alcaz Prison, Blackmaw Hold, Shaper's Terrace, Karazhan Crypts, Demon Fall Canyon) and Scarlet Enclave

The same list is used for summon offers and for summon requests in the Sell Summons window. Common misspellings and shorthand are included (*Mt. Hyjal*, *hijal*, *deso*, *DWM*, *1000 needles*, *NSTV*, *lower spire*, ...).

Places the seller is leaving from aren't treated as destinations: *"port to Org from UC"*, *"UC to Org"* and *"UC -> Org"* are all filed under Orgrimmar only.

Longer names win over shorter ones, so "Blackrock Depths" isn't also read as "Blackrock Mountain". Abbreviations that are also English words only count when written in capitals (`IF`, `ST`, `BS`, `SG`).

Many dungeon and raid nicknames (*aqr*, *kc*, *dmnorth*, *stratlive*, *mauradon*, *urbs*, ...) come from the tag dictionary of [LFG Bulletin Board](https://github.com/Vysci/LFG-Bulletin-Board) (MIT License, Copyright (c) 2021 Vysci). Its everyday words (*ruins*, *lower*, *temple*, *live*, *west*, ...) are left out, because outside a dungeon-finder they'd match ordinary chat.

To add a place, add one `add(...)` line. Keep existing ids unchanged, because guildmates exchange listings by id.
