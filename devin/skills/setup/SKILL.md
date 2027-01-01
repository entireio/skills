---
name: setup
description: Install the Entire CLI and the recorder for Devin sessions, after the user agrees. Only the user starts this.
permissions:
  allow:
    - Exec(command -v)
    - Exec(entire version)
  ask:
    - Exec(bash)
    - Exec(sudo)
    - Exec(brew)
triggers: [user]
---

# Set up Entire

The user ran `/entire:setup`, so they want Entire installed. Start with step 1
now. Still show each command and what it installs, and wait for a yes before you
run it.

1. See what is there: `command -v entire`, `command -v git-remote-entire` and
   `command -v entire-agent-devin`, each by itself, and `entire version` if `entire`
   exists. Keep what is installed, and tell the user what you found.

2. If `entire` is missing, offer the setup script of this plugin. It installs the
   Entire CLI, Graph and Brain at fixed versions, and checks each download against
   a checksum. Locate the installed plugin root by going three folders up from
   `devin/skills/setup/`. Check for `.devin-plugin/plugin.json` there and use the
   `devin/setup/setup.sh` from that installation.

   ```bash
   bash '<plugin folder>/devin/setup/setup.sh' install
   ```

   On Windows, point the user to https://docs.entire.com/installation instead.

3. If `entire-agent-devin` is missing, explain that it records Devin sessions and
   has no release yet. The recorder needs Go 1.26 or later. Go 1.21 or later
   can download that toolchain when automatic toolchain selection is enabled.
   Verify the plugin folder as in step 2 even if the CLI was already installed.

   The preview ZIP bundles recorder source. If the verified installation contains
   `devin/recorder/go.mod` and `devin/recorder/cmd/entire-agent-devin`, offer
   the following command for approval.

   ```bash
   bash '<plugin folder>/devin/setup/setup.sh' install-capture --source '<plugin folder>/devin/recorder'
   ```

   Git installations omit the bundled recorder. For those installations, offer
   this command to download the pinned commit from `entireio/external-agents`.
   If the commit is unavailable, report that and stop. Never substitute a branch.

   ```bash
   bash '<plugin folder>/devin/setup/setup.sh' install-capture
   ```

   The script does this only for an Entire that it installed itself. If it says
   so, don't work around it. Tell the user what it printed, and that everything
   except recording works without the recorder.

4. Run `entire version` again. If a command is installed but not found, name the
   folder that is missing from `PATH`, and say that Devin needs a restart after the
   user adds it. Don't edit a shell profile unless they ask.

Then suggest `/entire:login`, and `/entire:enable` in the repository. Never run an
`entire` that comes from the repository you are working in. Write each `'` in the
folder as `'\''`.
