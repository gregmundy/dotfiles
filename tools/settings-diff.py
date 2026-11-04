"""Compare two exports from tools/export-defaults.sh and print the Apple
settings that differ, skipping app state (window positions, timestamps,
caches, counters). Used by tools/settings-diff.sh.

    python3 -I tools/settings-diff.py THIS_MAC_DIR BASELINE_DIR [--all]

Without --all, only domains that hold settings people choose are shown.
"""
import datetime, json, os, plistlib, re, sys

# Settings whose names look like noise but are real choices.
KEEP = re.compile(r"^(show-recents|AppWindowGroupingBehavior|EnableTiledWindowMargins|NewWindowTarget|tilesize|largesize)$")
NOISE = re.compile(r"(window|frame|date|time(stamp)?$|last|recent|cache|uuid|version|count|history|"
                   r"session|token|identifier$|state|nsnavpanel|nstableview|nssplitview|nstoolbar|"
                   r"nsoutlineview|lru|seen|shown|did|has(been)?|migrat|onboard|tip|badge|cookie|"
                   r"analytics|telemetry|install|launch|bookmark|expanded|selected|position|size$|"
                   r"scroll|sparkle|^su|crash|feedback|nsstatusitem|location)", re.I)
CHOSEN = re.compile(r"^(NSGlobalDomain|com\.apple\.(dock|finder|AppleMultitouchTrackpad|"
                    r"AppleMultitouchMouse|driver\.AppleBluetoothMultitouch\.(trackpad|mouse)|"
                    r"HIToolbox|symbolichotkeys|controlcenter|screencapture|menuextra\.clock|"
                    r"Spotlight|WindowManager|universalaccess|desktopservices|ActivityMonitor|"
                    r"screensaver|TextEdit|Terminal|Safari|assistant\.support|Siri|"
                    r"SoftwareUpdate|commerce|loginwindow|sound|keyboard.*))$")

def load(path):
    try:
        with open(path, "rb") as f:
            return plistlib.load(f)
    except Exception:
        return None

def short(v):
    if isinstance(v, (bytes, bytearray)): return "<data %dB>" % len(v)
    if isinstance(v, datetime.datetime): return "<date>"
    s = json.dumps(v, default=str)
    return s if len(s) < 90 else s[:87] + "..."

def main():
    mine, base = sys.argv[1], sys.argv[2]
    show_all = "--all" in sys.argv
    found = 0
    for scope in ("user", "host"):
        d = os.path.join(mine, scope)
        if not os.path.isdir(d): continue
        for fn in sorted(os.listdir(d)):
            dom = fn[:-6]
            if not (dom.startswith("com.apple.") or dom == "NSGlobalDomain"): continue
            if not show_all and not CHOSEN.match(dom): continue
            a = load(os.path.join(d, fn)) or {}
            b = load(os.path.join(base, scope, fn)) or {}
            rows = [(k, short(v), "changed" if k in b else "added")
                    for k, v in a.items() if (KEEP.match(k) or not NOISE.search(k)) and not (k in b and b[k] == v)]
            if not rows: continue
            found += len(rows)
            print("## %s%s (%d)" % ("-currentHost " if scope == "host" else "", dom, len(rows)))
            for k, v, how in rows:
                print("   %-7s %s = %s" % (how, k, v))
    print("\n%d setting(s) differ from the clean baseline%s." % (found, "" if show_all else " (chosen-settings domains; --all for every Apple domain)"))

if __name__ == "__main__":
    main()
