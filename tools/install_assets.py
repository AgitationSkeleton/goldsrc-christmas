#!/usr/bin/env python3
"""Copy the goldsrc-christmas assets into a GoldSrc game folder.

usage: install_assets.py <tfc_dir> <target_game_dir> [<target_game_dir> ...]

The gift models and holiday sounds are Valve's, shipped with Team Fortress
Classic, so they are copied from your own TFC install rather than bundled
here. The snowflake sprites come from this repo (assets/sprites).
Existing files are never overwritten. Put the same files on your FastDL
(sv_downloadurl) under the matching game folder so clients can download them.
"""
import os, shutil, sys

VALVE_ASSETS = ["models/presentsm.mdl", "models/presentlg.mdl",
                "sound/misc/b1.wav", "sound/misc/b2.wav",
                "sound/misc/party1.wav", "sound/misc/party2.wav"]
OWN_ASSETS = ["sprites/gxmas_snow1.spr", "sprites/gxmas_snow2.spr"]

def main():
    if len(sys.argv) < 3:
        sys.exit(__doc__)
    tfc, targets = sys.argv[1], sys.argv[2:]
    repo = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "assets")
    for t in targets:
        for rel, base in [(a, tfc) for a in VALVE_ASSETS] + [(a, repo) for a in OWN_ASSETS]:
            src, dst = os.path.join(base, rel), os.path.join(t, rel)
            if os.path.exists(dst):
                print("keep   ", dst); continue
            if not os.path.exists(src):
                print("MISSING", src); continue
            os.makedirs(os.path.dirname(dst), exist_ok=True)
            shutil.copy2(src, dst); print("copied ", dst)

if __name__ == "__main__":
    main()
