// Checks the Devin plugin files. Needs only Node: node --test tests/devin-plugin.test.mjs
import assert from 'node:assert/strict';
import { existsSync, readFileSync, readdirSync, statSync } from 'node:fs';
import path from 'node:path';
import { test } from 'node:test';
import { fileURLToPath } from 'node:url';

const root = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
const read = (file) => readFileSync(path.join(root, file), 'utf8');
const json = (file) => JSON.parse(read(file));

const manifest = json('.devin-plugin/plugin.json');
const servers = json('devin/mcp.json').mcpServers;

// Fields listed on https://docs.devin.ai/cli/extensibility/plugins/overview
const MANIFEST_FIELDS = [
  'name', 'version', 'description', 'author', 'homepage', 'repository', 'license', 'keywords', 'logo',
  'platforms', 'skills', 'rules', 'mcpServers', 'hooks', 'requiredPlugins', 'optionalPlugins', 'forbiddenPlugins',
];
// Fields listed on https://docs.devin.ai/product-guides/plugin-mcp-setups
const SERVER_FIELDS = [
  'url', 'transport', 'headers', 'oauthClientId', 'oauthScopes', 'oauthResource', 'tokenScope',
  'executionLocation', 'headerScript', 'disabled', 'disabledTools', 'description',
];
// Tools the server marks destructive: https://docs.entire.com/guides/mcp/reference
const DESTRUCTIVE_TOOLS = ['api_write', 'change_approve', 'change_merge'];

test('the manifest uses only documented fields and a valid name', () => {
  assert.deepEqual(Object.keys(manifest).filter((key) => !MANIFEST_FIELDS.includes(key)), []);
  assert.match(manifest.name, /^[a-z0-9]+([-.][a-z0-9]+)*$/);
});

test('every path in the manifest exists inside the plugin', () => {
  for (const entry of [manifest.skills, ...manifest.rules, ...manifest.mcpServers.paths]) {
    assert.ok(!path.isAbsolute(entry) && !entry.split('/').includes('..'), `${entry} leaves the plugin`);
    assert.ok(existsSync(path.join(root, entry)), `${entry} does not exist`);
  }
});

test('the version and name match the other agents', () => {
  for (const file of ['.claude-plugin/plugin.json', '.codex-plugin/plugin.json', '.cursor-plugin/plugin.json', 'gemini-extension.json']) {
    assert.equal(json(file).version, manifest.version, file);
    assert.equal(json(file).name, manifest.name, file);
  }
});

test('MCP servers use only documented fields and carry no credential', () => {
  for (const [name, server] of Object.entries(servers)) {
    assert.deepEqual(Object.keys(server).filter((key) => !SERVER_FIELDS.includes(key)), [], name);
    assert.equal(server.headers, undefined, name);
  }
});

test('MCP tools that approve, merge or write to any API start switched off', () => {
  for (const [name, server] of Object.entries(servers)) {
    assert.deepEqual([...server.disabledTools].sort(), DESTRUCTIVE_TOOLS, name);
  }
});

test('only the default MCP server starts on, and its address needs no setting', () => {
  // Devin CLI 3000.18.13 does not expand ${NAME:-default} in a server URL.
  assert.deepEqual(Object.keys(servers).filter((name) => !servers[name].disabled), ['entire']);
  assert.equal(servers.entire.url, 'https://mcp.entire.com/mcp');
  assert.equal(servers['entire-pinned'].url, 'https://${ENTIRE_MCP_REGION}.mcp.entire.com/mcp');
});

test('the rule is always on, short, and names skills that exist', () => {
  const rule = read(manifest.rules[0]);
  assert.match(rule, /^---\ntrigger: always_on\ndescription: .+\n---\n/);
  assert.ok(Buffer.byteLength(rule) < 5000, `the rule is ${Buffer.byteLength(rule)} bytes, and every session pays for it`);
  const named = [...rule.matchAll(/`\/entire:([a-z-]+)`/g)].map((match) => match[1]);
  assert.ok(named.length > 0);
  for (const skill of named) assert.ok(existsSync(path.join(root, 'skills', skill, 'SKILL.md')), skill);
});

test('every skill has the front matter Devin reads', () => {
  const skills = readdirSync(path.join(root, 'skills')).filter((name) => statSync(path.join(root, 'skills', name)).isDirectory());
  assert.ok(skills.length > 0);
  for (const skill of skills) {
    const front = read(`skills/${skill}/SKILL.md`).match(/^---\n([\s\S]*?)\n---\n/)?.[1] ?? '';
    assert.match(front, new RegExp(`^name: ${skill}$`, 'm'), skill);
    assert.match(front, /^description: *\S/m, skill);
  }
});
