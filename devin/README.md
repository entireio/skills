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
the latest CLI, Graph and Brain, and checks the setup. Cloud sessions install a
missing CLI from the reviewed pin. Use the blueprint or run the capture installer
for the recorder until its first release is pinned.

## Install

For the preview, use a checkout containing `.devin-plugin/plugin.json`. Run
`devin plugins list` first. If your personal Entire plugin already appears,
skip the local installation. Installing both makes the command name ambiguous.
For a local installation, run these commands from the checkout root.

```bash
devin auth login
devin plugins install --local .
devin plugins info entire
```

Check that Devin lists the commands, rules and hooks. Once the manifest is on
the default branch, `devin plugins install entireio/skills` adds the plugin to
your personal plugins for cloud sessions and other devices. The installer
asks before it goes on.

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

This version leaves out streaming. The released stream plugin does not yet
support Devin. See [Trail 3819](https://entire.com/gh/entireio/-/trails/3819)
for that work. Recording a checkpoint works independently.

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

The plugin runs `entire hooks devin` at session and turn boundaries, before
`exec`, and after every tool call. That records a session only if:

- Entire is enabled in the repository
- `external_agents` is `true` in its `.entire/settings.local.json`. Git doesn't
  track that file, so run `entire enable --agent devin` once in every clone,
  including each new cloud machine's
- the capture agent `entire-agent-devin` is on `PATH`

Otherwise nothing is recorded, though Entire may add to its own log in
`.entire/logs/`. Recorded sessions go where the repository's other sessions go:
Entire pushes them with your code unless
[you turn that off](https://docs.entire.com/guides/checkpoints/keep-checkpoints-local). A
repository can also have these hooks from `entire enable`. When Claude Code hooks
are also installed, use a CLI build with the
[Devin hook routing fix](https://entire.com/gh/entireio/cli/-/trails/3719/changes/2065)
to avoid duplicate capture. CLI 0.14.1 predates this fix.

In the cloud, Devin sometimes omits the first prompt event. The new recorder
can start a turn before the first shell command so that even a commit in that
command can get a checkpoint. A missing prompt is marked as missing. Cloud hooks
provide tool activity. Final replies depend on what Devin reports. Reasoning, model and token counts are unavailable.

Cloud hooks start in `~/repos`, above the clones. If exactly one clone there has
opted in, the plugin records the session in it, also with CLI 0.14.1. If several
have, the CLI decides: 0.14.1 records nothing, and later versions send each event
to all of them. Shared prompts and tool output then appear in the checkpoints of
every one where Devin commits. Keep one enabled repository in each Cloud workspace.
`ENTIRE_DEVIN_CLOUD_REPO` can name the clone's directory instead, but Devin did not
pass a variable from the blueprint's `$ENVRC` to hooks when we tried. A name that is
not an opted-in clone records nothing. The plugin uses `/usr/bin/python3` for this.
None of this removes information about other repositories from messages.
Do not use the older recorder at d1ba5b0 in Cloud. It can retain the sender's
identity in checkpoint data.

The hooks print nothing and never block Devin. They skip folders in
`PATH` that are inside the repository, and do nothing if `PATH` has a relative
entry, so that a repository can't supply its own `entire`. If your home folder is
the repository, they skip nothing.

Scoped Cloud capture and Brain reminders locate their scripts through
`PLUGIN_ROOT`. If it is unset, they use `CLAUDE_PLUGIN_ROOT` for compatibility.
An empty, relative or missing path skips the script without blocking Devin.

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

## Keep Intent when adding attribution

Include any required co-author in the original commit. If you need to add
one later, keep the current commit message and substitute the co-author’s
name and email in this command.

```sh
git commit --amend --no-edit --trailer 'Co-authored-by: Name <email>'
```

Replacing the message with `--amend -m` can drop the original
`Entire-Checkpoint` trailer and leave Intent blank.

## What has been checked

Devin CLI 3000.18.13 has run real sessions on Linux and macOS. Capture checks
used development builds of the Entire CLI and recorder. The setup script installs the latest CLI release. Until the recorder has a release, it builds a review commit.
Recheck the released binaries and default-branch installation before rollout.

| Part | State |
| --- | --- |
| Installing from a local folder | This build includes 13 shared skills and seven Devin commands, two rules and seven hooks. The earlier 21-skill preview included the pending stream command. |
| When Devin chooses to load `rules/commands.md` | Unproven. Devin lists it as one it decides about: [rules docs](https://docs.devin.ai/cli/extensibility/rules) |
| Every `entire` command and flag in the skills and the rule exists | Checked against `--help` |
| Installing from GitHub | Check that the default branch contains the Devin manifest before testing a fresh installation. |
| Devin commands | The interactive Mac CLI loaded the status command. A fresh conversation used `/entire:explain` with a file and line to recover the reason for a test from a previous conversation. |
| Signing in to the MCP server from Devin | Unproven past the sign-in link: [MCP docs](https://docs.devin.ai/cli/extensibility/mcp/configuration) |
| The MCP entry above | Devin CLI lists it with the five tools off, and can switch it off and on. A refused call to one of them: unproven |
| Plugin paths for Brain and scoped Cloud capture | Hook tests cover `PLUGIN_ROOT` and the `CLAUDE_PLUGIN_ROOT` fallback. A live Brain session used `CLAUDE_PLUGIN_ROOT`. |
| Session capture | A live Mac CLI session and its resume made two commits. Both checkpoints were pushed to a private Entire repository and read back from a fresh clone. Each contained its own prompt once. |
| Brain reminders | Checked with Brain 0.7.0 and events written from the [hook docs](https://docs.devin.ai/cli/extensibility/hooks/lifecycle-hooks). In real sessions, a memory reached Devin right after it read the file. In one task, making charges retry, Devin warned about double charges in 3 of 3 runs with the reminder and in 0 of 3 without it. It made the edit each time: a reminder prevents nothing. Unproven: how Devin reports a failed command |
| Graph's first-prompt context | Checked with Graph 0.6.0 and an event in the format Devin CLI sends. Unproven in Devin |
| Devin Cloud | The personal upload ran above one enabled Linux clone without repository-level Devin hooks. A private hosted checkpoint contained the prompt once. A follow-up run with CLI `f2da2313` and recorder `092a564` kept identical prompt bytes before and after a message-only amend. Cloud supplied hook events only, so Entire marked the transcript incomplete. |
| Cloud tool capture | A separate Cloud run using CLI `f2da2313` saved the prompt, 18 tool calls and results, and both Devin messages. The transcript fetched after an explicit checkpoint push matched the local copy byte for byte. |
| Installing the tools when a cloud session starts | Checked with simulated events. Unproven in Devin |
| Missing first prompt in Cloud | Simulated events and real Git commits verified capture when Devin omitted the prompt event. |
| Devin Desktop | On macOS, opening the trusted demo folder and choosing **Devin: Log in** in the editor worked. The personal plugin handled status and two local commits without repository-level Devin hooks. Reopening the saved conversation kept the session ID. Each checkpoint had its own prompt in Intent. A keyring warning left sign-in persistence unverified. |
