---
name: logout
description: Log out of Entire on all of the user's machines, after they confirm. Only the user starts this.
permissions:
  allow:
    - Exec(entire auth status)
  ask:
    - Exec(entire logout)
  deny:
    - Exec(entire auth token)
    - Exec(entire logout --everywhere)
triggers: [user]
---

# Log out of Entire

1. Run `entire auth status --json`. If `logged_in` is `false`, say so and stop.
2. Tell the user that this logs out every saved login, and ends its CLI sessions
   on their other machines too. Ask whether to go ahead, and stop until they
   answer. Running `/entire:logout` is not that answer. If nobody can answer, don't
   log out.
3. After a yes, run `entire logout`. Don't add `--everywhere`, which also signs
   their browser out.
4. Run `entire auth status --json` again and say what it shows. If `ENTIRE_TOKEN`
   is set, it still signs Entire in: say so, without printing it.
