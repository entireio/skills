---
name: stream
description: Show a Devin CLI session live on Entire. Gives the user the command that reopens this session with streaming on. Only the user starts this.
permissions:
  allow:
    - Exec(command -v)
    - Exec(entire stream --help)
    - Exec(entire stream list)
    - Exec(entire auth status)
    - Exec(devin list)
  deny:
    - Exec(entire stream attach)
    - Exec(entire stream devin)
triggers: [user]
---

# Stream this session live

Entire can show a Devin CLI session live while it runs. It can't attach to a
session that is already running, so the user closes Devin and reopens the session
with one command. You prepare that command. Don't run it: it starts another Devin.

Never run or suggest `entire stream attach`. It can't stream Devin, and if another
agent's session is found in the environment, it would upload that one from its
start. Where a step says stop, stop, and offer no other way.

1. This works only for Devin CLI on the user's own machine. In Devin Desktop or a
   cloud session, say that it isn't supported there yet and stop.

2. Run `entire stream --help`.
   - If the CLI says the plugin is missing or the command is unknown, give
     the user `entire plugin install stream` and stop.
   - If the command fails for another reason, report that error and stop.
   - If help lists no `devin`, the installed stream plugin can't do this yet. Say
     so, give the user `entire plugin upgrade stream`, and stop. If that brings
     no newer version, support for Devin hasn't been released.

3. Run `entire auth status --json`. If `logged_in` is not `true`, ask the user to
   run `/entire:login` first, and stop.

4. Run `devin list --format json` in the folder where Devin was started. If it
   lists several sessions, show their titles and ask which one is this session.
   Use the `id` only if it is made of letters, digits, `-` and `_`.

5. Tell the user what is shared, in one or two sentences: what is said from then
   on, including tool output, with the secrets that Entire recognizes removed.
   People with write access to the repository on Entire can watch it live.

6. Give them these steps, with the real folder and id filled in:

   - Close this Devin session.
   - In a terminal, run:

     ```bash
     cd '<folder>'
     entire stream devin -- --resume '<id>'
     ```

   - Entire prints a link to watch the session. Streaming stops when they close
     Devin.

What was said before the restart isn't sent. They shouldn't have the same session
open anywhere else at the same time. Write each `'` in the folder as `'\''`.

If the user asks whether a session is streaming, run `entire stream list`.
