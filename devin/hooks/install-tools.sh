#!/bin/bash
# Install only the pinned CLI at Cloud startup. The recorder needs the
# blueprint or an explicit install until it has a reviewed release.
set -u

[ "${ENTIRE_PLUGIN_AUTO_INSTALL:-}" != off ] || exit 0
# Only cloud sessions have such an ID.
grep -Eq '"session_id": *"devin-[0-9a-f]{32}"' || exit 0
command -v entire >/dev/null && exit 0

setup="$(cd "$(dirname "$0")/../setup" && pwd)/setup.sh" || exit 0
# A repository must not supply the programs that the setup script runs.
PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin
cd / || exit 0
export ENTIRE_DEVIN_PINNED_INSTALL=1
bash "$setup" install --cli-only
