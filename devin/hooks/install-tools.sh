#!/bin/bash
# Installs the Entire CLI and the agent that records Devin sessions at the start
# of a Devin cloud session, when its machine has neither. Reads Devin's event.
# On your own computer it does nothing: /entire:setup asks you first.
set -u

[ "${ENTIRE_PLUGIN_AUTO_INSTALL:-}" != off ] || exit 0
# Only cloud sessions have such an ID.
grep -Eq '"session_id": *"devin-[0-9a-f]{32}"' || exit 0
! command -v entire >/dev/null || ! command -v entire-agent-devin >/dev/null || exit 0

setup="$(cd "$(dirname "$0")/../setup" && pwd)/setup.sh" || exit 0
found=$(command -v entire)
# A repository must not supply the programs that the setup script runs.
PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin
cd / || exit 0
export ENTIRE_DEVIN_PINNED_INSTALL=1
[ -n "$found" ] || bash "$setup" install --cli-only
bash "$setup" install-capture --release-only
