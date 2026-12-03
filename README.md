# GoldSrc Christmas

An AMX Mod X plugin that brings **Team Fortress Classic's hidden Christmas and Birthday
modes** to Half-Life Deathmatch, Deathmatch Classic, Ricochet and Sven Co-op, gives TFC more
control over them, and adds **snowfall** to all of them.

The behaviour was reverse-engineered from TFC's own server library. See
[docs/TFC_HOLIDAY_RE.md](docs/TFC_HOLIDAY_RE.md) for the details.

| | TFC | HLDM | DMC | Ricochet | Sven Co-op |
|---|---|---|---|---|---|
| Grenades → presents | native (50%) / emulated | ✔ | ✔ | n/a | ✔ (incl. monster grenades, classic models) |
| Rockets / spores → presents | ✔ (extra) | ✔ | ✔ | n/a | ✔ |
| Discs → presents | n/a | n/a | n/a | ✔ | n/a |
| Satchel / detpack → big present | native / emulated | ✔ | n/a | n/a | ✔ |
| Gibs → presents | present shower (extra) | ✔ | ✔ | ✔ (heads) | ✔ |
| Banner + voice + party horns | native / emulated | ✔ | ✔ | ✔ | ✔ |
| `say /horn` noisemaker | ✔ | ✔ | ✔ | ✔ | ✔ |
| Snowfall | ✔ | ✔ | ✔ | ✔ | ✔ |

Everything runs on the server. Gifts are a change of the networked model index only, so
hitboxes, hulls and gameplay stay exactly the same. Messages are centre text, sounds are
normal entity sounds, and snow is plain temp-entity messages. No commands are ever sent
to clients, and nothing touches the client binaries.

## Sven Co-op notes

* Needs AMX Mod X **1.10 build 5490 or newer** (the first snapshots with Sven Co-op 5.26
  gamedata) on [metamod-fallguys](https://github.com/hzqst/metamod-fallguys).
  `liblist.gam` must have **one** `gamedll` line pointing at metamod. If the original
  `gamedll "dlls/server.dll"` line is left in as well, metamod loads but AMXX never
  initialises (`amxx plugins` shows 0 plugins).
* Sven clients already have the holiday sounds; the present models and snow sprites
  download from your FastDL like in the other games.
* This runs alongside Sven's own Christmas event (Dec 24-27, `svencoop_event_xmas`) and
  does not replace it.
* Busy Sven maps can be close to the engine's model precache limit. The plugin adds 2 models
  and 2 sprites, and only on days when a mode is active.

## Requirements

* AMX Mod X 1.8.1 or newer (tested on 1.8.2 and 1.9) with **fakemeta** and **nvault**
  (both ship with AMXX).
* The assets below on the server **and** on your FastDL.

## Install

1. Copy `plugins/goldsrc_christmas.amxx` to `addons/amxmodx/plugins/` and add
   `goldsrc_christmas.amxx` to `addons/amxmodx/configs/plugins.ini`.
2. Copy the files in `configs/` to `addons/amxmodx/configs/`. If you skip this, the plugin
   writes defaults on first start.
3. Install the assets into each game folder:
   ```
   python tools/install_assets.py <path>/tfc <path>/valve <path>/dmc <path>/ricochet <path>/svencoop
   ```
   The present models (`models/presentsm.mdl`, `models/presentlg.mdl`) and holiday sounds
   (`sound/misc/b1.wav`, `b2.wav`, `party1.wav`, `party2.wav`) are Valve's TFC files, so
   the script copies them from your own TFC install. The snowflake sprites
   (`sprites/gxmas_snow1.spr`, `gxmas_snow2.spr`) come from this repo. TFC clients already
   have the models and sounds; the other games' clients download them.
4. Put the same files on your FastDL (`sv_downloadurl`) under each game's folder.
5. Change map.

If an asset is missing, the plugin logs it and turns off just that feature; it never
precaches a missing file.

## When it is active

Modes are decided at map start, like TFC does it. Change map after you edit the cfg.

| cvar | default | |
|---|---|---|
| `gxmas_enable` | 1 | master switch |
| `gxmas_christmas` | 1 | 0 off · 1 Dec 25 only (TFC's rule) · 2 **all of December** · 3 forced on |
| `gbday_enable` | 1 | 0 off · 1 on dates in `goldsrc_christmas_birthdays.ini` · 2 forced on |
| `gbday_tfc_native` | 1 | TFC: on a birthday, set `tfc_birthday 1` so tfc.dll runs its own mode (the plugin resets it afterwards) |
| `gxmas_snow` | 1 | 0 off · 1 whenever Christmas mode is on · 2 forced on |
| `gxmas_snow_january` | 0 | 1 = also snow for **all of January** |
| `gbday_snow` | 0 | 1 = also snow on birthdays |
| `gxmas_test_date` | "" | `MM/DD` to pretend it is that day (testing) |

On TFC, Dec 25 and Aug 24 are always handled by tfc.dll itself. The plugin then only adds
its extras (rockets, gib shower, snow) and leaves the announcer and grenades to the game.

### Birthdays: `goldsrc_christmas_birthdays.ini`

You can list as many dates as you like, each with an optional headline:

```
; MM/DD  "Banner headline"
11/19 "HAPPY BIRTHDAY HALF-LIFE!"
04/07 "HAPPY BIRTHDAY, CLAN EXAMPLE!"
01/01
```

## Per-mode settings

Christmas and Birthday each have the same full set of cvars, prefixed `gxmas_` and
`gbday_`, so the two modes can look and sound different:

| suffix | xmas / bday default | |
|---|---|---|
| `_gifts` | 1 / 1 | master switch for gift-wrapping |
| `_gift_projectiles` | 1 / 1 | grenades and rockets |
| `_gift_chance` | 50 / 50 | % per projectile (TFC uses 50) |
| `_gift_big` | 1 / 1 | HLDM satchels / TFC detpacks become the big present |
| `_gift_gibs` | 1 / 1 | gibs (TFC: present shower when a player gibs) |
| `_gift_discs` | 1 / 1 | Ricochet discs (team glow is kept) |
| `_announce` | 1 / 1 | periodic banner and sounds |
| `_announce_first` / `_min` / `_max` | 60 / 180 / 240 | timing in seconds (TFC's values) |
| `_announce_repeats` | 6 / 6 | prints per cycle, 1.5 s apart |
| `_voice` / `_voice_sound` | 1, `misc/b2.wav` / 1, `misc/b1.wav` | voice line on the first print |
| `_party` / `_party_sounds` | 1, `misc/party1.wav;misc/party2.wav` | party horns on prints 2-4 |
| `_banner` | -1 / -1 | -1 auto (TFC trivia on TFC, headline elsewhere) · 0 headline · 1 TFC trivia · 2 your own lines |
| `_headline` | `MERRY CHRISTMAS!!` / (auto) | birthday default: `HAPPY BIRTHDAY!` (`HAPPY BIRTHDAY TEAMFORTRESS!` on TFC) |
| `_headline_chance` | 2 / 2 | % of cycles that show the headline when `_banner` is 1 or 2 |
| `_noisemaker` | 0 / 1 | allow `say /horn` (also `/noisemaker`, or bind `noisemaker`) |
| `_noisemaker_cooldown` | 8 / 8 | seconds |

Your own banner lines go in `goldsrc_christmas_messages.ini`, under `[christmas]` and
`[birthday]` sections. Write `\n` for a line break.

## Snow

Flakes fall only where there is sky overhead, around each player and biased towards
where they are looking. Bots and HLTV get none. Players can type `say /snow` to toggle it
for themselves, and the choice is saved.

| cvar | default | |
|---|---|---|
| `gxmas_snow_density` | 24 | flakes per second per player |
| `gxmas_snow_radius` | 640 | spawn radius |
| `gxmas_snow_height` | 320 | spawn height above the eyes (capped at the sky) |
| `gxmas_snow_speed` | 70 | fall speed in units/s |
| `gxmas_snow_wind_x` / `_y` | 0 | drift |
| `gxmas_snow_budget` | 120 | max live flakes per client. GoldSrc clients have 500 temp entities shared with gibs, nails and so on, so keep headroom (especially in TFC) |

## Admin

* `gxmas_status`: current date, modes and asset state.
* `gxmas_reload`: re-read the birthdays and messages files.
* `gxmas_debug 1`: print every gift swap and snow statistics to the server console.

## Building

```
amxxpc scripting/goldsrc_christmas.sma -iscripting/include -o plugins/goldsrc_christmas.amxx
```

`tools/make_snow_sprites.py` rebuilds the sprites, and `tools/gen_trivia.py` rebuilds
`gxmas_tfc_trivia.inc` from `tools/tfc_trivia.json`.

## License

GPL-3.0. Team Fortress Classic, its models, sounds and trivia text belong to Valve; this
repo ships only the snowflake sprites as art.
