# Entire for Devin (preview)

The Devin plugin adds five things:

- the skills in [`skills/`](../skills), as `/entire:search`, `/entire:explain` and so on
- two rules: [`rules/entire.md`](../rules/entire.md) is always on, and says when to
  use Entire and which actions need your go-ahead.
  [`rules/commands.md`](../rules/commands.md) lists which command answers which
  question, and Devin loads it when it is relevant
- commands for the Entire CLI, for Devin only, in [`skills/`](skills)
- capture of Devin sessions, once you turn it on
- reminders from Entire Brain, if you use it

The last two run through [`hooks/hooks.json`](hooks/hooks.json).

The manifest is [`.devin-plugin/plugin.json`](../.devin-plugin/plugin.json).
Most skills run the [Entire CLI](https://docs.entire.com/installation), so
install version 0.14.1 or later on the machine Devin works on. Older versions
can't turn auto-merge off when Devin creates a trail. [`setup/`](setup) installs
the CLI, Graph and Brain, and checks the setup.

## Install

```bash
devin auth login
devin plugins install entireio/skills
```

The install asks before it goes on. It also adds the plugin to your personal
plugins, so your cloud sessions and other devices get it. For this machine only,
clone this repository and run `devin plugins install --local <folder>`.

In the web app, add the plugin in Customize.

An install follows this repository's default branch. To stay on a version you
have reviewed, [pin the plugin](https://docs.devin.ai/product-guides/plugins#pinning-a-plugin)
to a full commit in your organization's manifest:

```json
{ "requiredPlugins": [{ "source": "github", "repo": "entireio/skills", "sha": "<40-character commit>" }] }
```

## Commands

| Command | What it does |
| --- | --- |
| `/entire:status` | Shows whether this clone records Devin, and the login |
| `/entire:setup` | Installs the Entire CLI and the Devin recorder, after you agree |
| `/entire:login` | Logs in with a code that you approve in your browser |
| `/entire:logout` | Logs out on all your machines, after you confirm |
| `/entire:enable` | Records Devin sessions in this repository |
| `/entire:stream` | Shows a Devin CLI session live on Entire |
| `/entire:help` | Lists these and the CLI's own commands |
| `/entire:entire-cli <request>` | Anything else Entire can do, in your own words |

Only you can start the first seven. Devin can use the last one by itself, and it
knows how to work with repositories that Entire hosts.

## Log in

Run `/entire:login` in Devin. It shows a link and a code, and you approve in your
browser. Devin never starts a login by itself. On a machine without a keyring it
asks before it keeps the login in a file. For cloud sessions, use a service
account instead, as [`setup/`](setup) describes.

## Live streaming

Run `/entire:stream` in Devin CLI to show the session live on Entire. Streaming
can't attach to a running session, so the skill gives you one command that
reopens it with streaming on. What was said before isn't sent. Anyone with write
access to the repository on Entire can watch.

This needs an Entire stream plugin that knows Devin, which has no release yet.
Until then the skill says so. Devin Desktop and cloud sessions can't be streamed.

## Entire's MCP server

You don't need it where Devin can run the `entire` command: the skills use that.
The plugin leaves the server out, because Devin waits when it calls a server
that nobody has signed in to. If you see `Waiting for auth for entire`, press Esc.

To add it to the Devin CLI, put this entry in `~/.config/devin/mcp_config.json`:

```json
{
  "mcpServers": {
    "entire": {
      "url": "https://mcp.entire.com/mcp",
      "disabledTools": ["api_write", "change_approve", "change_merge", "change_update", "trail_add_change"]
    }
  }
}
```

Then sign in:

```bash
devin mcp login entire
```

Don't use `devin mcp add` for this server: it leaves the five tools above on. To
stop using the server, run `devin mcp disable -s user entire`. A sign-in can
expire, which we haven't tested. If the message above comes back, press Esc, run
`devin mcp logout entire` and sign in again.

`https://mcp.entire.com/mcp` reaches every region. To keep traffic in one, use
`https://<region>.mcp.entire.com/mcp`, with `us`, `eu`, `uk`, `in`, `sg`, `au`
or `br`.

In the web app, you can add the same address as your own server. We haven't checked
whether the five tools can be switched off there. If they can't, Devin sees them.

Each person signs in with their own Entire account, and Devin then has all of
that person's access to Entire. Use an account that reaches only what Devin needs.

## What Devin may approve and merge

The rule tells Devin to approve, merge or retarget a change only when you ask.
That is why `change_approve`, `change_merge`, `change_update`, `trail_add_change`
and `api_write` are in the list above. `trail_add_change` can open a change that a
repository merges by itself.

Neither is a lock, because the `entire` CLI can do the same with the same login.
Give the `writer` role only to an account that you would trust to change the
default branch. Also block direct pushes and require a review.

## Session capture

The plugin runs `entire hooks devin` when a session starts or ends, before and
after each turn, and after every tool call. That records a session only if:

- Entire is enabled in the repository
- `external_agents` is `true` in its `.entire/settings.local.json`. Git doesn't
  track that file, so run `entire enable --agent devin` once in every clone,
  including each new cloud machine's
- the capture agent `entire-agent-devin` is on `PATH`. It has no release yet

Otherwise nothing is recorded, though Entire may add to its own log in
`.entire/logs/`. Recorded sessions go where the repository's other sessions go:
Entire pushes them with your code unless
[you turn that off](https://docs.entire.com/guides/checkpoints/keep-checkpoints-local). A
repository can also have these hooks from `entire enable`. Having both records a
prompt once.

The hooks print nothing and never block Devin. They skip folders in
`PATH` that are inside the repository, and do nothing if `PATH` has a relative
entry, so that a repository can't supply its own `entire`. If your home folder is
the repository, they skip nothing.

## Brain reminders

If Brain is installed and has memories for the repository, Devin sees the ones
that match:

- a file, after it reads, edits or writes it
- a failure, after a command fails

Only files in the Git repository Devin works in count, not files in submodules,
other folders or other repositories. Files changed with `apply_patch` add nothing
yet. Each memory appears once per session, marked as unverified history.

The hook shows what Brain already has. It doesn't build or refresh Brain, use the
network, or call a model. Brain does note on disk which memories it showed. The
hook never blocks Devin: if Brain is missing, too old or broken, Devin sees
nothing. If Brain once takes more than 3 seconds, reminders stay off for the rest
of that session. The hook works on Linux and macOS and needs `python3`. It stays
silent if `PATH` has a relative entry, and doesn't run an `entire` or a `python3`
that is inside the repository.

Set `ENTIRE_BRAIN_REMINDERS=off` to turn the reminders off.

## Graph context

[Entire Graph](https://github.com/entireio/entire-graph) has its own plugin, which
can add matching code to your first prompt. To use it, install that plugin next
to this one, and set `ENTIRE_GRAPH_PROMPT_CONTEXT=1` where Devin runs:

```bash
devin plugins install entireio/entire-graph
```

Pin it the same way as this plugin. It is off until you set the variable. Its
other two switches, for edits and searches, need a version newer than 0.6.0,
which only knows another agent's tool names.

## What has been checked

Checked with Devin CLI 3000.18.13 and Entire CLI 0.14.1 on Linux. The plugin was
installed there from a local folder with a real login, and a few short sessions
have run with it, using an unreleased Entire CLI and capture agent.

| Part | State |
| --- | --- |
| Installing from a local folder | Checked: Devin listed the 13 shared skills, both rules and the hooks. The always-on rule is in the session's context |
| When Devin chooses to load `rules/commands.md` | Unproven. Devin lists it as one it decides about: [rules docs](https://docs.devin.ai/cli/extensibility/rules) |
| Every `entire` command and flag in the skills and the rule exists | Checked against `--help` |
| Installing from GitHub, and the `/entire:` names | Unproven: [plugin docs](https://docs.devin.ai/cli/extensibility/plugins/overview) |
| Signing in to the MCP server from Devin | Unproven past the sign-in link: [MCP docs](https://docs.devin.ai/cli/extensibility/mcp/configuration) |
| The MCP entry above | Devin CLI lists it with the five tools off, and can switch it off and on. A refused call to one of them: unproven |
| Finding the plugin's files from a hook, for Brain and Graph | Checked for Brain in one real session: Devin CLI sets `CLAUDE_PLUGIN_ROOT` for plugin hooks, as its [changelog](https://docs.devin.ai/cli/changelog/stable) says |
| Session capture | Checked in one real session that was killed, resumed, and committed by Devin. The checkpoint has both prompts and all tool calls that ran. If Devin commits in the very first tool call of a session, that checkpoint lacks the model's name. With Entire CLI 0.14.1, checked only with made-up events |
| Brain reminders | Checked with Brain 0.7.0 and events written from the [hook docs](https://docs.devin.ai/cli/extensibility/hooks/lifecycle-hooks). In real sessions, a memory reached Devin right after it read the file. In one task, making charges retry, Devin warned about double charges in 3 of 3 runs with the reminder and in 0 of 3 without it. It made the edit each time: a reminder prevents nothing. Unproven: how Devin reports a failed command |
| Graph's first-prompt context | Checked with Graph 0.6.0 and an event in the format Devin CLI sends. Unproven in Devin |
| Devin Desktop and cloud sessions | Unproven: [plugins guide](https://docs.devin.ai/product-guides/plugins) |
