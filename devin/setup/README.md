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

## Sign Devin sessions in

On your own machine, run `entire login`. Devin cloud sessions sign in as a [service account](https://docs.entire.com/guides/configuration/service-accounts), with no secret to store.

1. Create a service account for Devin. Give it access only to the repositories that Devin works in: it can read every stored session in each one.
2. Bind it to your Devin organization and one Devin environment:

   ```bash
   entire service-account bind acme/devin --provider devin \
     --pin organization=org-... --pin environment=...
   ```

   With `organization` alone, every session in your Devin organization can sign in. Add at least one of `environment`, `user`, `service_user`, `automation`, or `trigger`.
3. In [`blueprint.yaml`](blueprint.yaml), turn on the step that adds `devin-oidc`. Add `--service-account svc_...` to the install line. If your Auth URL is not `https://us.auth.entire.io`, also add `--auth-url`.

`entire` and `git` then sign in when they first need to, and renew the token before it expires. An `ENTIRE_TOKEN` that you set yourself is used instead. The token is kept only in memory (`/dev/shm`), readable by the user that runs Devin. So Devin, and any program it starts, can use it. Without `/dev/shm`, as on macOS, nothing is kept and each command signs in again.

A token works for about 45 minutes, even after you remove the binding. To stop access sooner, revoke the service account's grants.

This sign-in is set up for app.devin.ai. A Devin with its own address [issues tokens from that address](https://docs.devin.ai/product-guides/oidc), so use a secret with a short life, and replace it before it expires:

```bash
(umask 077; entire service-account secret create acme/devin --expires-in-days 30 > ~/devin.secret)
```

Store it only as a Devin secret named `ENTIRE_TOKEN`, then delete the file.

Sign-in is tested with Devin's own `devin-oidc` against a stand-in server, not yet with Devin or Entire.

## Use an Entire mirror

Devin clones from GitHub first. If the repository is mirrored on Entire, add the mirror in the clone after sign-in:

```bash
entire repo remote add entire
```

## Before you let Devin push

Two settings stop a merge that nobody approved. An admin sets both:

- **Block direct pushes** to the default branch. For a repository hosted on Entire, run `entire repo protection add <repo> HEAD --server-side-merge-only`. For a GitHub mirror, use GitHub's branch rules, and make them cover the Entire GitHub App.
- **A blocking Human Review gate** that does not count the author's own review.

`entire devin check` reads the first setting for repositories hosted on Entire. It lists the rest as not checked.

## What it does not do

- **Capture Devin sessions.** The capture agent has no release yet, so the check reports it as missing.
- **Turn Entire on in a repository.** Run `entire enable` there.
- **Spend tokens or share memory.** It never runs `entire brain setup`, and it never connects Brain to its hosted store. Both are for an admin to choose.

## How it installs

- It checks each download against a checksum in the script, and stops if one differs.
- It refuses a directory that any user can write to. It allows one that a group can write to, which is how some systems set up `/usr/local`.
- Files go in `/usr/local/lib/entire-devin`, with links in `/usr/local/bin`. Without permission to write there, it uses `~/.local`. Set `ENTIRE_DEVIN_PREFIX` to choose another directory.
- With `--service-account`, the `entire` and `git-remote-entire` links run this script, which gets a token and starts the real program.
- It does not replace an `entire` command or a plugin that you installed yourself.

## Change a version

1. In `setup.sh`, update the version and its four checksums from the release's `checksums.txt`.
2. Run `./setup_test.sh`. It downloads the real releases.
3. Commit, then put that commit and the script's new SHA-256 in `blueprint.yaml`.
