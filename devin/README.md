# Entire for Devin (preview)

The Devin plugin adds five things:

- the skills in [`skills/`](../skills), as `/entire:search`, `/entire:explain` and so on
- two rules: [`rules/entire.md`](../rules/entire.md) is always on, and says when to
  use Entire and which actions need your go-ahead.
  [`rules/commands.md`](../rules/commands.md) lists which command answers which
  question, and Devin loads it when it is relevant
- Entire's MCP server, declared in [`mcp.json`](mcp.json)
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
devin mcp login entire
```

The install asks before it goes on. It also adds the plugin to your personal
plugins, so your cloud sessions and other devices get it. For this machine only,
clone this repository and run `devin plugins install --local <folder>`.

In the web app, add the plugin in Customize and connect the `entire` server
under MCPs. Each person signs in with their own Entire account, and Devin then
has all of that person's access to Entire. Use an account that reaches only what
Devin needs.

An install follows this repository's default branch. To stay on a version you
have reviewed, [pin the plugin](https://docs.devin.ai/product-guides/plugins#pinning-a-plugin)
to a full commit in your organization's manifest:

```json
{ "requiredPlugins": [{ "source": "github", "repo": "entireio/skills", "sha": "<40-character commit>" }] }
```

## Tools that start switched off

`change_approve`, `change_merge`, `change_update`, `trail_add_change` and
`api_write` are listed in `disabledTools`, so Devin can't see them. The first
three approve, merge or retarget a change, and `trail_add_change` can open one
that a repository merges by itself. The rule tells Devin to do these things only
when you ask.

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

The hooks print nothing and never block Devin. If `PATH` has a relative entry,
they do nothing, so that a repository can't supply its own `entire`.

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
silent if `PATH` has a relative entry, and doesn't run an `entire` that is inside
the repository.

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

## Use one region

`entire` reaches every region. To keep traffic in one region, turn off `entire`,
turn on `entire-pinned`, and enter the region as `ENTIRE_MCP_REGION` when you
connect it. Enter only `us`, `eu`, `uk`, `in`, `sg`, `au` or `br`: the value
becomes part of the server's address.

If your Devin surface doesn't let you switch a plugin's server, turn `entire`
off and add `https://<region>.mcp.entire.com/mcp` as your own MCP server. Switch
off the same five tools there.

## What has been checked

Checked with Devin CLI 3000.18.13 and Entire CLI 0.14.1 on Linux. The plugin was
installed there from a local folder with a real login, and one short session has
run with it, using an unreleased Entire CLI and capture agent.

| Part | State |
| --- | --- |
| Installing from a local folder | Checked: Devin lists the 13 skills, both rules, the hooks and the MCP servers. The always-on rule is in the session's context |
| When Devin chooses to load `rules/commands.md` | Unproven. Devin lists it as one it decides about: [rules docs](https://docs.devin.ai/cli/extensibility/rules) |
| Every `entire` command and flag in the skills and the rule exists | Checked against `--help` |
| Installing from GitHub, and the `/entire:` names | Unproven: [plugin docs](https://docs.devin.ai/cli/extensibility/plugins/overview) |
| Signing in to the MCP server from Devin | Unproven past the sign-in link: [MCP docs](https://docs.devin.ai/cli/extensibility/mcp/configuration) |
| The five tools and `entire-pinned` start switched off | Checked: `devin mcp list` shows them as off |
| Switching a plugin's servers or tools on and off yourself | Unproven: [plugin MCP docs](https://docs.devin.ai/product-guides/plugin-mcp-setups) |
| `ENTIRE_MCP_REGION` in an installed plugin | Unproven: [plugin MCP docs](https://docs.devin.ai/product-guides/plugin-mcp-setups) |
| Finding the plugin's files from a hook, for Brain and Graph | Checked for Brain in one real session: Devin CLI sets `CLAUDE_PLUGIN_ROOT` for plugin hooks, as its [changelog](https://docs.devin.ai/cli/changelog/stable) says |
| Session capture | Checked in one real session that was killed, resumed, and committed by Devin. The checkpoint has both prompts and all tool calls that ran, but not the model's name. With Entire CLI 0.14.1, checked only with made-up events |
| Brain reminders | Checked with Brain 0.7.0 and events written from the [hook docs](https://docs.devin.ai/cli/extensibility/hooks/lifecycle-hooks). In one real session, a memory reached Devin right after it read the file. Unproven: how Devin reports a failed command |
| Graph's first-prompt context | Checked with Graph 0.6.0 and an event in the format Devin CLI sends. Unproven in Devin |
| Devin Desktop and cloud sessions | Unproven: [plugins guide](https://docs.devin.ai/product-guides/plugins) |
