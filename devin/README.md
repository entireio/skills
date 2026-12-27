# Entire for Devin (preview)

The Devin plugin adds three things:

- the skills in [`skills/`](../skills), as `/entire:search`, `/entire:explain` and so on
- one always-on rule, [`rules/entire.md`](rules/entire.md), that says when to use
  Entire and which actions need your go-ahead
- Entire's MCP server, declared in [`mcp.json`](mcp.json)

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
To enforce it, limit that account's role, block direct pushes, and require a
human review that the author can't give.

## Use one region

`entire` reaches every region. To keep traffic in one region, turn off `entire`,
turn on `entire-pinned`, and enter the region as `ENTIRE_MCP_REGION` when you
connect it. Enter only `us`, `eu`, `uk`, `in`, `sg`, `au` or `br`: the value
becomes part of the server's address.

If your Devin surface doesn't let you switch a plugin's server, turn `entire`
off and add `https://<region>.mcp.entire.com/mcp` as your own MCP server. Switch
off the same five tools there.

## What has been checked

Checked with Devin CLI 3000.18.13 and Entire CLI 0.14.1 on Linux, without a
Devin account.

| Part | State |
| --- | --- |
| Devin reads the 12 skills, the rule and the MCP file | Checked as project files, not as an installed plugin |
| Every `entire` command and flag in the skills and the rule exists | Checked against `--help` |
| Installing the plugin and the `/entire:` names | Unproven: [plugin docs](https://docs.devin.ai/cli/extensibility/plugins/overview) |
| Signing in to the MCP server from Devin | Unproven past the sign-in link: [MCP docs](https://docs.devin.ai/cli/extensibility/mcp/configuration) |
| Switching a plugin's servers or tools on and off | Unproven: [plugin MCP docs](https://docs.devin.ai/product-guides/plugin-mcp-setups) |
| `ENTIRE_MCP_REGION` in an installed plugin | Unproven: [plugin MCP docs](https://docs.devin.ai/product-guides/plugin-mcp-setups) |
| Devin Desktop and cloud sessions | Unproven: [plugins guide](https://docs.devin.ai/product-guides/plugins) |

The plugin has no hooks yet, so it does not record Devin sessions.
