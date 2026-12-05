#!/bin/bash
# One-shot setup for ShareLaTeX @ TUM (or any self-hosted Overleaf Server Pro) on macOS.
#
# Before running:
#   1. Open your project on the server once while logged in (so you are a member).
#   2. Create a Git token in your account settings (e.g. https://sharelatex.tum.de/user/settings)
#      and copy it to the clipboard.
#
# Usage:
#   bash setup-sharelatex-tum.sh <project URL or project ID> [server URL]
#   e.g. bash setup-sharelatex-tum.sh https://sharelatex.tum.de/project/0123456789abcdef01234567
set -euo pipefail

DIR="$(cd "$(dirname "$0")" && pwd)"
INPUT="${1:-}"
SERVER="${2:-https://sharelatex.tum.de}"
SERVER="${SERVER%/}"

if [ -z "$INPUT" ]; then
  read -r -p "Project URL or ID: " INPUT
fi
PROJECT_ID="$(printf '%s' "$INPUT" | grep -oE '[0-9a-f]{24}' | head -1 || true)"
[ -z "$PROJECT_ID" ] && { echo "Could not find a 24-character project ID in: $INPUT"; exit 1; }
if [[ "$INPUT" == http* ]]; then
  SERVER="$(printf '%s' "$INPUT" | grep -oE '^https?://[^/]+')"
fi
HOST="$(printf '%s' "$SERVER" | sed -E 's#^https?://##')"

NODE="$(command -v node || true)"
[ -z "$NODE" ] && { echo "Node.js not found. Install it, e.g.: brew install node"; exit 1; }
command -v git >/dev/null || { echo "git not found. Install it with: xcode-select --install"; exit 1; }

echo "Installing dependencies…"
(cd "$DIR" && npm install --omit=dev --no-audit --no-fund --silent)

TOKEN="$(pbpaste | tr -d '[:space:]')"
if [[ "$TOKEN" != olp_* ]]; then
  echo "No Git token (starting with olp_) in the clipboard. Copy your token and run again."
  exit 1
fi
TOKEN_DIR="$HOME/.config/overleaf-mcp/tokens"
TOKEN_FILE="$TOKEN_DIR/$PROJECT_ID"
mkdir -p "$TOKEN_DIR"
( umask 077; printf '%s' "$TOKEN" > "$TOKEN_FILE" )
echo "✓ Token stored in $TOKEN_FILE"

echo "Checking Git access…"
if git ls-remote "https://git:${TOKEN}@${HOST}/git/${PROJECT_ID}" >/dev/null 2>&1; then
  echo "✓ Git access works"
else
  echo "✗ Git access failed. Check the token and that you are a member of the project."
  exit 1
fi

CONFIG="$HOME/Library/Application Support/Claude/claude_desktop_config.json"
mkdir -p "$(dirname "$CONFIG")"
[ -f "$CONFIG" ] && cp "$CONFIG" "$CONFIG.bak"
/usr/bin/env python3 - "$CONFIG" "$NODE" "$DIR/overleaf-mcp-server.js" "$PROJECT_ID" "$TOKEN_FILE" "$SERVER/git" <<'EOF'
import json, os, sys
cfg, node, script, pid, tokfile, base = sys.argv[1:]
data = {}
if os.path.exists(cfg) and os.path.getsize(cfg) > 0:
    with open(cfg) as f:
        data = json.load(f)
data.setdefault("mcpServers", {})[f"overleaf-{pid[:6]}"] = {
    "command": node,
    "args": [script],
    "env": {
        "OVERLEAF_PROJECT_ID": pid,
        "OVERLEAF_GIT_TOKEN_FILE": tokfile,
        "OVERLEAF_GIT_BASE_URL": base,
    },
}
with open(cfg, "w") as f:
    json.dump(data, f, indent=2)
EOF
echo "✓ Claude Desktop config updated (backup: $CONFIG.bak)"
echo "Now quit Claude Desktop completely (Cmd+Q) and reopen it."
