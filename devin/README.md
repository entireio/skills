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

The plugin runs `entire hooks devin` at session and turn boundaries, before
`exec`, and after every tool call. That records a session only if:

- Entire is enabled in the repository
- `external_agents` is `true` in its `.entire/settings.local.json`. Git doesn't
  track that file, so run `entire enable --agent devin` once in every clone,
  including each new cloud machine's
- the capture agent `entire-agent-devin` is on `PATH`. It has no release yet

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

When a cloud hook runs from `~/repos` without identifying a repository,
the CLI sends it to each eligible clone that opted in. Shared prompts and tool
output can be stored in those clones and appear in checkpoints in every one
where Devin commits. Keep one enabled repository in each Cloud workspace. To restrict hooks that
start above the repositories, set `ENTIRE_DEVIN_CLOUD_REPO` to one clone's
directory name before the session starts. A missing directory, path containing a
slash, symlink or clone without local opt-in receives nothing. The plugin uses
`/usr/bin/python3` for this path. This also allows CLI 0.14.1 to handle
parent-directory events with the updated adapter.
The selector cannot remove information about other repositories from messages.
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

A live Devin run added attribution by replacing its own commit message. The
replacement dropped the original `Entire-Checkpoint` trailer. The transcript
still contained the prompt, but the replacement checkpoint showed no Intent.
Add attribution when making the commit. For an authorized trailer-only amend,
keep the current message with `--no-edit` and add the trailer with `--trailer`.
In a Git replay this preserved the original checkpoint and the single prompt.
The plugin gives Devin this guidance. Git can still accept a replacement
message that omits the trailer.

## What has been checked

Devin CLI 3000.18.13 has run real sessions on Linux and macOS. Capture checks
used development builds of the Entire CLI and recorder. The setup script pins
older versions. A clean install using the final release versions still needs
end-to-end verification.

| Part | State |
| --- | --- |
| Installing from a local folder | Devin CLI loaded all 21 skills, two rules and seven hooks. The personal ZIP installation also showed all three counts in Devin Cloud. |
| When Devin chooses to load `rules/commands.md` | Unproven. Devin lists it as one it decides about: [rules docs](https://docs.devin.ai/cli/extensibility/rules) |
| Every `entire` command and flag in the skills and the rule exists | Checked against `--help` |
| Installing from GitHub | Check that the default branch contains the Devin manifest before testing a fresh installation. |
| Devin commands | On macOS, interactive `/entire:status` and `devin -p '/entire:status'` both reported the correct account and recording status in Devin CLI 3000.18.13. Earlier checks exercised setup, help, the login prompt and the logout confirmation. |
| Signing in to the MCP server from Devin | Unproven past the sign-in link: [MCP docs](https://docs.devin.ai/cli/extensibility/mcp/configuration) |
| The MCP entry above | Devin CLI lists it with the five tools off, and can switch it off and on. A refused call to one of them: unproven |
| Plugin paths for Brain and scoped Cloud capture | Hook tests cover `PLUGIN_ROOT` and the `CLAUDE_PLUGIN_ROOT` fallback. A live Brain session used `CLAUDE_PLUGIN_ROOT`. |
| Session capture | A live Mac CLI session and its resume made two commits. Both checkpoints were pushed to a private Entire repository and read back from a fresh clone. Each contained its own prompt once. |
| Brain reminders | Checked with Brain 0.7.0 and events written from the [hook docs](https://docs.devin.ai/cli/extensibility/hooks/lifecycle-hooks). In real sessions, a memory reached Devin right after it read the file. In one task, making charges retry, Devin warned about double charges in 3 of 3 runs with the reminder and in 0 of 3 without it. It made the edit each time: a reminder prevents nothing. Unproven: how Devin reports a failed command |
| Graph's first-prompt context | Checked with Graph 0.6.0 and an event in the format Devin CLI sends. Unproven in Devin |
| Devin Cloud | A fresh Linux session used the personal plugin with one enabled clone and no repository-level Devin hooks. With Entire CLI `4024382` and recorder `7de3021`, Devin committed the 61-minute test. All four tests passed in a fresh clone. The hosted checkpoint contained the prompt once. Only hook data was available, so Entire marked the transcript incomplete as expected. |
| Missing first prompt in Cloud | Simulated events and real Git commits verified capture when Devin omitted the prompt event. |
| Devin Desktop | Sign-in failed with `command 'devin.login' not found`. Capture, resume and checkpoint inspection remain unverified on Desktop. |
