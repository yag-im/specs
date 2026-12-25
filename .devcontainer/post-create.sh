#!/usr/bin/env bash

set -euo pipefail

mkdir -p /workspaces/specs/.vscode
cp /workspaces/specs/.devcontainer/vscode/* /workspaces/specs/.vscode

if ! command -v openspec >/dev/null 2>&1; then
    echo "Installing OpenSpec..."
    curl -fsSL https://openspec.dev/cli/install.sh | sh
fi

# Generate OpenSpec agent skills in .agents/skills (overwritten on every run; don't hand-edit).
# Add "verify" to the core workflows;
openspec config set profile custom >/dev/null
openspec config set workflows '["propose","explore","apply","update","sync","archive","verify"]' >/dev/null
openspec init --tools github-copilot --scope project --no-animation --no-copilot-cloud </dev/null

echo "Devcontainer bootstrap complete."
