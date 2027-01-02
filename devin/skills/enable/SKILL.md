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
3. Explain that Entire saves prompts, replies, tool output and, when available
   locally, Devin's thinking. Entire removes secrets it recognizes and uploads
   the checkpoint with `git push`, making it visible to repository readers.
   In a cloud workspace with multiple enabled repositories, also explain that
   shared prompts and tool output can appear in each one where Devin commits.
4. If the repository is public, or you can't tell, ask whether to go on, and wait
   for the answer. Otherwise go on.
5. Run `entire enable --agent devin`.
6. Report what it printed: which files to commit, and any warning. Don't commit
   them unless asked. Recording starts with the next Devin session, and each other
   clone needs the same command once.

Never run `entire enable --global`. It turns Entire on in every repository, and
only the user can run it, in their own terminal.
