---
name: enable
description: Turn on recording of Devin sessions in this repository. Only the user starts this.
permissions:
  allow:
    - Exec(command -v)
    - Exec(git rev-parse)
    - Exec(git remote get-url)
    - Exec(entire auth status)
  deny:
    - Exec(entire enable --global)
triggers: [user]
---

# Record Devin sessions in this repository

The user ran `/entire:enable`, so they asked for this in the repository you are
in. Do it there, and nowhere else.

1. Run `git rev-parse --show-toplevel`. Outside a Git repository, say so and stop:
   don't create one.
2. Run `command -v entire` and `command -v entire-agent-devin`, each by itself. If either is missing, point to
   `/entire:setup` and stop.
3. Before you turn it on, tell the user in two sentences what is saved: prompts,
   replies, tool output and Devin's thinking, with the secrets that Entire
   recognizes removed. It is uploaded with `git push`, so people who can read the
   repository can read it.
4. If the repository is public, or you can't tell, ask whether to go on, and wait
   for the answer. Otherwise go on.
5. Run `entire enable --agent devin`.
6. Report what it printed: which files to commit, and any warning. Don't commit
   them unless asked. Recording starts with the next Devin session, and each other
   clone needs the same command once.

Never run `entire enable --global`. It turns Entire on in every repository, and
only the user can run it, in their own terminal.
