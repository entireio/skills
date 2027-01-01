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
4. In a repository, read `.entire/settings.local.json`. Devin is recorded in this
   clone only if that file has `"external_agents": true`.

Report three things in a few lines: whether this clone records Devin, the login,
and the next command for whatever is off: `/entire:setup` if a program is missing,
then `/entire:login`, then `/entire:enable`. Entire can be on for other agents and still not record Devin, so
say which one you mean.
