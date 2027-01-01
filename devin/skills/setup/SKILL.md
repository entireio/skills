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
   has no release yet. The build needs Go 1.26 or a Go installation that can
   download that toolchain. If the installed plugin contains
   `devin/recorder/go.mod`, offer its bundled source and show the following
   command for approval. Use only the verified plugin folder from step 2.

   ```bash
   bash '<plugin folder>/devin/setup/setup.sh' install-capture --source '<plugin folder>/devin/recorder'
   ```

   Otherwise the script downloads one fixed commit. Offer this command instead:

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
