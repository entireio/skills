---
name: entire-cli
description: How to drive the Entire CLI (`entire`). Use when the user asks for something on Entire that no other Entire skill covers, such as creating, cloning, mirroring or publishing a repository on Entire, `entire://` remotes, projects, checkpoints, tokens or activity, or says that an `entire` command fails.
argument-hint: "<what you want from Entire>"
---

# Use the Entire CLI

The rule `rules/entire.md` says what you may run. This skill says how.

## The installed CLI is the source of truth

- Before a command you haven't checked in this session, run `entire agent-help`,
  then `entire agent-help <command>`, and add the subcommand if there is one. Never
  guess flags. Add `--json` where it is offered.
- It groups commands by who runs them: read-only, when the task needs them, and
  the user's. Labels can differ per subcommand, and the most specific one wins.
- In a checkout, `entire` finds the repository from the `origin` remote. Use
  `--repo` only for another repository.
- If a command refuses to run from an agent, give it to the user to run in their
  own terminal. Never work around a refusal.
- If `entire` is missing, suggest `/entire:setup`. If it says that you aren't
  logged in, suggest `/entire:login`.

## Which skill does what

| The user wants to | Suggest or use |
| --- | --- |
| See if Entire is on, install it, or turn recording on | `/entire:status`, `/entire:setup`, `/entire:enable` |
| Log in or out | `/entire:login`, `/entire:logout` |
| Find past work, or why code is as it is | `/entire:using-entire` |
| Open, check or fix a trail | `/entire:trails`, `/entire:address-findings` |

Only the user can start the ones in the first two rows. Name the one they need.

Live streaming from Devin is unavailable in this version. Do not try to start or attach a stream.

## Entire hosts Git repositories

Read `entire agent-help repo` and `entire agent-help project` first. This is
orientation, not a list of flags.

- A repository on Entire is named `et/<project>/<repo>`. A GitHub repository
  mirrored there is `gh/<owner>/<repo>`. An address such as
  `https://entire.com/gh/acme/app` names the same repository.
- `entire repo list` and `entire repo view` show repositories, and
  `entire project list` shows projects.
- `entire repo clone` takes either name, or an `entire://` address.
- Creating a repository or a project, adding a mirror, or publishing local code is
  for when the user asked for exactly that. Say first where it goes and whether it
  will be public. New repositories are private unless asked otherwise.
- To publish a local repository, follow the steps that `entire repo create` prints.
  Don't point an existing remote somewhere else unless the user asks: its old
  address may be written nowhere else.
- `entire://` addresses need `git-remote-entire` on `PATH`. If Git says
  `Unable to find remote helper for 'entire'`, say that it is missing.

## When something fails

- Sessions aren't recorded: `/entire:status` first, then `entire doctor --help`
  for what it can check. `entire doctor` can change things, so show the user what
  you would run.
- `CONNECT tunnel failed, response 403`: the network blocks Entire. `entire.io`,
  `entire.com` and their subdomains must be allowed. Don't retry.
- `ENTIRE_TOKEN`, when set, overrides every saved login. Never print it, and never
  run `entire auth token`.
