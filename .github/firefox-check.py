#!/usr/bin/env python3
"""Compares two Firefox releases for what pkgs/firefox sets.

    firefox-check.py OLD NEW     e.g. 162.0 162.0.1

Prints Markdown: prefs this repository sets (busylinux.js, syspref.js and
policies.json's Preferences) that NEW removed or renamed, or whose default
changed; prefs NEW added; policies NEW added or removed; and settings in
policies.json that NEW's policy schema does not know. Run it for every
Firefox update and review syspref.js, busylinux.js and policies.json against
it. Reads Firefox's source from GitHub (mozilla-firefox/firefox), only the
files where defaults and policies are defined.
"""
import json
import re
import sys
import urllib.request
from pathlib import Path

REPO = Path(__file__).resolve().parent.parent
FILES = Path(REPO, "pkgs/firefox/files")
RAW = "https://raw.githubusercontent.com/mozilla-firefox/firefox/{tag}/{path}"
PREF_FILES = [
    "browser/app/profile/firefox.js",
    "modules/libpref/init/all.js",
    "modules/libpref/init/StaticPrefList.yaml",
]
SCHEMA = "browser/components/enterprisepolicies/schemas/policies-schema.json"
JS_PREF = re.compile(r'^\s*(?:pref|sticky_pref|lockPref)\(\s*"([^"]+)"\s*,\s*(.*?)\s*(?:,\s*locked\s*)?\)\s*;', re.M)


def short(value):
    return value if len(value) <= 80 else value[:77] + "..."


def tag(version):
    return "FIREFOX_" + version.replace(".", "_") + "_RELEASE"


def fetch(version, path):
    url = RAW.format(tag=tag(version), path=path)
    with urllib.request.urlopen(url, timeout=60) as r:
        return r.read().decode()


def defaults(version):
    """Every pref with a default in Firefox's pref files: name -> value."""
    out = {}
    for path in PREF_FILES:
        text = fetch(version, path)
        if path.endswith(".yaml"):
            name = None
            for line in text.splitlines():
                m = re.match(r"- name:\s*(\S+)", line)
                if m:
                    name = m.group(1)
                    out.setdefault(name, "?")
                    continue
                m = re.match(r"\s+value:\s*(.*)", line)
                if name and m:
                    out[name] = m.group(1).strip()
                    name = None
        else:
            for m in JS_PREF.finditer(text):
                out.setdefault(m.group(1), m.group(2))
    return out


def ours():
    """The prefs this repository sets: name -> where."""
    out = {}
    for f in ("busylinux.js", "syspref.js"):
        for m in JS_PREF.finditer(Path(FILES, f).read_text()):
            out[m.group(1)] = f
    policies = json.loads(Path(FILES, "policies.json").read_text())["policies"]
    for name in policies.get("Preferences", {}):
        out.setdefault(name, "policies.json Preferences")
    return out


def unknown_settings(value, schema, path):
    """Keys of policies.json that the schema does not describe."""
    if not isinstance(value, dict) or not isinstance(schema, dict):
        return []
    props = schema.get("properties")
    if props is None or schema.get("patternProperties") or schema.get("additionalProperties"):
        return []
    found = []
    for k, v in value.items():
        if k not in props:
            found.append(path + k)
        else:
            found += unknown_settings(v, props[k], path + k + ".")
    return found


def main(old, new):
    d_old, d_new = defaults(old), defaults(new)
    mine = ours()
    s_old = json.loads(fetch(old, SCHEMA))["properties"]
    s_new = json.loads(fetch(new, SCHEMA))["properties"]
    policies = json.loads(Path(FILES, "policies.json").read_text())["policies"]

    print(f"## Firefox {old} -> {new}: prefs and policies\n")
    gone = sorted(p for p in mine if p in d_old and p not in d_new)
    changed = sorted(p for p in mine if p in d_old and p in d_new and d_old[p] != d_new[p])
    print("**Prefs set here that no longer have a default** (removed or renamed; find "
          "what replaced them):\n")
    print("\n".join(f"- `{p}` ({mine[p]})" for p in gone) or "- none")
    print("\n**Prefs set here whose default changed** (still needed? still right?):\n")
    print("\n".join(f"- `{p}` ({mine[p]}): `{short(d_old[p])}` -> `{short(d_new[p])}`" for p in changed) or "- none")

    added = sorted(set(d_new) - set(d_old))
    removed = sorted(set(d_old) - set(d_new) - set(gone))
    print(f"\n**Prefs added in {new}** ({len(added)}; look for privacy, security, "
          "performance and Wayland ones):\n")
    print("\n".join(f"- `{p}` = `{short(d_new[p])}`" for p in added[:300]) or "- none")
    if len(added) > 300:
        print(f"- ... and {len(added) - 300} more")
    print(f"\n**Prefs removed in {new}** (not set here): {len(removed)}")

    print(f"\n**Policies added in {new}:**\n")
    print("\n".join(f"- `{p}`: {s_new[p].get('description', '')}" for p in sorted(set(s_new) - set(s_old)))
          or "- none")
    print(f"\n**Policies removed in {new}:**\n")
    print("\n".join(f"- `{p}`" for p in sorted(set(s_old) - set(s_new))) or "- none")
    print(f"\n**Settings in policies.json that {new}'s schema does not know:**\n")
    print("\n".join(f"- `{p}`" for p in unknown_settings(policies, {"properties": s_new}, "")) or "- none")


if __name__ == "__main__":
    if len(sys.argv) != 3:
        sys.exit(__doc__)
    main(sys.argv[1], sys.argv[2])
