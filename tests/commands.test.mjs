// Checks that every `entire` command and flag named in the skills and the Devin
// files exists in the installed CLI. Needs `entire` with the Graph and Brain
// plugins, and `entire devin`. `devin/setup/setup.sh install` installs all four.
// Run: node --test tests/commands.test.mjs
import assert from 'node:assert/strict';
import { execFile } from 'node:child_process';
import { readFileSync, readdirSync } from 'node:fs';
import path from 'node:path';
import { test } from 'node:test';
import { fileURLToPath } from 'node:url';
import { promisify } from 'node:util';

const root = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');

// Official plugins that may be missing here. Only their bare name is allowed, since
// nothing checks their subcommands and flags.
const PLUGINS_NOT_CHECKED = ['investigate', 'run', 'stream'];
// The stream plugin knows these once its Devin support is released. Remove them then.
const NOT_RELEASED = ['stream devin -- --resume VALUE', 'stream list', 'stream attach'];

const cache = new Map();
function help(command) {
  const key = command.join(' ');
  if (!cache.has(key)) {
    cache.set(key, new Promise((resolve, reject) => {
      execFile('entire', [...command, '--help'], (error, stdout, stderr) => {
        if (error?.code === 'ENOENT') reject(new Error('the `entire` command is not installed'));
        else resolve(`${stdout}${stderr}`);
      });
    }));
  }
  return cache.get(key);
}

// A command exists if its help prints a usage line for it. An unknown one prints
// its parent's help or an error.
async function exists(command) {
  const usage = `entire ${command.join(' ')}`;
  return (await help(command)).split('\n').some((line) => {
    const text = line.trim().replace(/^entire-/, 'entire ');
    return text === usage || text.startsWith(`${usage} `);
  });
}

function markdownFiles(dir) {
  return readdirSync(path.join(root, dir), { recursive: true })
    .filter((file) => file.endsWith('.md'))
    .map((file) => path.join(dir, file));
}

// Commands in code spans and in fenced code lines, with quoted values removed.
function commandsIn(markdown) {
  const code = [];
  const prose = markdown.replace(/^( *)(`{3,}).*\n([\s\S]*?)^ *\2 *$/gm, (_, _indent, _fence, body) => {
    code.push(...body.replace(/\\\n/g, ' ').split('\n'));
    return '';
  });
  for (const span of prose.matchAll(/`([^`]+)`/g)) code.push(span[1].replace(/\s+/g, ' '));
  const commands = [];
  for (const line of code) {
    const bare = line.replace(/"[^"]*"|'[^']*'/g, 'VALUE').replace(/(^|\s)#.*$/, '');
    for (const part of bare.split(/&&|\|\||[;|)]|\$\(/)) {
      const match = part.trim().match(/^(?:\$ )?(?:[A-Z_]+=\S+ )*entire ((?:[a-z]|--).*)$/);
      if (match) commands.push(match[1].trim());
    }
  }
  return commands;
}

async function problem(text) {
  if ([...PLUGINS_NOT_CHECKED, ...NOT_RELEASED].includes(text)) return null;
  // Setup leaves Stream optional. The skill probes for it before suggesting installation.
  if (text === 'stream --help' && (await help(['stream'])).includes('the entire-stream plugin is not installed')) {
    return null;
  }
  const words = text.split(/\s+/);
  const command = [];
  for (const word of words) {
    if (!/^[a-z][a-z-]*$/.test(word) || !(await exists([...command, word]))) break;
    command.push(word);
  }
  const next = words[command.length] ?? '';
  const helpText = await help(command);
  const takesSubcommand = /^ *entire.*(\[command\]|<command>)/m.test(helpText);
  if (takesSubcommand && /^[a-z][a-z-]*$/.test(next)) {
    return `no such command: entire ${[...command, next].join(' ')}`;
  }
  for (const flag of text.match(/(?<=\s|^)(--[a-z][a-z-]*|-[a-zA-Z](?=\s|$))/g) ?? []) {
    if (!new RegExp(`(^|[^\\w-])${flag}(?![\\w-])`).test(helpText)) {
      return `entire ${command.join(' ')} has no ${flag}`;
    }
  }
  return null;
}

test('the checker itself rejects a command and a flag that do not exist', async () => {
  assert.equal(await problem('search VALUE --json'), null);
  assert.match(await problem('trail nonsense 4'), /no such command: entire trail nonsense/);
  assert.match(await problem('nonsense'), /no such command/);
  assert.match(await problem('brain nonsense'), /no such command/);
  assert.equal(await problem('run'), null);
  assert.ok(await problem('run nonsense'));
  assert.equal(await problem('stream --help'), null);
  assert.ok(await problem('stream --nonsense'));
  assert.match(await problem('graph nonsense'), /no such command/);
  assert.match(await problem('search VALUE --nonsense'), /has no --nonsense/);
  assert.match(await problem('search VALUE -Z'), /has no -Z/);
});

// Devin once passed '' for a selector that the skill called empty, and the CLI refuses that.
test('skills say to leave an unused trail selector out, because the CLI refuses an empty one', async () => {
  // Without a login, so that this can never reach Entire.
  const { ENTIRE_TOKEN, ...env } = process.env;
  Object.assign(env, { ENTIRE_TOKEN_STORE: 'file', ENTIRE_TOKEN_STORE_PATH: path.join(root, 'no-such-login.json') });
  const refused = await promisify(execFile)('entire', ['trail', 'finding', 'resolve', '', 'finding-1', '-m', 'x'], { env })
    .then(() => '', (error) => error.stderr);
  assert.match(refused, /selector cannot be empty/);
  for (const skill of ['trails', 'address-findings']) {
    const text = readFileSync(path.join(root, 'skills', skill, 'SKILL.md'), 'utf8');
    assert.match(text, /\| Nothing \| leave `<sel>` out, without `''` in its place/, skill);
  }
});

test('the checker finds commands in code spans and in fenced code', () => {
  const markdown = 'Run `entire search "a b" --json` or `entire\ncheckpoint list`.\n\n```bash\ncd "<repo>" && X=0 entire version\n'
    + '$ entire status\nid=$(entire session current)\nentire recap \\\n  --week\n```\n';
  assert.deepEqual(commandsIn(markdown).map((text) => text.replace(/\s+/g, ' ')).sort(), [
    'checkpoint list', 'recap --week', 'search VALUE --json', 'session current', 'status', 'version',
  ]);
});

for (const file of [...markdownFiles('skills'), ...markdownFiles('devin'), ...markdownFiles('rules')]) {
  test(`${file} names only real commands and flags`, async () => {
    const commands = [...new Set(commandsIn(readFileSync(path.join(root, file), 'utf8')))];
    const problems = (await Promise.all(commands.map(problem))).filter(Boolean);
    assert.deepEqual(problems, []);
  });
}

test('the flags that keep auto-merge off exist', async () => {
  for (const command of ['trail create --no-auto-merge', 'trail link --no-auto-merge', 'trail auto-merge --off']) {
    assert.equal(await problem(command), null);
  }
});

// The rule sends Devin to findings because of this refusal. Devin sets AI_AGENT.
test('the CLI refuses trail comments from an agent', async () => {
  await assert.rejects(
    promisify(execFile)('entire', ['trail', 'comment', 'add', '-m', 'x'], { cwd: root, env: { ...process.env, AI_AGENT: 'devin_0_agent' } }),
    /trail comments are for people/,
  );
});

test('remember is never shown without --path, which would start another agent', () => {
  const commands = [...markdownFiles('skills'), ...markdownFiles('devin'), ...markdownFiles('rules')]
    .flatMap((file) => commandsIn(readFileSync(path.join(root, file), 'utf8')))
    .filter((command) => command.startsWith('brain remember'));
  assert.ok(commands.length > 1);
  for (const command of commands) assert.match(command, / --path /);
});

// Text, names and ids can come from someone else, and unquoted or in double quotes
// the shell runs commands hidden in them. These placeholders stand for numbers,
// fixed words, or a selector that the skill explains.
const SAFE_UNQUOTED = ['sel', 'n', 'N', 'start', 'end', 'high|medium|low', 'agent', 'command', 'category.subcategory.type'];

function unquotedPlaceholders(markdown) {
  const lines = [
    ...[...markdown.matchAll(/^ *```.*\n([\s\S]*?)^ *```/gm)].flatMap((block) => block[1].split('\n')),
    ...[...markdown.matchAll(/`([^`\n]+)`/g)].map((span) => span[1]),
  ].filter((line) => /^\s*(\$ )?([A-Z_]+=\S+ )*(cat|cd|entire|git|grep|jq) /.test(line));
  return lines.filter((line) => [...line.replace(/'[^']*'/g, '').matchAll(/<([^<>]+)>/g)]
    .some(([, name]) => !SAFE_UNQUOTED.includes(name)));
}

test('commands put every placeholder for text, a name or an id in single quotes', () => {
  assert.deepEqual(unquotedPlaceholders('```bash\nentire trail finding reply 4 -m "<answer>"\ngit diff <base>..HEAD\n'
    + "git diff '<base>..HEAD'\nentire trail show <sel>\n```\nRun `git log -- <file>`.\n"),
  ['entire trail finding reply 4 -m "<answer>"', 'git diff <base>..HEAD', 'git log -- <file>']);
  // Not devin/setup: a person types those commands, with their own repository's name.
  for (const file of ['README.md', 'devin/README.md', ...markdownFiles('skills'), ...markdownFiles('devin/skills'), ...markdownFiles('rules')]) {
    assert.deepEqual(unquotedPlaceholders(readFileSync(path.join(root, file), 'utf8')), [], file);
  }
});

test('the selector tables quote every selector built from a link', () => {
  for (const skill of ['trails', 'address-findings']) {
    const rows = readFileSync(path.join(root, 'skills', skill, 'SKILL.md'), 'utf8').split('\n')
      .filter((line) => line.startsWith('| `…'));
    assert.ok(rows.length > 2, skill);
    for (const row of rows) assert.match(row, /\| `'[^`']+'` \|$/, skill);
  }
});

test('a skill that takes free text says how to write a quote in it', () => {
  for (const file of [...markdownFiles('skills'), 'rules/entire.md']) {
    const text = readFileSync(path.join(root, file), 'utf8');
    if (/ '<[^'>]* [^'>]*>'/.test(text)) assert.match(text, /[Ww]rite (each|a) `'`[^.]* as `'\\''`/, file);
  }
});

// Commands from newer CLIs that the rule covers without naming them. When this
// test finds another, decide which limit in the rule fits it.
const COVERED_UNNAMED = ['personal-repo'];

test('the rule covers every command the CLI leaves to the user', async () => {
  const { stdout } = await promisify(execFile)('entire', ['agent-help', '--json'], { cwd: root });
  const users = JSON.parse(stdout).subcommands.filter((command) => command.audience === 'user-owned');
  assert.ok(users.length > 0);
  const limits = readFileSync(path.join(root, 'rules/entire.md'), 'utf8')
    .split('**Only when the user asked for that action:**')[1].split('\n\n')[0];
  assert.deepEqual(users.map(({ name }) => name)
    .filter((name) => !limits.includes(`\`entire ${name}\``) && !COVERED_UNNAMED.includes(name)), []);
});
