"""Set chosen keys in a TOML file, leaving every other line untouched.

    python3 -I lib/toml-set.py KEYS_FILE TARGET_FILE [--check]

KEYS_FILE holds plain `key = value` lines, optionally under `[table]`
headers, exactly as they should appear in TARGET_FILE. `{HOME}` in a value is
replaced with $HOME. For each key, the matching line in the same table of
TARGET_FILE is replaced, or added to that table (the table is appended when
missing). Top-level keys go above the first table. Comments, other keys,
and formatting in TARGET_FILE are preserved.

Prints "changed" or "unchanged". With --check, only reports (exit 1 when a
change is needed). Line-based on purpose: Python 3.9 (the Command Line
Tools' python3) has no TOML writer, and the files involved are simple.
"""
import os
import re
import sys

HEADER = re.compile(r"^\s*\[([^\[\]]+)\]\s*(#.*)?$")
KEYLINE = re.compile(r"^\s*([A-Za-z0-9_.\"'-]+)\s*=")


def parse_keys(path):
    """Return [(table, key, line)] from KEYS_FILE, in order."""
    out, table = [], ""
    home = os.environ.get("HOME", "")
    with open(path) as f:
        for raw in f:
            line = raw.rstrip("\n")
            if not line.strip() or line.lstrip().startswith("#"):
                continue
            m = HEADER.match(line)
            if m:
                table = m.group(1).strip()
                continue
            k = KEYLINE.match(line)
            if k:
                out.append((table, k.group(1), line.replace("{HOME}", home)))
    return out


def apply(lines, wanted):
    for table, key, newline in wanted:
        # Locate the table's span: [start, end) of its body lines.
        if table == "":
            start = 0
        else:
            start = None
            for i, line in enumerate(lines):
                m = HEADER.match(line)
                if m and m.group(1).strip() == table:
                    start = i + 1
                    break
            if start is None:
                if lines and lines[-1].strip():
                    lines.append("")
                lines.extend(["[%s]" % table, newline])
                continue
        end = len(lines)
        for i in range(start, len(lines)):
            if HEADER.match(lines[i]):
                end = i
                break
        for i in range(start, end):
            k = KEYLINE.match(lines[i])
            if k and k.group(1) == key:
                lines[i] = newline
                break
        else:
            # Insert after the last non-blank line of the table body.
            at = end
            while at > start and not lines[at - 1].strip():
                at -= 1
            lines.insert(at, newline)
    return lines


def main():
    args = [a for a in sys.argv[1:] if a != "--check"]
    check = "--check" in sys.argv[1:]
    keys_file, target = args
    with open(target) as f:
        original = f.read().split("\n")
    if original and original[-1] == "":
        original = original[:-1]
    updated = apply(list(original), parse_keys(keys_file))
    if updated == original:
        print("unchanged")
        return 0
    print("changed")
    if check:
        return 1
    with open(target, "w") as f:
        f.write("\n".join(updated) + "\n")
    return 0


if __name__ == "__main__":
    sys.exit(main())
