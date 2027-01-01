---
trigger: model_decision
description: Which Entire command answers a question about recent activity, token use, line history, live agent work, product changes or the Entire API
---

# Which Entire command answers what

| Question | Command |
| --- | --- |
| Which checkpoint, agent and prompt is behind each line of a file? | `entire blame '<file>:<line>' --json` |
| Why does this one line exist? Experimental | `entire why '<file>:<line>' --json` |
| How many tokens do sessions here use, and how can they use fewer? | `entire tokens profile --json` |
| What did I or my team do today, this week or this month? | `entire recap --static --week` |
| What have I done across repositories lately? | `entire activity`, or `entire activity --commits` |
| What are other agents doing in this repository right now? | `entire session intents --json` |
| Which experimental commands are there? | `entire labs` |
| What changed in Entire, or when did a feature arrive? | `entire changelog --json`, or `entire changelog search '<words>'` |
| Is there data no other command gives? | `entire api '<path>'`: internal, and can change without notice |

- `entire agent-help` has no entry for `blame` or `tokens`. Run
  `entire blame --help` and `entire tokens --help` for their flags.
- `recap` and `activity` need a login, as do `session intents` and `api`.
  If one says so, ask the user to run `/entire:login`.
- `blame` says which session last touched a line. It doesn't say whether a
  person or an agent wrote it, so don't claim that it does.
- For a full explanation of a line or a symbol, use `/entire:what-happened` or
  `/entire:explain` instead of `why`.
- Give `entire api` only a path. A method, field or body can change data.
