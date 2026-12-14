#!/usr/bin/env bash
set -euo pipefail

# Safely preview, install (with backup), or uninstall Perch hooks in ~/.claude/settings.json
# or ~/.codex/hooks.json.
# Usage:
#   ./Scripts/manage-claude-hooks.sh preview   [claude|codex]
#   ./Scripts/manage-claude-hooks.sh install   [claude|codex]
#   ./Scripts/manage-claude-hooks.sh uninstall [claude|codex]

ACTION="${1:-preview}"
TARGET="${2:-claude}"
ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
APP_SUPPORT="$HOME/Library/Application Support/Perch"
HELPER_DST="${APP_SUPPORT}/perch-agent-hook.sh"

if [ "$TARGET" = "codex" ]; then
  CONFIG_PATH="$HOME/.codex/hooks.json"
  EVENTS='["UserPromptSubmit","PostToolUse","PermissionRequest","Stop","Interrupt","SessionEnd"]'
else
  TARGET="claude"
  CONFIG_PATH="$HOME/.claude/settings.json"
  EVENTS='["UserPromptSubmit","PostToolUse","PostToolUseFailure","PermissionRequest","Notification","Stop","StopFailure","SessionEnd"]'
fi

python3 - "$ACTION" "$TARGET" "$CONFIG_PATH" "$HELPER_DST" "$ROOT_DIR/Scripts/perch-agent-hook.sh" "$EVENTS" <<'PY'
import datetime, difflib, json, os, shutil, stat, sys

action, target, config_path, helper_dst, helper_src, events_json = sys.argv[1:7]
events = json.loads(events_json)
marker = "perch-agent-hook.sh"
escaped = helper_dst.replace("'", "'\\''")
command = f"'{escaped}' {target}"

def is_perch_handler(h):
    return isinstance(h, dict) and marker in str(h.get("command", ""))

def remove_perch(groups):
    out = []
    for g in groups:
        if not isinstance(g, dict) or not isinstance(g.get("hooks"), list):
            out.append(g)
            continue
        rem = [h for h in g["hooks"] if not is_perch_handler(h)]
        if rem:
            ng = dict(g)
            ng["hooks"] = rem
            out.append(ng)
    return out

before_text = ""
data = {}
if os.path.exists(config_path):
    with open(config_path, "r", encoding="utf-8") as f:
        before_text = f.read()
    if before_text.strip():
        data = json.loads(before_text)

if action in ("preview", "install"):
    hooks = data.get("hooks") if isinstance(data.get("hooks"), dict) else {}
    for ev in events:
        groups = hooks.get(ev) if isinstance(hooks.get(ev), list) else []
        groups = remove_perch(groups)
        groups.append({"hooks": [{"type": "command", "command": command, "async": True}]})
        hooks[ev] = groups
    data["hooks"] = hooks
elif action == "uninstall":
    hooks = data.get("hooks")
    if isinstance(hooks, dict):
        for ev in list(hooks.keys()):
            if isinstance(hooks[ev], list):
                cleaned = remove_perch(hooks[ev])
                if cleaned:
                    hooks[ev] = cleaned
                else:
                    del hooks[ev]
        if not hooks:
            data.pop("hooks", None)
else:
    sys.exit(f"Unknown action: {action}")

after_text = json.dumps(data, indent=2, sort_keys=True) + "\n"
diff = "".join(difflib.unified_diff(
    before_text.splitlines(keepends=True),
    after_text.splitlines(keepends=True),
    fromfile=f"{config_path} (before)",
    tofile=f"{config_path} (after)",
))
print(diff if diff else "(no changes)")

if action == "install":
    os.makedirs(os.path.dirname(helper_dst), mode=0o700, exist_ok=True)
    shutil.copyfile(helper_src, helper_dst)
    os.chmod(helper_dst, 0o700)
    os.makedirs(os.path.dirname(config_path), exist_ok=True)
    if os.path.exists(config_path):
        stamp = datetime.datetime.now().strftime("%Y%m%d-%H%M%S")
        backup = f"{config_path}.perch-backup-{stamp}"
        shutil.copy2(config_path, backup)
        print(f"Backup written: {backup}")
    with open(config_path, "w", encoding="utf-8") as f:
        f.write(after_text)
    print(f"Installed {target} hooks in {config_path}")
elif action == "uninstall":
    if os.path.exists(config_path):
        with open(config_path, "w", encoding="utf-8") as f:
            f.write(after_text)
        print(f"Removed Perch hooks from {config_path}")
    # Remove helper only if neither Claude nor Codex references it anymore
    still_used = False
    for p in (os.path.expanduser("~/.claude/settings.json"), os.path.expanduser("~/.codex/hooks.json")):
        if os.path.exists(p) and marker in open(p, "r", encoding="utf-8").read():
            still_used = True
    if not still_used and os.path.exists(helper_dst):
        os.remove(helper_dst)
        print(f"Removed helper script: {helper_dst}")
PY
