#!/usr/bin/env bash
#
# Idempotent devcontainer bootstrap. Safe to re-run at any time.
set -euo pipefail

OPENSPEC_VERSION="2.3.0"

repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "${repo_root}"

# Install the pinned OpenSpec CLI if it is not already available at that version.
if [[ "$(openspec --version 2>/dev/null || true)" != "${OPENSPEC_VERSION}" ]]; then
  echo "Installing OpenSpec ${OPENSPEC_VERSION}..."
  npm install -g "@fission-ai/openspec@${OPENSPEC_VERSION}"
fi

echo "Devcontainer bootstrap complete."
