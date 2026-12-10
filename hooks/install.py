#!/usr/bin/env python3
"""Nainstaluje (nebo s --uninstall odebere) hooks Claude Overview do ~/.claude/settings.json.

Skript hooku se zkopíruje do ~/.claude-overview/hook.sh, aby fungoval nezávisle na této složce.
Před každou změnou se uloží záloha settings.json.
"""
import json, os, shutil, sys, time

HOME = os.path.expanduser("~")
SETTINGS = os.path.join(HOME, ".claude", "settings.json")
TARGET_DIR = os.path.join(HOME, ".claude-overview")
TARGET = os.path.join(TARGET_DIR, "hook.sh")
MARK = ".claude-overview/hook.sh"
EVENTS = ["SessionStart", "UserPromptSubmit", "PostToolUse", "PermissionRequest",
          "Notification", "Stop", "SessionEnd"]

def load():
    if not os.path.exists(SETTINGS):
        return {}
    with open(SETTINGS) as f:
        return json.load(f)

def save(data):
    if os.path.exists(SETTINGS):
        shutil.copy2(SETTINGS, SETTINGS + time.strftime(".bak-%Y%m%d-%H%M%S"))
    tmp = SETTINGS + ".tmp"
    with open(tmp, "w") as f:
        json.dump(data, f, indent=2, ensure_ascii=False)
        f.write("\n")
    os.replace(tmp, SETTINGS)

def strip(data):
    hooks = data.get("hooks", {})
    for ev in list(hooks):
        groups = []
        for g in hooks[ev]:
            g = dict(g)
            g["hooks"] = [h for h in g.get("hooks", []) if MARK not in h.get("command", "")]
            if g["hooks"]:
                groups.append(g)
        if groups:
            hooks[ev] = groups
        else:
            del hooks[ev]
    if not hooks:
        data.pop("hooks", None)
    return data

def main():
    data = strip(load())
    if "--uninstall" in sys.argv:
        save(data)
        print("Hooks Claude Overview odebrány.")
        return
    os.makedirs(TARGET_DIR, exist_ok=True)
    shutil.copy2(os.path.join(os.path.dirname(os.path.abspath(__file__)), "hook.sh"), TARGET)
    os.chmod(TARGET, 0o755)
    hooks = data.setdefault("hooks", {})
    for ev in EVENTS:
        hooks.setdefault(ev, []).append({
            "hooks": [{"type": "command", "command": f'"$HOME/{MARK}" {ev}', "timeout": 5}]
        })
    save(data)
    print(f"Hooks nainstalovány pro: {', '.join(EVENTS)}")
    print(f"Skript: {TARGET}, události: {TARGET_DIR}/events.log")
    print("Projeví se v nově spuštěných sessions.")

main()
