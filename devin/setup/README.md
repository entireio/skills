# Entire setup for Devin

> **Preview.** The installer has been tested on Linux (x86-64 and ARM64) and macOS (ARM64). It pins capture agent `092a564` and CLI 0.14.1. For Cloud capture on CLI 0.14.1, set the clone directory as described below. Without it, this version misses events delivered above the repository.

`setup.sh` installs the Entire CLI, Graph, and Brain at pinned versions, checks a setup, and removes it again. It runs on Linux and macOS. The download for Macs with an Intel processor is untested. It does not support Windows.

| Command | What it does |
| --- | --- |
| `./setup.sh install` | Installs the tools. You can run it again at any time. |
| `entire devin install-capture` | Builds and installs the agent that records Devin sessions. It is unreleased. |
| `entire devin check` | Lists what is missing, with the command that fixes it. Changes nothing. Exits 1 if there is something to fix. It needs `jq` to check Devin's hooks. |
| `entire devin check --tools` | Checks only the tools, for a snapshot build that has no sign-in or repository. |
| `entire devin uninstall` | Removes what `install` and `install-capture` added, and lists what stays. |

For Devin Cloud, [`blueprint.yaml`](blueprint.yaml) is a preview template. Its installer URL points to a review commit that could become unavailable after a squash or branch deletion. Check the [pins](#change-a-version) before copying it into your organization blueprint. By default it installs and checks the tools only. [Sign-in](#sign-devin-sessions-in) and [capture](#record-devin-sessions) each require an extra step.

## Sign Devin sessions in

On your own machine, run `entire login`. Devin cloud sessions sign in as a [service account](https://docs.entire.com/guides/configuration/service-accounts), with no secret to store.

1. Create a service account for Devin. Give it access only to the repositories that Devin works in: it can read every stored session in each one. Read [Before you let Devin push](#before-you-let-devin-push) to choose its role.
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

A live Devin Cloud session exchanged its identity using `devin-oidc` and a service account bound to the organization, user and session. It cloned a private Entire repository and pushed a commit with its checkpoint. The test installed the sign-in helper inside the session. A fresh blueprint build still needs verification.

## Use an Entire mirror

Not yet tested. Devin clones from GitHub first. If the repository is mirrored on Entire, run `entire login`, then add the mirror in the clone. A [service account can't use a GitHub mirror](https://docs.entire.com/guides/configuration/service-accounts), so this does not work with the sign-in above.

```bash
entire repo remote add entire
```

## Record Devin sessions

`entire-agent-devin` has no release yet. Both build paths need the CLI installed by `setup.sh` and a Go 1.26 or later toolchain. Go 1.21 or later can download that toolchain automatically. The pinned download enables this with `GOTOOLCHAIN=auto`. Local builds use your Go settings. Uncached dependencies can require proxy.golang.org, storage.googleapis.com and sum.golang.org.

**Git checkout or GitHub plugin.** The skills repository omits the recorder source. This command fetches the exact `CAPTURE_COMMIT` from `entireio/external-agents` on github.com. If that revision is unavailable, use a trusted source copy as described below. Do not substitute the latest branch.

```bash
entire devin install-capture
```

**Standalone preview ZIP.** The separately assembled `Entire-Devin-Plugin.zip` includes the recorder. From its extracted root, use the bundled module with a writable installation prefix you own.

```sh
entire-devin install-capture --source "$PWD/devin/recorder"
```

Then, in each repository, run `entire enable --agent devin` once and commit `.devin/hooks.v1.json` and `.entire/`. Every other clone needs the same command too, because Git doesn't track the setting that turns capture on. There it changes no committed file.

For Devin cloud, turn on the capture step in [`blueprint.yaml`](blueprint.yaml), install [Entire's plugin](../README.md), and add this to the blueprint of the repository you want recorded:

```yaml
maintenance:
  - name: Turn on Entire in this clone
    run: entire enable --agent devin
```

It can save prompts, replies and tool output. Local sessions can also include Devin's thinking. Entire removes the secrets that it recognizes, but it can miss some. A `git push` also pushes these checkpoints, unless you [keep them local](https://docs.entire.com/guides/checkpoints/keep-checkpoints-local).

The agent keeps working files in the clone's `.git/entire-devin`, in some cases until the work is committed. They can hold secrets, and `entire disable --uninstall` can leave them. In that clone, `entire devin uninstall --delete-records` deletes them for all its worktrees, with any turns that are not committed yet. It can't find your other clones, so it prints the command to run there.

Keep one opted-in clone per cloud workspace when repositories have different audiences. Cloud hooks can run in `~/repos` without identifying a repository. The CLI forwards those events to each enabled clone that permits external agents. If Devin commits in multiple such clones, their checkpoints can share prompts and tool output.

`entire devin check` reports a failure in the last capture. Real Devin CLI sessions have been captured on Linux and macOS with development builds. A commit in the first tool call can lack the model name.

To save a cloud session on Entire, Devin's service account needs the `writer` role. Cloud hooks report tool calls and results. The final reply is available when Devin supplies it. They can omit the first prompt and leave out Devin's thinking, the model and token counts. When Devin omits the first prompt, recording before the first shell command lets Entire link a commit made by that command. This requires both the plugin's `PreToolUse` hook and a recorder that handles it. That case has been checked with simulated cloud events and real Git commits.

For hooks that start above a clone on CLI 0.14.1, export
`ENTIRE_DEVIN_CLOUD_REPO` in the session environment before starting Devin.
For a clone at `~/repos/delivery-window`, use `delivery-window`. The updated
plugin checks the Cloud session ID and limits forwarding to that direct child.
It needs `/usr/bin/python3` and Devin's plugin root. This path has been checked
with simulated events, the released CLI and real commits. Keep one enabled
clone per session. The selector applies to hooks started above a clone.

Unscoped Cloud capture needs the [CLI routing fix](https://entire.com/gh/entireio/cli/-/trails/3719/changes/2065) and [capture changes](https://entire.com/gh/entireio/external-agents/-/trails/3719/changes/15). After updating both pins, verify a fresh blueprint build by starting a new session, making a commit and opening its checkpoint in Entire. A passing `check --tools` only verifies the installed tools.

## Install from local builds

These options execute local code. Use trusted inputs and choose an empty
installation prefix you own. `--local-bin` takes an absolute directory with
executable `entire` and `git-remote-entire` reporting the same version. It
skips Graph and Brain. `--source` takes an absolute Go module directory
containing `go.mod` and `cmd/entire-agent-devin`.

**From Git checkouts.** Put trusted checkouts of `entireio/skills`,
`entireio/cli` and `entireio/external-agents` in sibling directories named
`skills`, `cli` and `external-agents`. Use a CLI revision supporting Devin
and the recorder revision in `CAPTURE_COMMIT`. From their parent directory,
with a Go toolchain that satisfies both modules, run

```sh
export ENTIRE_DEVIN_PREFIX="$PWD/installed"
mkdir -p bin
(cd cli && GOWORK=off go build -o ../bin/entire ./cmd/entire &&
  GOWORK=off go build -o ../bin/git-remote-entire ./cmd/git-remote-entire)
bash skills/devin/setup/setup.sh install --local-bin "$PWD/bin"
export PATH="$ENTIRE_DEVIN_PREFIX/bin:$PATH"
entire-devin install-capture --source "$PWD/external-agents/agents/entire-agent-devin"
entire devin check --tools
```

**From the separate development kit.** Use these commands only if you have
`Entire-for-Devin.zip`. Start in the extracted directory containing `START.md`,
`plugin/`, `bin/`, `src/` and `build.sh`. The kit bundles CLI source in
`src/cli` and the recorder in `src/agents/entire-agent-devin`. Run `./build.sh`
with Go 1.27.5 or automatic toolchain download to rebuild for your machine.
The skills checkout and standalone plugin ZIP omit this kit layout.

```sh
export ENTIRE_DEVIN_PREFIX="$PWD/installed"
bash plugin/devin/setup/setup.sh install --local-bin "$PWD/bin"
export PATH="$ENTIRE_DEVIN_PREFIX/bin:$PATH"
entire-devin install-capture --source "$PWD/src/agents/entire-agent-devin"
entire devin check --tools
```

## Before you let Devin push

Choose the role of Devin's service account first:

- **`reader`:** Devin can't push to Entire. Neither its commits nor its sessions are saved there.
- **`writer`:** Devin can push its commits, and its sessions with them. Give this role only to an account that you would trust to change the default branch.

An admin also sets these two. They protect against mistakes:

- **Block direct pushes** to the default branch. For a repository hosted on Entire, run `entire repo protection add <repo> HEAD --server-side-merge-only`. For a GitHub mirror, use GitHub's branch rules, and make them cover the Entire GitHub App.
- **A blocking Human Review gate** in which the author's own approval does not count. Require one approval, or two if your team can, and reset approvals after a push. With two, a trail that Devin opened needs two other approvals. Set it in the repository's settings on entire.com.

`entire devin check` reads the first setting for repositories on the Entire server that you are signed in to. It lists the rest as not checked.

## What it does not do

- **Turn Entire on in a repository.** Run `entire enable` there.
- **Spend tokens or share memory.** It never runs `entire brain setup`, and it never connects Brain to its hosted store. Both are for an admin to choose.

## Remove it

Taking Entire out of a repository needs the tools, so do that first:

1. In each repository, exit Devin and commit your work. The next steps can delete the record of a session whose work isn't committed.
2. If you installed the capture agent, run `entire agent remove devin` there. If it refuses, some work isn't saved yet. Don't go on. Its message names the sessions and says how to save the work. It doesn't warn about work older than a day, or about an ended session that changed no files, so don't skip step 1.
3. Run `entire disable --uninstall` there.
4. In one of those repositories, run `entire devin uninstall`. It removes nothing while that repository still uses Entire.

Keep this order. `entire disable --uninstall` removes the Git hooks even if work isn't saved yet, and after that a commit no longer saves it. If a session of the last day changed files that aren't committed, it ends with an error that names the session. Running it again doesn't save the work. Do this within a day instead:

1. Run `entire enable --agent devin` and commit your work.
2. Run `entire session attach <session id> --agent devin`. It shows what it will do and asks first. If you haven't pushed your last commit, it adds a line to it, so the commit gets a new hash. If you no longer have the ID, run `devin list --format csv` in the folder where you started Devin. The `id` column has it.
3. Go on with step 2 of the list above.

These steps also delete settings and hooks that your team committed to the repository. If your team still uses Entire, don't commit that deletion.

To leave Entire's hooks and settings in your repositories, add `--leave-repositories`. Commits and pushes still work there, but each commit prints that Entire is missing. Outside a repository the option is needed, because nothing can be checked there.

## How it installs

- It checks each download against a checksum in the script, and stops if one differs.
- It refuses a directory that any user can write to. It allows one that a group can write to, which is how some systems set up `/usr/local`.
- Files go in `/usr/local/lib/entire-devin`, with links in `/usr/local/bin`. Without permission to write there, it uses `~/.local`. Set `ENTIRE_DEVIN_PREFIX` to choose another directory.
- With `--service-account`, the `entire` and `git-remote-entire` links run this script, which gets a token and starts the real program.
- It does not replace an `entire` command or a plugin that you installed yourself.

## Change a version

1. In `setup.sh`, update the version and its four checksums from the release's `checksums.txt`. For the capture agent, update `CAPTURE_COMMIT`.
2. Run `./setup_test.sh`. It downloads the real releases and needs Go.
3. Before distributing the blueprint, pin a full commit on `main` containing the exact reviewed `setup.sh` and its SHA-256 in `blueprint.yaml`. Confirm the raw URL works and the recorder pin is also reachable. Keep both checks even if the review commits were squashed.
4. Run `bash setup_test.sh test_blueprint_pins_this_script test_blueprint_stops_on_a_tampered_script` from this directory with the pinned commit available locally. Then verify a fresh Cloud build.
