# How TFC's Christmas / Birthday mode works

Notes from disassembling the Linux server library `tfc/dlls/tfc.so` (Steam build of
Oct 2024, which still has symbols) with `objdump`. Function and variable names below are
the real symbols. The Windows `tfc.dll` behaves the same way but has no symbols.

## Globals

| symbol | meaning |
|---|---|
| `int birthday` | the holiday flag. **Christmas sets it too.** It turns on all the gift behaviour |
| `int christmas` | only changes the banner headline and the voice line |
| `cvar_t tfc_birthday` | server cvar that forces `birthday` |

`CWorld::Spawn()` clears both flags on every map load.

## When the flags are set: `ParseTFServerSettings()`

This runs from `CTeamFortress::ClientConnected()` on the **first client connect after a
map load** (bots count). It calls `localtime(time())` (server local time), then:

```
if (tm_mon == 11 && tm_mday == 25)           christmas = 1;
if (tfc_birthday.value != 0
    || (tm_mon == 7 && tm_mday == 24)        // Aug 24, TeamFortress's birthday
    || christmas == 1)
{
    birthday = 1;
    CBaseEntity *t = CBaseEntity::Create("timer", g_vecZero, g_vecZero, NULL);
    t->m_iCount   = 10;                       // offset 0xa4
    t->SetThink(&CBaseEntity::Timer_Birthday);
    t->pev->nextthink = gpGlobals->time + 60;
}
```

So `tfc_birthday 1` can force Birthday mode on any day, but Christmas mode is hard-wired
to Dec 25. That is why the plugin emulates Christmas itself on other days.

## Gifts

* `CGrenade::setBirthdayModel()` (virtual, vtable slot 136):
  `if (birthday && RANDOM_FLOAT(0,1) < 0.5) { SET_MODEL(models/presentsm.mdl); return 1; }`.
  It is called from the `setModel()` of `CGrenade`, `CTFGrenade` (GL grenades/pipebombs) and
  the conc, EMP, gas, MIRV, nail and napalm hand grenades. Each one is a present 50% of the time.
* `CDetpack::Spawn()`: `birthday ? models/presentlg.mdl : models/detpack.mdl`.
* `CDetpack::DetpackTouch()` and `Timer_DetpackDisarm()` print `#Detpack_disarm_bday`
  ("%s stole %s's birthday present!"). `CDetpack::DetpackExplode()` prints
  `#SpreadsCheer` ("%s spreads good cheer!").
* Rockets and gibs are **not** changed by stock TFC: rockets never call `setBirthdayModel`,
  and TFC player gibs are a client-side event (`EV_TFC_Gibs`) with no holiday code. The
  plugin adds both as optional extras.

All present models and sounds are precached unconditionally (`ClientPrecache`, grenade and
detpack `Precache`), so every TFC client already has them.

## Announcer: `CBaseEntity::Timer_Birthday()`

```
if (m_iCount > 5) {
    m_iCount = 0;
    pev->nextthink = time + RANDOM_FLOAT(180, 240);
    r = RANDOM_FLOAT(0, 1);
    if (r < 0.02)  msg = christmas ? "MERRY CHRISTMAS!!" : "HAPPY BIRTHDAY TEAMFORTRESS!";
    else           msg = <one of 50 trivia lines by 0.02 thresholds>;   // tools/tfc_trivia.json
} else {
    pev->nextthink = time + 1.5;
    m_iCount++;
    UTIL_ClientPrintAll(HUD_PRINTCENTER, msg);
    for each living "player":
        if (m_iCount == 1)       EMIT_SOUND_DYN(CHAN_VOICE, christmas ? "misc/b2.wav" : "misc/b1.wav", 1.0, 0.8, 0, 100);
        else if (m_iCount <= 4)  EMIT_SOUND_DYN(CHAN_ITEM, RANDOM_LONG(0,1) ? "misc/party2.wav" : "misc/party1.wav", 1.0, 0.8, 0, 100);
}
```

Every 3 to 4 minutes the banner prints 6 times, 1.5 s apart. The voice line plays on the
first print and the party horns on prints 2 to 4. The headline itself only shows 2% of the
time; otherwise you get the 1997-era TF trivia ("Death to Potatoes!", "TF Newbie Quote #7",
...). The "Snipers on the Battlements" line passes a double to `%d`, so it printed
garbage in TFC. The plugin uses a random number instead.

## Ricochet

The Ricochet SDK (`ricochet/cl_dll/tf_defs.h` in ValveSoftware/halflife) still declares
`extern BOOL birthday, christmas;` and `tfc_birthday`, because the header was copied from
TFC. No code uses them, and the shipped `mp.dll`/`client.dll` contain no holiday logic.

## Snow

GoldSrc's HL-based clients have no weather entity (`env_snow` exists only in the CS/CZ
client). The plugin sends `TE_PROJECTILE` temp entities to each client. These are
constant-velocity, gravity-free, and removed on impact. They use a tiny SPR_ALPHTEST
billboard sprite, the same sprite type CS uses for `sprites/snow.spr`. Spawn columns must
have sky overhead. In compiled HL maps the point just past a sky face reads as solid, not
`CONTENTS_SKY`, so the test checks the texture name instead (`TraceTexture == "sky"`).
