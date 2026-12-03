/*
 * GoldSrc Christmas  -  TFC-style Christmas / Birthday mode + snowfall
 * for Team Fortress Classic, Half-Life Deathmatch, Deathmatch Classic
 * and Ricochet (AMX Mod X 1.8.1+, fakemeta + nvault).
 *
 * Copyright (C) 2026 AgitationSkeleton
 *
 * This program is free software: you can redistribute it and/or modify
 * it under the terms of the GNU General Public License as published by
 * the Free Software Foundation, either version 3 of the License, or
 * (at your option) any later version.
 *
 * This program is distributed in the hope that it will be useful,
 * but WITHOUT ANY WARRANTY; without even the implied warranty of
 * MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
 * GNU General Public License for more details.
 *
 * You should have received a copy of the GNU General Public License
 * along with this program.  If not, see <https://www.gnu.org/licenses/>.
 *
 * ---------------------------------------------------------------------
 * What TFC itself does (recovered from tfc.so, see docs/TFC_HOLIDAY_RE.md):
 *   - On the first client connect of a map, tfc.dll checks localtime():
 *       Dec 25                      -> christmas = 1, birthday = 1
 *       Aug 24 or tfc_birthday != 0 -> birthday = 1
 *   - birthday = 1 turns hand/GL grenades into models/presentsm.mdl (50%)
 *     and detpacks into models/presentlg.mdl.
 *   - A "timer" entity first thinks 60 s in, then every 180-240 s prints a
 *     centre banner 6 times, 1.5 s apart.  On the first print every live
 *     player emits misc/b2.wav (Christmas) or misc/b1.wav (birthday) on
 *     CHAN_VOICE; on prints 2-4 they emit misc/party1|2.wav on CHAN_ITEM.
 *     The banner is the holiday headline 2% of the time, otherwise one of
 *     50 old TF trivia lines.
 * This plugin re-implements that for the other GoldSrc games, lets TFC
 * keep its native code where possible, and adds snowfall. Christmas and
 * Birthday mode each have their own full set of cvars (gxmas_* / gbday_*).
 *
 * Everything is server-side: model-index swaps, sounds, centre text and
 * temp-entity messages. No commands are ever sent to clients.
 */

#include <amxmodx>
#include <amxmisc>
#include <fakemeta>
#include <nvault>
#include <gxmas_tfc_trivia>

#define PLUGIN  "GoldSrc Christmas"
#define VERSION "1.1.0"
#define AUTHOR  "AgitationSkeleton"

new const MDL_PRESENT_SM[] = "models/presentsm.mdl";
new const MDL_PRESENT_LG[] = "models/presentlg.mdl";
new const SPR_SNOW[][]     = { "sprites/gxmas_snow1.spr", "sprites/gxmas_snow2.spr" };

new const CFG_FILE[]       = "goldsrc_christmas.cfg";
new const BDAY_FILE[]      = "goldsrc_christmas_birthdays.ini";
new const MSG_FILE[]       = "goldsrc_christmas_messages.ini";

enum { GAME_OTHER = 0, GAME_HL, GAME_TFC, GAME_DMC, GAME_RICO, GAME_CS, GAME_SVEN };
enum { KIND_PROJ = 0, KIND_BIG, KIND_GIB, KIND_DISC };

// ---------------------------------------------------------- per-mode settings
#define MODE_XMAS 0
#define MODE_BDAY 1
new const MODE_PREFIX[2][] = { "gxmas", "gbday" };
new const MODE_NAME[2][]   = { "Christmas", "Birthday" };

enum
{
	S_GIFTS = 0, S_GIFT_PROJ, S_GIFT_CHANCE, S_GIFT_BIG, S_GIFT_GIBS, S_GIFT_DISCS,
	S_ANNOUNCE, S_ANN_FIRST, S_ANN_MIN, S_ANN_MAX, S_ANN_REPEATS,
	S_VOICE, S_VOICE_SOUND, S_PARTY, S_PARTY_SOUNDS,
	S_BANNER, S_HEADLINE, S_HEADLINE_CHANCE,
	S_NOISEMAKER, S_NOISE_CD,
	S_COUNT
};

new const SET_NAME[S_COUNT][] =
{
	"gifts", "gift_projectiles", "gift_chance", "gift_big", "gift_gibs", "gift_discs",
	"announce", "announce_first", "announce_min", "announce_max", "announce_repeats",
	"voice", "voice_sound", "party", "party_sounds",
	"banner", "headline", "headline_chance",
	"noisemaker", "noisemaker_cooldown"
};

new const SET_DEF[2][S_COUNT][] =
{
	{   // Christmas
		"1", "1", "50", "1", "1", "1",
		"1", "60", "180", "240", "6",
		"1", "misc/b2.wav", "1", "misc/party1.wav;misc/party2.wav",
		"-1", "MERRY CHRISTMAS!!", "2",
		"0", "8"
	},
	{   // Birthday
		"1", "1", "50", "1", "1", "1",
		"1", "60", "180", "240", "6",
		"1", "misc/b1.wav", "1", "misc/party1.wav;misc/party2.wav",
		"-1", "", "2",
		"1", "8"
	}
};

new const SET_HELP[S_COUNT][] =
{
	"master switch for gift-wrapping in this mode",
	"grenades / rockets become small presents",
	"% chance per projectile (TFC uses 50)",
	"satchels (HLDM) / detpacks (TFC) become the big present",
	"gibs become presents (TFC: present shower on gib deaths)",
	"Ricochet discs become presents (uses gift_chance)",
	"periodic centre banner + sounds",
	"seconds after map start before the first banner cycle is picked",
	"min seconds between banner cycles",
	"max seconds between banner cycles",
	"banner prints per cycle, 1.5 s apart (TFC: 6)",
	"voice line on the first print of each cycle",
	"voice sound (relative to sound/); map change to apply",
	"noisemakers on prints 2-4 of each cycle",
	"party/noisemaker sounds, ; separated (max 4); map change to apply",
	"-1 auto (TFC trivia on TFC, headline elsewhere) | 0 headline only | 1 TFC trivia | 2 lines from goldsrc_christmas_messages.ini",
	"headline text (empty birthday headline = HAPPY BIRTHDAY[ TEAMFORTRESS]!)",
	"% of cycles showing the headline when banner is 1 or 2 (TFC: 2)",
	"say /horn noisemaker for players during this mode",
	"seconds between noisemaker uses per player"
};

new g_pc[2][S_COUNT];

// ---------------------------------------------------------- global cvars
new pc_enable, pc_christmas, pc_bday, pc_bday_tfc_native;
new pc_snow, pc_snow_january, pc_snow_bday;
new pc_snow_density, pc_snow_radius, pc_snow_height, pc_snow_speed;
new pc_snow_wind_x, pc_snow_wind_y, pc_snow_budget, pc_snow_debug;
new pc_test_date, pc_log;

#define MAX_RULES       32
#define MAX_BIRTHDAYS   64
#define MAX_LINES       64
#define MAX_PARTY       4

#define TASK_ANNOUNCE   7100
#define TASK_SNOW       7200
#define TASK_REEVAL     7300
#define TASK_GIB        7400

#define SNOW_TICK       0.2
#define FLAKE_SLOTS     256

#define CHAN_VOICE_     2
#define CHAN_ITEM_      3
#define ATTN_TFC        0.8
#define EF_NODRAW_      128
#define CONTENTS_SKY_   -6

// ---------------------------------------------------------- state
new g_iGame;
new g_szMod[32];

new bool:g_bXmas, bool:g_bBday, bool:g_bSnow, bool:g_bHoliday;
new g_iMode;                   // MODE_XMAS / MODE_BDAY (Christmas wins if both)
new bool:g_bTfcNative;
new bool:g_bGifts, bool:g_bAnnouncer;
new bool:g_bHaveGiftAssets, bool:g_bHaveVoice, bool:g_bHaveSnow;
new g_szBdayMsg[128];

new g_iPresentSm, g_iPresentLg;
new g_iSnowSpr[2];

new g_szVoice[64];
new g_szParty[MAX_PARTY][64];
new g_iParty;

new Trie:g_tRules;
new g_iRuleKind[MAX_RULES];
new bool:g_bRuleNative[MAX_RULES];
new g_szRuleClass[MAX_RULES][32];
new g_iRules;

new g_iBdayMonth[MAX_BIRTHDAYS], g_iBdayDay[MAX_BIRTHDAYS];
new g_szBdayText[MAX_BIRTHDAYS][128];
new g_iBirthdays;

new g_szLines[2][MAX_LINES][160];
new g_iLines[2];

new g_iAnnCount = 99;
new g_szAnnMsg[192];

new bool:g_bSnowOff[33];
new Float:g_fSnowAcc[33];
new Float:g_fFlakeExp[33][FLAKE_SLOTS];
new g_iFlakeHead[33];
new g_iVault = INVALID_HANDLE;
new g_iDbgSent, g_iDbgTried, g_iDbgSky, Float:g_fDbgNext;

new Float:g_fNextHorn[33];
new g_iMaxPlayers;

// ======================================================================
//  startup
// ======================================================================

public plugin_precache()
{
	register_plugin(PLUGIN, VERSION, AUTHOR);
	register_cvar("goldsrc_christmas_version", VERSION, FCVAR_SERVER | FCVAR_SPONLY);

	pc_enable          = register_cvar("gxmas_enable",          "1");
	pc_christmas       = register_cvar("gxmas_christmas",       "1");  // 0 off | 1 Dec 25 | 2 all December | 3 forced
	pc_bday            = register_cvar("gbday_enable",          "1");  // 0 off | 1 configured dates | 2 forced
	pc_bday_tfc_native = register_cvar("gbday_tfc_native",      "1");

	pc_snow            = register_cvar("gxmas_snow",            "1");  // 0 off | 1 with Christmas mode | 2 forced
	pc_snow_january    = register_cvar("gxmas_snow_january",    "0");
	pc_snow_bday       = register_cvar("gbday_snow",            "0");  // 1 = snow on birthdays too
	pc_snow_density    = register_cvar("gxmas_snow_density",    "24");
	pc_snow_radius     = register_cvar("gxmas_snow_radius",     "640");
	pc_snow_height     = register_cvar("gxmas_snow_height",     "320");
	pc_snow_speed      = register_cvar("gxmas_snow_speed",      "70");
	pc_snow_wind_x     = register_cvar("gxmas_snow_wind_x",     "0");
	pc_snow_wind_y     = register_cvar("gxmas_snow_wind_y",     "0");
	pc_snow_budget     = register_cvar("gxmas_snow_budget",     "120");
	pc_snow_debug      = register_cvar("gxmas_debug",           "0");  // 1 = print swap/snow stats every 10 s

	pc_test_date       = register_cvar("gxmas_test_date",       "");
	pc_log             = register_cvar("gxmas_log",             "1");

	new name[48];
	for (new m = 0; m < 2; m++)
	{
		for (new s = 0; s < S_COUNT; s++)
		{
			formatex(name, charsmax(name), "%s_%s", MODE_PREFIX[m], SET_NAME[s]);
			g_pc[m][s] = register_cvar(name, SET_DEF[m][s]);
		}
	}

	get_modname(g_szMod, charsmax(g_szMod));
	if (equali(g_szMod, "valve") || equali(g_szMod, "valve_hd"))      g_iGame = GAME_HL;
	else if (equali(g_szMod, "tfc"))                                   g_iGame = GAME_TFC;
	else if (equali(g_szMod, "dmc"))                                   g_iGame = GAME_DMC;
	else if (equali(g_szMod, "ricochet"))                              g_iGame = GAME_RICO;
	else if (equali(g_szMod, "cstrike") || equali(g_szMod, "czero"))   g_iGame = GAME_CS;
	else if (equali(g_szMod, "svencoop"))                              g_iGame = GAME_SVEN;
	else                                                               g_iGame = GAME_OTHER;

	exec_config();
	load_birthdays();
	load_messages();
	evaluate_modes(true);

	if (g_bHoliday)
	{
		g_bHaveGiftAssets = precache_model_checked(MDL_PRESENT_SM, g_iPresentSm)
		                 && precache_model_checked(MDL_PRESENT_LG, g_iPresentLg);
		precache_mode_sounds();
	}
	if (g_bSnow)
	{
		g_bHaveSnow = precache_model_checked(SPR_SNOW[0], g_iSnowSpr[0])
		           && precache_model_checked(SPR_SNOW[1], g_iSnowSpr[1]);
	}
	apply_runtime_flags();
	build_rules();
}

public plugin_init()
{
	register_forward(FM_SetModel, "fw_SetModel_Post", 1);

	if (g_iGame == GAME_TFC)
		register_event("DeathMsg", "ev_DeathMsg", "a");

	register_clcmd("say /horn",            "cmd_horn");
	register_clcmd("say_team /horn",       "cmd_horn");
	register_clcmd("say /noisemaker",      "cmd_horn");
	register_clcmd("say_team /noisemaker", "cmd_horn");
	register_clcmd("noisemaker",           "cmd_horn");
	register_clcmd("say /snow",            "cmd_snow_toggle");
	register_clcmd("say_team /snow",       "cmd_snow_toggle");

	register_concmd("gxmas_status", "cmd_status", ADMIN_CVAR, "- show GoldSrc Christmas state");
	register_concmd("gxmas_reload", "cmd_reload", ADMIN_CVAR, "- reload birthdays/messages and re-evaluate");

	g_iMaxPlayers = get_maxplayers();
	g_iVault = nvault_open("goldsrc_christmas");

	set_task(60.0, "task_reevaluate", TASK_REEVAL, _, _, "b");
	start_tasks();
}

public plugin_cfg()
{
	// server.cfg runs after precache; keep our tfc_birthday choice in place
	// until tfc.dll reads it on the first client connect.
	if (g_iGame == GAME_TFC)
	{
		reassert_tfc_birthday();
		set_task(1.0, "reassert_tfc_birthday");
	}
}

public reassert_tfc_birthday()
{
	new flag[4];
	get_localinfo("gxmas_tfcbd", flag, charsmax(flag));
	if (flag[0] == '1' && get_cvar_num("tfc_birthday") == 0)
		set_cvar_num("tfc_birthday", 1);
}

public plugin_end()
{
	if (g_iVault != INVALID_HANDLE)
		nvault_close(g_iVault);
	if (g_tRules)
		TrieDestroy(g_tRules);
}

// ======================================================================
//  settings access
// ======================================================================

mset_num(s)                 { return get_pcvar_num(g_pc[g_iMode][s]); }
Float:mset_float(s)         { return get_pcvar_float(g_pc[g_iMode][s]); }
mset_str(s, out[], len)     { get_pcvar_string(g_pc[g_iMode][s], out, len); }

// ======================================================================
//  config files
// ======================================================================

exec_config()
{
	new path[256];
	get_configsdir(path, charsmax(path));
	format(path, charsmax(path), "%s/%s", path, CFG_FILE);
	if (!file_exists(path))
		write_default_config(path);

	// Parse it ourselves instead of "exec" + server_exec(): flushing the
	// engine command buffer during precache runs unrelated queued commands
	// mid-spawn (Host_Error). Only our own cvars are ever touched.
	new f = fopen(path, "rt");
	if (!f) return;
	new line[256], key[48], val[200];
	while (!feof(f))
	{
		fgets(f, line, charsmax(line));
		trim(line);
		if (is_comment(line)) continue;
		val[0] = 0;
		strbreak(line, key, charsmax(key), val, charsmax(val));
		if (!equal(key, "gxmas_", 6) && !equal(key, "gbday_", 6))
			continue;
		// value: quoted string, or first token; drop trailing // comments
		trim(val);
		if (val[0] == '"')
		{
			new e = contain(val[1], "^"");
			if (e >= 0) val[e + 1] = 0;
			copy(val, charsmax(val), val[1]);
		}
		else
		{
			new sp = contain(val, " ");
			if (sp >= 0) val[sp] = 0;
			new cm = contain(val, "//");
			if (cm >= 0) val[cm] = 0;
		}
		if (cvar_exists(key))
			set_cvar_string(key, val);
	}
	fclose(f);
}

write_default_config(const path[])
{
	new f = fopen(path, "wt");
	if (!f) return;
	new line[512];
	fputs(f, "// GoldSrc Christmas - generated on first run, executed at every map start.^n");
	fputs(f, "// Modes/sounds are decided when the map loads (like TFC): change map to apply.^n^n");
	fputs(f, "gxmas_enable ^"1^"^n");
	fputs(f, "gxmas_christmas ^"1^"     // 0 off | 1 Dec 25 only (TFC) | 2 all of December | 3 forced on^n");
	fputs(f, "gbday_enable ^"1^"        // 0 off | 1 dates in goldsrc_christmas_birthdays.ini | 2 forced on^n");
	fputs(f, "gbday_tfc_native ^"1^"    // TFC: on birthdays use tfc.dll's own birthday mode (tfc_birthday 1)^n^n");
	fputs(f, "// --- snow ---^n");
	fputs(f, "gxmas_snow ^"1^"          // 0 off | 1 while Christmas mode is on | 2 forced on^n");
	fputs(f, "gxmas_snow_january ^"0^"  // 1 = also snow for all of January^n");
	fputs(f, "gbday_snow ^"0^"          // 1 = also snow on birthdays^n");
	fputs(f, "gxmas_snow_density ^"24^" // flakes per second per player (capped by budget)^n");
	fputs(f, "gxmas_snow_radius ^"640^"^ngxmas_snow_height ^"320^"^ngxmas_snow_speed ^"70^"^n");
	fputs(f, "gxmas_snow_wind_x ^"0^"^ngxmas_snow_wind_y ^"0^"^n");
	fputs(f, "gxmas_snow_budget ^"120^" // max live flakes per client (client temp-entity limit is 500)^n");

	for (new m = 0; m < 2; m++)
	{
		formatex(line, charsmax(line), "^n// --- %s mode (%s_*) ---^n", MODE_NAME[m], MODE_PREFIX[m]);
		fputs(f, line);
		for (new s = 0; s < S_COUNT; s++)
		{
			formatex(line, charsmax(line), "%s_%s ^"%s^"  // %s^n", MODE_PREFIX[m], SET_NAME[s], SET_DEF[m][s], SET_HELP[s]);
			fputs(f, line);
		}
	}
	fclose(f);
}

load_birthdays()
{
	g_iBirthdays = 0;
	new path[256];
	get_configsdir(path, charsmax(path));
	format(path, charsmax(path), "%s/%s", path, BDAY_FILE);
	if (!file_exists(path))
	{
		new f = fopen(path, "wt");
		if (f)
		{
			fputs(f, "; GoldSrc Christmas - birthdays, one per line, any number of entries.^n");
			fputs(f, "; Format:  MM/DD  ^"Banner headline^"   (headline optional; MM-DD also works)^n");
			fputs(f, "; Without a headline, gbday_headline is used. TFC's own 08/24 is always on.^n");
			fputs(f, ";^n; 11/19 ^"HAPPY BIRTHDAY HALF-LIFE!^"^n; 01/01^n");
			fclose(f);
		}
		return;
	}

	new f = fopen(path, "rt");
	if (!f) return;
	new line[256], datepart[16], text[160];
	while (!feof(f) && g_iBirthdays < MAX_BIRTHDAYS)
	{
		fgets(f, line, charsmax(line));
		trim(line);
		if (is_comment(line)) continue;

		text[0] = 0;
		strbreak(line, datepart, charsmax(datepart), text, charsmax(text));
		trim(text);
		remove_quotes(text);
		trim(text);

		new m, d;
		if (!parse_mmdd(datepart, m, d))
		{
			log_amx("[gxmas] ignoring bad birthday line: %s", line);
			continue;
		}
		g_iBdayMonth[g_iBirthdays] = m;
		g_iBdayDay[g_iBirthdays] = d;
		copy(g_szBdayText[g_iBirthdays], charsmax(g_szBdayText[]), text);
		g_iBirthdays++;
	}
	fclose(f);
}

load_messages()
{
	g_iLines[0] = g_iLines[1] = 0;
	new path[256];
	get_configsdir(path, charsmax(path));
	format(path, charsmax(path), "%s/%s", path, MSG_FILE);
	if (!file_exists(path))
	{
		new f = fopen(path, "wt");
		if (f)
		{
			fputs(f, "; GoldSrc Christmas - custom banner lines, used when <mode>_banner is 2.^n");
			fputs(f, "; One banner per line (max 64 per section). Write \n for a line break.^n");
			fputs(f, "; The headline still shows on <mode>_headline_chance % of cycles.^n^n");
			fputs(f, "[christmas]^nHo ho ho!\nWatch out for exploding presents.^nSeason's greetings!^n^n");
			fputs(f, "[birthday]^nHappy birthday!\nHave some cake.^nParty time!^n");
			fclose(f);
		}
		// fall through and read what we just wrote
	}

	new f = fopen(path, "rt");
	if (!f) return;
	new line[192], sec = -1;
	while (!feof(f))
	{
		fgets(f, line, charsmax(line));
		trim(line);
		if (is_comment(line)) continue;
		if (line[0] == '[')
		{
			if (containi(line, "christmas") != -1 || containi(line, "xmas") != -1) sec = MODE_XMAS;
			else if (containi(line, "birthday") != -1 || containi(line, "bday") != -1) sec = MODE_BDAY;
			else sec = -1;
			continue;
		}
		if (sec < 0 || g_iLines[sec] >= MAX_LINES) continue;
		remove_quotes(line);
		replace_all(line, charsmax(line), "\n", "^n");
		copy(g_szLines[sec][g_iLines[sec]], charsmax(g_szLines[][]), line);
		g_iLines[sec]++;
	}
	fclose(f);
}

bool:is_comment(const line[])
{
	return (!line[0] || line[0] == ';' || line[0] == '#' || (line[0] == '/' && line[1] == '/'));
}

bool:parse_mmdd(const s[], &m, &d)
{
	new a[8], b[8], i, j, k = 0;
	for (i = 0; s[i] && s[i] != '/' && s[i] != '-'; i++)
		if (k < charsmax(a)) a[k++] = s[i];
	a[k] = 0;
	if (s[i] != '/' && s[i] != '-') return false;
	k = 0;
	for (j = i + 1; s[j]; j++)
		if (k < charsmax(b)) b[k++] = s[j];
	b[k] = 0;
	if (!a[0] || !b[0] || !is_str_num(a) || !is_str_num(b)) return false;
	m = str_to_num(a);
	d = str_to_num(b);
	return (1 <= m <= 12 && 1 <= d <= 31);
}

get_today(&m, &d, bool:real)
{
	new buf[16];
	if (!real)
	{
		get_pcvar_string(pc_test_date, buf, charsmax(buf));
		trim(buf);
		if (buf[0] && parse_mmdd(buf, m, d))
			return;
	}
	format_time(buf, charsmax(buf), "%m/%d", get_systime());
	parse_mmdd(buf, m, d);
}

// ======================================================================
//  mode evaluation
// ======================================================================

evaluate_modes(bool:atMapStart)
{
	new bool:wasXmas = g_bXmas, bool:wasBday = g_bBday, bool:wasSnow = g_bSnow;

	g_bXmas = false;
	g_bBday = false;
	g_bSnow = false;
	g_szBdayMsg[0] = 0;

	new m, d;
	get_today(m, d, false);

	if (get_pcvar_num(pc_enable))
	{
		switch (get_pcvar_num(pc_christmas))
		{
			case 1: g_bXmas = (m == 12 && d == 25);
			case 2: g_bXmas = (m == 12);
			case 3: g_bXmas = true;
		}

		new bm = get_pcvar_num(pc_bday);
		if (bm == 2)
			g_bBday = true;
		else if (bm == 1)
		{
			for (new i = 0; i < g_iBirthdays; i++)
			{
				if (g_iBdayMonth[i] == m && g_iBdayDay[i] == d)
				{
					g_bBday = true;
					if (!g_szBdayMsg[0] && g_szBdayText[i][0])
						copy(g_szBdayMsg, charsmax(g_szBdayMsg), g_szBdayText[i]);
				}
			}
			if (g_iGame == GAME_TFC)
			{
				// TFC's built-in birthday (Aug 24, real date) is a birthday too
				new rm, rd;
				get_today(rm, rd, true);
				if (rm == 8 && rd == 24) g_bBday = true;
			}
		}

		switch (get_pcvar_num(pc_snow))
		{
			case 1: g_bSnow = g_bXmas || (get_pcvar_num(pc_snow_january) && m == 1)
			               || (get_pcvar_num(pc_snow_bday) && g_bBday);
			case 2: g_bSnow = true;
		}
	}

	if (g_iGame == GAME_TFC && atMapStart)
		manage_tfc_native();

	if (!atMapStart)
	{
		// Mid-map we can only switch things off (assets are precached at map start).
		if (g_bXmas && !wasXmas) g_bXmas = false;
		if (g_bBday && !wasBday) g_bBday = false;
		if (g_bSnow && !wasSnow) g_bSnow = false;
	}

	g_bHoliday = g_bXmas || g_bBday;
	g_iMode = g_bXmas ? MODE_XMAS : MODE_BDAY;
}

manage_tfc_native()
{
	// tfc.dll reads tfc_birthday on the first client connect after a map load.
	new rm, rd, flag[4];
	get_today(rm, rd, true);
	get_localinfo("gxmas_tfcbd", flag, charsmax(flag));

	new bool:want = g_bBday && !g_bXmas && get_pcvar_num(pc_bday_tfc_native) != 0;
	if (want)
	{
		set_cvar_num("tfc_birthday", 1);
		set_localinfo("gxmas_tfcbd", "1");
	}
	else if (flag[0] == '1')
	{
		set_cvar_num("tfc_birthday", 0);   // we turned it on earlier
		set_localinfo("gxmas_tfcbd", "");
	}

	g_bTfcNative = (rm == 12 && rd == 25) || (rm == 8 && rd == 24) || get_cvar_num("tfc_birthday") != 0;
}

precache_mode_sounds()
{
	mset_str(S_VOICE_SOUND, g_szVoice, charsmax(g_szVoice));
	trim(g_szVoice);
	g_bHaveVoice = g_szVoice[0] && precache_sound_checked(g_szVoice);

	new list[300], part[64];
	mset_str(S_PARTY_SOUNDS, list, charsmax(list));
	replace_all(list, charsmax(list), ",", ";");
	g_iParty = 0;
	while (list[0] && g_iParty < MAX_PARTY)
	{
		strtok(list, part, charsmax(part), list, charsmax(list), ';');
		trim(part);
		if (part[0] && precache_sound_checked(part))
			copy(g_szParty[g_iParty++], charsmax(g_szParty[]), part);
	}
}

apply_runtime_flags()
{
	g_bGifts     = g_bHoliday && g_bHaveGiftAssets;
	g_bAnnouncer = g_bHoliday && !(g_iGame == GAME_TFC && g_bTfcNative);
	if (g_bSnow && !g_bHaveSnow) g_bSnow = false;
}

start_tasks()
{
	remove_task(TASK_ANNOUNCE);
	remove_task(TASK_SNOW);
	if (g_bAnnouncer && mset_num(S_ANNOUNCE))
	{
		g_iAnnCount = 99;   // like TFC: the first think only picks the banner
		set_task(gx_fmax(5.0, mset_float(S_ANN_FIRST)), "task_announce", TASK_ANNOUNCE);
	}
	if (g_bSnow)
		set_task(SNOW_TICK, "task_snow", TASK_SNOW, _, _, "b");

	if (get_pcvar_num(pc_log))
	{
		new m, d; get_today(m, d, false);
		log_amx("[gxmas] %s %02d/%02d: christmas=%d birthday=%d snow=%d gifts=%d announcer=%d tfc_native=%d",
			g_szMod, m, d, g_bXmas, g_bBday, g_bSnow, g_bGifts, g_bAnnouncer, g_bTfcNative);
	}
}

public task_reevaluate()
{
	new bool:a = g_bAnnouncer, bool:s = g_bSnow;
	evaluate_modes(false);
	apply_runtime_flags();
	if (a != g_bAnnouncer || s != g_bSnow)
		start_tasks();
}

// ======================================================================
//  gift rules
// ======================================================================

add_rule(const model[], kind, const classname[] = "", bool:tfcNative = false)
{
	if (g_iRules >= MAX_RULES) return;
	g_iRuleKind[g_iRules] = kind;
	g_bRuleNative[g_iRules] = tfcNative;
	copy(g_szRuleClass[g_iRules], charsmax(g_szRuleClass[]), classname);
	TrieSetCell(g_tRules, model, g_iRules);
	g_iRules++;
}

build_rules()
{
	g_tRules = TrieCreate();
	g_iRules = 0;

	switch (g_iGame)
	{
		case GAME_HL:
		{
			add_rule("models/grenade.mdl",     KIND_PROJ);                 // MP5 contact grenade
			add_rule("models/w_grenade.mdl",   KIND_PROJ, "grenade");      // live hand grenade, not the pickup
			add_rule("models/rpgrocket.mdl",   KIND_PROJ);
			add_rule("models/w_satchel.mdl",   KIND_BIG,  "monster_satchel");
			add_rule("models/hgibs.mdl",       KIND_GIB,  "gib");
			add_rule("models/agibs.mdl",       KIND_GIB,  "gib");
			add_rule("models/germangibs.mdl",  KIND_GIB,  "gib");
		}
		case GAME_DMC:
		{
			add_rule("models/grenade.mdl",     KIND_PROJ);
			add_rule("models/rocket.mdl",      KIND_PROJ);
			add_rule("models/hgibs.mdl",       KIND_GIB,  "gib");
			add_rule("models/agibs.mdl",       KIND_GIB,  "gib");
			add_rule("models/germangibs.mdl",  KIND_GIB,  "gib");
		}
		case GAME_RICO:
		{
			add_rule("models/disc.mdl",        KIND_DISC, "disc");
			add_rule("models/disc_hard.mdl",   KIND_DISC, "disc");
			add_rule("models/head.mdl",        KIND_GIB,  "gib");          // decapitated heads
			add_rule("models/hgibs.mdl",       KIND_GIB,  "gib");
			add_rule("models/agibs.mdl",       KIND_GIB,  "gib");
			add_rule("models/germangibs.mdl",  KIND_GIB,  "gib");
		}
		case GAME_TFC:
		{
			// grenades/detpacks: tfc.dll does these itself when its birthday flag is on
			add_rule("models/grenade.mdl",      KIND_PROJ, "", true);
			add_rule("models/pipebomb.mdl",     KIND_PROJ, "", true);
			add_rule("models/conc_grenade.mdl", KIND_PROJ, "", true);
			add_rule("models/mirv_grenade.mdl", KIND_PROJ, "", true);
			add_rule("models/ngrenade.mdl",     KIND_PROJ, "", true);
			add_rule("models/napalm.mdl",       KIND_PROJ, "", true);
			add_rule("models/emp_grenade.mdl",  KIND_PROJ, "", true);
			add_rule("models/spy_grenade.mdl",  KIND_PROJ, "", true);
			add_rule("models/detpack.mdl",      KIND_BIG,  "detpack", true);
			// rockets are an extra: stock TFC never gift-wraps them
			add_rule("models/rpgrocket.mdl",    KIND_PROJ);
			// TFC player gibs are client-side: see ev_DeathMsg
		}
		case GAME_SVEN:
		{
			// Same entities as Half-Life, plus Sven's classic-mode model set and
			// the spore launcher. Monster grunts' grenades are wrapped too.
			add_rule("models/grenade.mdl",            KIND_PROJ);
			add_rule("models/hlclassic/grenade.mdl",  KIND_PROJ);
			add_rule("models/w_grenade.mdl",          KIND_PROJ, "grenade");
			add_rule("models/hlclassic/w_grenade.mdl",KIND_PROJ, "grenade");
			add_rule("models/rpgrocket.mdl",          KIND_PROJ, "rpg_rocket");
			add_rule("models/hlclassic/rpgrocket.mdl",KIND_PROJ, "rpg_rocket");
			add_rule("models/spore.mdl",              KIND_PROJ, "sporegrenade");
			add_rule("models/w_satchel.mdl",          KIND_BIG,  "monster_satchel");
			add_rule("models/hlclassic/w_satchel.mdl",KIND_BIG,  "monster_satchel");
			add_rule("models/hgibs.mdl",              KIND_GIB,  "gib");
			add_rule("models/agibs.mdl",              KIND_GIB,  "gib");
		}
		case GAME_CS:
		{
			add_rule("models/w_hegrenade.mdl",    KIND_PROJ, "grenade");
			add_rule("models/w_flashbang.mdl",    KIND_PROJ, "grenade");
			add_rule("models/w_smokegrenade.mdl", KIND_PROJ, "grenade");
		}
	}
}

public fw_SetModel_Post(ent, const model[])
{
	if (!g_bGifts || !pev_valid(ent) || !mset_num(S_GIFTS))
		return FMRES_IGNORED;

	new rule;
	if (!TrieGetCell(g_tRules, model, rule))
		return FMRES_IGNORED;

	if (g_bRuleNative[rule] && g_bTfcNative)
		return FMRES_IGNORED;

	if (g_szRuleClass[rule][0])
	{
		new cls[32];
		pev(ent, pev_classname, cls, charsmax(cls));
		if (!equal(cls, g_szRuleClass[rule]))
			return FMRES_IGNORED;
	}

	new idx = 0;
	switch (g_iRuleKind[rule])
	{
		case KIND_PROJ:
		{
			if (mset_num(S_GIFT_PROJ) && random_num(1, 100) <= mset_num(S_GIFT_CHANCE))
				idx = g_iPresentSm;
		}
		case KIND_DISC:
		{
			if (mset_num(S_GIFT_DISCS) && random_num(1, 100) <= mset_num(S_GIFT_CHANCE))
				idx = g_iPresentSm;
		}
		case KIND_BIG:
		{
			if (mset_num(S_GIFT_BIG))
				idx = g_iPresentLg;
		}
		case KIND_GIB:
		{
			if (mset_num(S_GIFT_GIBS))
				idx = g_iPresentSm;
		}
	}

	// Visual only: swap the networked model index. pev->model and the size /
	// hull the game sets are left exactly as they were.
	if (idx > 0)
	{
		set_pev(ent, pev_modelindex, idx);
		if (get_pcvar_num(pc_snow_debug))
			server_print("[gxmas] gift: #%d %s -> %s", ent, model, idx == g_iPresentLg ? MDL_PRESENT_LG : MDL_PRESENT_SM);
	}
	return FMRES_IGNORED;
}

// TFC gibs are a client-side event, so add a small shower of presents.
public ev_DeathMsg()
{
	if (!g_bGifts || !mset_num(S_GIFTS) || !mset_num(S_GIFT_GIBS))
		return;
	new victim = read_data(2);
	if (1 <= victim <= g_iMaxPlayers)
		set_task(0.1, "task_check_gib", TASK_GIB + victim);
}

public task_check_gib(taskid)
{
	new id = taskid - TASK_GIB;
	if (!is_user_connected(id) || is_user_alive(id))
		return;
	if (!(pev(id, pev_effects) & EF_NODRAW_))
		return;

	new Float:o[3];
	pev(id, pev_origin, o);
	if (get_pcvar_num(pc_snow_debug))
		server_print("[gxmas] gift: player %d gibbed -> present shower", id);
	message_begin(MSG_PVS, SVC_TEMPENTITY, _, 0);
	write_byte(TE_BREAKMODEL);
	write_coord(floatround(o[0]));
	write_coord(floatround(o[1]));
	write_coord(floatround(o[2]));
	write_coord(16); write_coord(16); write_coord(16);   // size
	write_coord(0);  write_coord(0);  write_coord(220);  // velocity
	write_byte(120);                                     // random velocity
	write_short(g_iPresentSm);
	write_byte(random_num(3, 5));                        // count
	write_byte(80);                                      // life, 0.1 s units
	write_byte(0);                                       // flags
	message_end();
}

// ======================================================================
//  announcer (port of CBaseEntity::Timer_Birthday)
// ======================================================================

public task_announce()
{
	if (!g_bAnnouncer || !mset_num(S_ANNOUNCE))
		return;

	new Float:next;
	new reps = clamp(mset_num(S_ANN_REPEATS), 1, 20);
	if (g_iAnnCount >= reps)
	{
		g_iAnnCount = 0;
		new Float:lo = mset_float(S_ANN_MIN);
		next = random_float(lo, gx_fmax(lo, mset_float(S_ANN_MAX)));
		pick_banner();
	}
	else
	{
		next = 1.5;
		g_iAnnCount++;
		client_print(0, print_center, "%s", g_szAnnMsg);

		if (g_iAnnCount == 1)
		{
			if (mset_num(S_VOICE) && g_bHaveVoice)
				emit_from_live_players(CHAN_VOICE_, false);
		}
		else if (g_iAnnCount <= 4 && mset_num(S_PARTY) && g_iParty > 0)
			emit_from_live_players(CHAN_ITEM_, true);
	}
	set_task(gx_fmax(next, 1.0), "task_announce", TASK_ANNOUNCE);
}

emit_from_live_players(chan, bool:party)
{
	for (new i = 1; i <= g_iMaxPlayers; i++)
	{
		if (!is_user_alive(i)) continue;
		if (party)
			emit_sound(i, chan, g_szParty[random_num(0, g_iParty - 1)], 1.0, ATTN_TFC, 0, PITCH_NORM);
		else
			emit_sound(i, chan, g_szVoice, 1.0, ATTN_TFC, 0, PITCH_NORM);
	}
}

pick_banner()
{
	new head[160];
	if (g_iMode == MODE_BDAY && g_szBdayMsg[0])
		copy(head, charsmax(head), g_szBdayMsg);
	else
		mset_str(S_HEADLINE, head, charsmax(head));
	trim(head);
	if (!head[0])
	{
		if (g_iMode == MODE_XMAS)        copy(head, charsmax(head), "MERRY CHRISTMAS!!");
		else if (g_iGame == GAME_TFC)    copy(head, charsmax(head), "HAPPY BIRTHDAY TEAMFORTRESS!");
		else                             copy(head, charsmax(head), "HAPPY BIRTHDAY!");
	}

	new banner = mset_num(S_BANNER);
	if (banner < 0)
		banner = (g_iGame == GAME_TFC) ? 1 : 0;
	if (banner == 2 && g_iLines[g_iMode] == 0)
		banner = 0;

	new Float:r = random_float(0.0, 1.0);
	new Float:headShare = float(clamp(mset_num(S_HEADLINE_CHANCE), 0, 100)) / 100.0;
	if (banner == 0 || r < headShare)
	{
		formatex(g_szAnnMsg, charsmax(g_szAnnMsg), "^n^n^n^n%s^n", head);
		return;
	}

	if (banner == 2)
	{
		formatex(g_szAnnMsg, charsmax(g_szAnnMsg), "^n^n^n^n%s^n", g_szLines[g_iMode][random_num(0, g_iLines[g_iMode] - 1)]);
		return;
	}

	// TFC trivia: first entry whose threshold is above r (thresholds in 1/100)
	for (new i = 0; i < GXMAS_TRIVIA_COUNT; i++)
	{
		if (float(g_iTriviaCut[i]) / 100.0 > r || i == GXMAS_TRIVIA_COUNT - 1)
		{
			if (i == 0)
				formatex(g_szAnnMsg, charsmax(g_szAnnMsg), g_szTrivia[0], random_num(1000, 5000));
			else
				copy(g_szAnnMsg, charsmax(g_szAnnMsg), g_szTrivia[i]);
			return;
		}
	}
}

// ======================================================================
//  noisemaker
// ======================================================================

public cmd_horn(id)
{
	if (!g_bHoliday || !mset_num(S_NOISEMAKER) || g_iParty == 0)
		return PLUGIN_CONTINUE;      // let the chat line through untouched
	if (!is_user_alive(id))
		return PLUGIN_HANDLED;

	new Float:now = get_gametime();
	if (now < g_fNextHorn[id])
		return PLUGIN_HANDLED;
	g_fNextHorn[id] = now + gx_fmax(1.0, mset_float(S_NOISE_CD));

	emit_sound(id, CHAN_ITEM_, g_szParty[random_num(0, g_iParty - 1)], 1.0, ATTN_NORM, 0, random_num(94, 106));
	return PLUGIN_HANDLED;
}

// ======================================================================
//  snowfall
// ======================================================================

public client_putinserver(id)
{
	g_bSnowOff[id] = false;
	g_fSnowAcc[id] = 0.0;
	g_iFlakeHead[id] = 0;
	g_fNextHorn[id] = 0.0;
	for (new i = 0; i < FLAKE_SLOTS; i++) g_fFlakeExp[id][i] = 0.0;

	if (g_iVault != INVALID_HANDLE && !is_user_bot(id))
	{
		new key[40], val[8], ts;
		get_user_authid(id, key, charsmax(key));
		if (nvault_lookup(g_iVault, key, val, charsmax(val), ts))
			g_bSnowOff[id] = (val[0] == '1');
	}
}

public cmd_snow_toggle(id)
{
	if (!g_bSnow)
		return PLUGIN_CONTINUE;
	g_bSnowOff[id] = !g_bSnowOff[id];
	if (g_iVault != INVALID_HANDLE)
	{
		new key[40];
		get_user_authid(id, key, charsmax(key));
		if (g_bSnowOff[id]) nvault_set(g_iVault, key, "1");
		else nvault_remove(g_iVault, key);
	}
	client_print(id, print_chat, "[Snow] Snowfall is now %s for you.", g_bSnowOff[id] ? "OFF" : "ON");
	return PLUGIN_HANDLED;
}

new g_iDbgCont[3];   // debug: [0]=contents sky, [1]=texture sky, [2]=other

bool:is_sky_above(const Float:s[3], const Float:e[3], const Float:hit[3], bool:dbg)
{
	new Float:p[3];
	p[0] = hit[0]; p[1] = hit[1]; p[2] = hit[2] + 2.0;
	if (engfunc(EngFunc_PointContents, p) == CONTENTS_SKY_)
	{
		if (dbg) g_iDbgCont[0]++;
		return true;
	}
	// Compiled HL maps usually report solid beyond the sky face; the face's
	// texture name is the reliable test (zhlt/vhlt name it "sky").
	new tex[32];
	engfunc(EngFunc_TraceTexture, 0, s, e, tex, charsmax(tex));
	if (equali(tex, "sky"))
	{
		if (dbg) g_iDbgCont[1]++;
		return true;
	}
	if (dbg) g_iDbgCont[2]++;
	return false;
}

live_flakes(id, Float:now)
{
	new n = 0;
	for (new i = 0; i < FLAKE_SLOTS; i++)
		if (g_fFlakeExp[id][i] > now) n++;
	return n;
}

public task_snow()
{
	if (!g_bSnow)
		return;

	new bool:dbg = get_pcvar_num(pc_snow_debug) != 0;
	new Float:now = get_gametime();
	new Float:rate   = gx_fclamp(get_pcvar_float(pc_snow_density), 0.0, 200.0) * SNOW_TICK;
	new Float:radius = gx_fclamp(get_pcvar_float(pc_snow_radius), 64.0, 2048.0);
	new Float:height = gx_fclamp(get_pcvar_float(pc_snow_height), 64.0, 2048.0);
	new Float:speed  = gx_fclamp(get_pcvar_float(pc_snow_speed), 10.0, 600.0);
	new Float:wx = get_pcvar_float(pc_snow_wind_x), Float:wy = get_pcvar_float(pc_snow_wind_y);
	new budget = clamp(get_pcvar_num(pc_snow_budget), 0, FLAKE_SLOTS);

	for (new id = 1; id <= g_iMaxPlayers; id++)
	{
		if (!is_user_connected(id) || g_bSnowOff[id] || is_user_hltv(id))
			continue;
		new bool:bot = bool:is_user_bot(id);
		if (bot && !dbg)
			continue;

		g_fSnowAcc[id] += rate;
		new want = floatround(g_fSnowAcc[id], floatround_floor);
		if (want <= 0) continue;
		g_fSnowAcc[id] -= float(want);

		new room = budget - live_flakes(id, now);
		if (want > room) want = room;
		if (want <= 0) continue;

		new Float:org[3], Float:vofs[3], Float:ang[3], Float:fwd[3];
		pev(id, pev_origin, org);
		pev(id, pev_view_ofs, vofs);
		pev(id, pev_v_angle, ang);
		ang[0] = 0.0; ang[2] = 0.0;
		engfunc(EngFunc_MakeVectors, ang);
		global_get(glb_v_forward, fwd);

		// bias the sampling area forward, where the player is looking
		new Float:cx = org[0] + fwd[0] * radius * 0.35;
		new Float:cy = org[1] + fwd[1] * radius * 0.35;
		new Float:eyeZ = org[2] + vofs[2];

		for (new k = 0; k < want; k++)
		{
			new Float:a = random_float(0.0, 6.2831853);
			new Float:dist = radius * random_float(0.0, 1.0);   // denser near the centre
			new Float:s[3], Float:e[3], Float:hit[3], Float:frac;
			s[0] = cx + floatcos(a) * dist;
			s[1] = cy + floatsin(a) * dist;
			s[2] = eyeZ;
			e[0] = s[0]; e[1] = s[1]; e[2] = s[2] + 4096.0;
			if (dbg) g_iDbgTried++;

			engfunc(EngFunc_TraceLine, s, e, IGNORE_MONSTERS, id, 0);
			if (get_tr2(0, TR_StartSolid) || get_tr2(0, TR_AllSolid))
				continue;
			get_tr2(0, TR_flFraction, frac);
			get_tr2(0, TR_vecEndPos, hit);
			if (frac >= 1.0)
				continue;               // nothing above: outside the map
			if (!is_sky_above(s, e, hit, dbg))
				continue;               // roof overhead: no snow here
			if (dbg) g_iDbgSky++;

			new Float:top = hit[2] - 10.0;
			new Float:z = gx_fmin(top, eyeZ + height * random_float(0.6, 1.0));
			if (z < s[2]) z = gx_fmin(top, s[2]);

			new Float:vz = -speed * random_float(0.8, 1.2);
			new life = floatround((z - (org[2] - 160.0)) / -vz, floatround_ceil);
			life = clamp(life, 1, 25);

			// conservative record in this client's ring of live flakes
			g_fFlakeExp[id][g_iFlakeHead[id]] = now + float(life);
			g_iFlakeHead[id] = (g_iFlakeHead[id] + 1) % FLAKE_SLOTS;

			if (bot) { g_iDbgSent++; continue; }

			message_begin(MSG_ONE_UNRELIABLE, SVC_TEMPENTITY, _, id);
			write_byte(TE_PROJECTILE);
			write_coord(floatround(s[0]));
			write_coord(floatround(s[1]));
			write_coord(floatround(z));
			write_coord(floatround(wx + random_float(-12.0, 12.0)));
			write_coord(floatround(wy + random_float(-12.0, 12.0)));
			write_coord(floatround(vz));
			write_short(g_iSnowSpr[random_num(0, 1)]);
			write_byte(life);
			write_byte(0);
			message_end();
			if (dbg) g_iDbgSent++;
		}
	}

	if (dbg && now >= g_fDbgNext)
	{
		g_fDbgNext = now + 10.0;
		server_print("[gxmas] snow debug: tried=%d sky=%d (contents=%d texture=%d roof=%d) sent=%d (last 10s)",
			g_iDbgTried, g_iDbgSky, g_iDbgCont[0], g_iDbgCont[1], g_iDbgCont[2], g_iDbgSent);
		g_iDbgTried = g_iDbgSky = g_iDbgSent = 0;
		g_iDbgCont[0] = g_iDbgCont[1] = g_iDbgCont[2] = 0;
	}
}

// ======================================================================
//  admin
// ======================================================================

public cmd_status(id, level, cid)
{
	if (!cmd_access(id, level, cid, 1))
		return PLUGIN_HANDLED;
	new m, d, rm, rd;
	get_today(m, d, false);
	get_today(rm, rd, true);
	console_print(id, "[gxmas] %s v%s  game=%s  date=%02d/%02d (real %02d/%02d)", PLUGIN, VERSION, g_szMod, m, d, rm, rd);
	console_print(id, "[gxmas] christmas=%d birthday=%d mode=%s snow=%d gifts=%d announcer=%d tfc_native=%d",
		g_bXmas, g_bBday, g_bHoliday ? MODE_NAME[g_iMode] : "none", g_bSnow, g_bGifts, g_bAnnouncer, g_bTfcNative);
	console_print(id, "[gxmas] assets: gifts=%d voice=%d party=%d snow=%d  rules=%d birthdays=%d lines=%d/%d",
		g_bHaveGiftAssets, g_bHaveVoice, g_iParty, g_bHaveSnow, g_iRules, g_iBirthdays, g_iLines[0], g_iLines[1]);
	console_print(id, "[gxmas] banner now: ^"%s^"", g_szAnnMsg);
	return PLUGIN_HANDLED;
}

public cmd_reload(id, level, cid)
{
	if (!cmd_access(id, level, cid, 1))
		return PLUGIN_HANDLED;
	load_birthdays();
	load_messages();
	task_reevaluate();
	console_print(id, "[gxmas] reloaded %d birthdays, %d/%d banner lines. New modes start on the next map.",
		g_iBirthdays, g_iLines[0], g_iLines[1]);
	return PLUGIN_HANDLED;
}

// ======================================================================
//  helpers
// ======================================================================

bool:precache_model_checked(const file[], &index)
{
	if (!file_exists(file))
	{
		log_amx("[gxmas] missing %s in %s/ - feature disabled (install the assets)", file, g_szMod);
		index = 0;
		return false;
	}
	index = precache_model(file);
	return index > 0;
}

bool:precache_sound_checked(const file[])
{
	new path[96];
	formatex(path, charsmax(path), "sound/%s", file);
	if (!file_exists(path))
	{
		log_amx("[gxmas] missing %s in %s/ - sound skipped (install the assets)", path, g_szMod);
		return false;
	}
	precache_sound(file);
	return true;
}

Float:gx_fmax(Float:a, Float:b) { return a > b ? a : b; }
Float:gx_fmin(Float:a, Float:b) { return a < b ? a : b; }
Float:gx_fclamp(Float:v, Float:lo, Float:hi) { return v < lo ? lo : (v > hi ? hi : v); }
