---
name: login
description: Log in to Entire with a code that the user approves in their browser. Only the user starts this.
permissions:
  allow:
    - Exec(command -v)
    - Exec(entire auth status)
    - Exec(uname -s)
    - Exec(printenv DBUS_SESSION_BUS_ADDRESS)
    - Exec(printenv ENTIRE_TOKEN_STORE)
  deny:
    - Exec(entire auth token)
    - Exec(entire logout)
triggers: [user]
---

# Log in to Entire

The user ran `/entire:login`, so they asked to log in. That is the one case where
you may run `entire login`. Do it now, without asking again.

1. Run `entire auth status --json` and read `logged_in`. The command exits 0 when
   logged out too. If it is `true`, say which `user` is logged in and stop. If
   `entire` is missing, point the user to https://docs.entire.com/installation
   and stop.

2. Decide where the login is kept. Run `uname -s`,
   `printenv DBUS_SESSION_BUS_ADDRESS` and `printenv ENTIRE_TOKEN_STORE`, each by
   itself. On Linux
   with neither variable set, the system keyring usually can't work. Ask the user
   whether to keep the login in a file, which other programs under this account
   can read, and wait for the answer. If nobody can answer, stop. In a Devin
   cloud session, say first that a service account is the better way
   (`devin/setup/README.md` in https://github.com/entireio/skills), and never log
   in while an environment is being built: its snapshot is shared.

3. Start the login in the background. It waits for the approval, so never run it
   in the foreground:

   ```bash
   log=$(mktemp); nohup entire login --device >"$log" 2>&1 </dev/null & sleep 4; echo "$log"; cat "$log"
   ```

   If the user chose a file in step 2, put `ENTIRE_TOKEN_STORE=file` immediately
   before `nohup`. Use the same store for the status check in step 5.

4. Show the user the link after `Login URL:` and the code after `Device code:`,
   each on its own line. Ask them to open the link, check that the code matches,
   approve, and tell you when they have. If neither line is there, show what the
   log says. Stop there and wait for their answer.

5. Then run `entire auth status --json` again. For the file option, run
   `ENTIRE_TOKEN_STORE=file entire auth status --json`. If `logged_in` is `true`, say who
   is logged in. If not, read the log: the code may have expired, and then the
   user can run `/entire:login` again. If the login is in a file, tell the user
   to put `"token_store": "file"` in Entire's `config.json`, or later sessions
   won't find it.

An error such as `CONNECT tunnel failed, response 403` means the network blocks
Entire. Say that `entire.io`, `entire.com` and their subdomains must be allowed,
and don't retry.

Never print a token, and never run `entire auth token`. Log out only if the user
asks for it: `entire logout` also ends their sessions on other machines, so give
them the command to run.
