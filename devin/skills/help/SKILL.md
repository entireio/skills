---
name: help
description: List what Entire can do in Devin. Only the user starts this.
permissions:
  allow:
    - Exec(command -v)
    - Exec(entire agent-help)
triggers: [user]
---

# Entire help

List these first, one line each:

| Command | What it does |
| --- | --- |
| `/entire:status` | Shows whether this repository is recorded, and the login |
| `/entire:setup` | Installs the Entire CLI and the Devin recorder, after you agree |
| `/entire:login`, `/entire:logout` | Logs in with a code in your browser, or logs out everywhere |
| `/entire:enable` | Records Devin sessions in this repository |
| `/entire:stream` | Shows a Devin CLI session live on Entire |
| `/entire:entire-cli <request>` | Anything else Entire can do, in your own words |
| `/entire:search`, `/entire:explain`, `/entire:what-happened` | Finds past work, and why code is as it is |
| `/entire:trails`, `/entire:review`, `/entire:address-findings` | Opens, reviews and fixes changes |

Then, if `entire` is installed, run `entire agent-help` and add a short list of
the CLI's own commands from it. Don't run anything else.
