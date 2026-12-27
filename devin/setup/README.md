# Entire setup for Devin

> **Draft.** The script is tested on Linux x86-64 only. Nothing here has run inside Devin yet.

`setup.sh` installs the Entire CLI, Graph, and Brain at pinned versions, checks a setup, and removes it again. It also has downloads for Linux ARM64 and for macOS, but those are untested. It does not support Windows.

| Command | What it does |
| --- | --- |
| `./setup.sh install` | Installs the tools. You can run it again at any time. |
| `entire devin check` | Lists what is missing, with the command that fixes it. Changes nothing. Exits 1 if there is something to fix. It needs `jq` to check Devin's hooks. |
| `entire devin check --tools` | Checks only the tools, for a snapshot build that has no sign-in or repository. |
| `entire devin uninstall` | Removes what `install` added. |

For Devin cloud, copy [`blueprint.yaml`](blueprint.yaml) into your organization blueprint.

## What it does not do

- **Sign in.** Run `entire login` on your own machine. Devin cloud sessions need `ENTIRE_TOKEN`; see [OpenID Connect](https://docs.entire.com/guides/configuration/oidc).
- **Capture Devin sessions.** The capture agent has no release yet, so the check reports it as missing.
- **Turn Entire on in a repository.** Run `entire enable` there.
- **Spend tokens or share memory.** It never runs `entire brain setup`, and it never connects Brain to its hosted store. Both are for an admin to choose.

## How it installs

- It checks each download against a checksum in the script, and stops if one differs.
- It refuses a directory that any user can write to. It allows one that a group can write to, which is how some systems set up `/usr/local`.
- Files go in `/usr/local/lib/entire-devin`, with links in `/usr/local/bin`. Without permission to write there, it uses `~/.local`. Set `ENTIRE_DEVIN_PREFIX` to choose another directory.
- It does not replace an `entire` command or a plugin that you installed yourself.

## Change a version

1. In `setup.sh`, update the version and its four checksums from the release's `checksums.txt`.
2. Run `./setup_test.sh`. It downloads the real releases.
3. Commit, then put that commit and the script's new SHA-256 in `blueprint.yaml`.
