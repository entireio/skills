---
name: status
description: Show whether Entire records this repository, whether the user is logged in, and what to do next. Only the user starts this.
permissions:
  allow:
    - Exec(command -v)
    - Exec(entire version)
    - Exec(entire status)
    - Exec(entire auth status)
triggers: [user]
---

# Entire status

Change nothing. Run each command by itself, and stop at the first step that can't go on:

1. `command -v entire`. If it is missing, say so, point to `/entire:setup`, and
   stop.
2. `entire status` and `entire auth status --json`. Read `logged_in`: the second
   command exits 0 when logged out too. Outside a Git repository, report only the
   login.
3. `command -v entire-agent-devin`. Without it, Devin sessions aren't recorded,
   even where Entire is enabled.
4. In a repository, check `git ls-files -- .entire/settings.local.json` and
   `git ls-tree HEAD -- .entire/settings.local.json`. If either lists it, Entire
   ignores that tracked file. Otherwise read the file and check for
   `"external_agents": true`. Report the clone as configured only if Entire is
   also enabled. This does not prove an event reached a checkpoint.
5. In Devin Cloud check `entire version`. CLI 0.14.1 needs the updated plugin,
   recorder and `ENTIRE_DEVIN_CLOUD_REPO` set to the clone directory name for
   hooks delivered above the clone. Warn if this setup cannot be confirmed.

Report three things in a few lines: whether this clone records Devin, the login,
and the next command for whatever is off: `/entire:setup` if a program is missing,
then `/entire:login`, then `/entire:enable`. Entire can be on for other agents and still not record Devin, so
say which one you mean.
