// Checks that every `entire` command and flag named in the skills and the Devin
// files exists in the installed CLI. Needs `entire` with the Graph and Brain
// plugins: node --test tests/commands.test.mjs
import assert from 'node:assert/strict';
import { execFile } from 'node:child_process';
import { readFileSync, readdirSync } from 'node:fs';
import path from 'node:path';
import { test } from 'node:test';
import { fileURLToPath } from 'node:url';

const root = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');

// Official plugins that a skill or rule names but this test doesn't need installed.
const PLUGINS_NOT_CHECKED = ['investigate', 'run', 'stream'];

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
    code.push(...body.split('\n'));
    return '';
  });
  for (const span of prose.matchAll(/`([^`]+)`/g)) code.push(span[1].replace(/\s+/g, ' '));
  const commands = [];
  for (const line of code) {
    const bare = line.replace(/"[^"]*"|'[^']*'/g, 'VALUE').replace(/(^|\s)#.*$/, '');
    for (const part of bare.split(/&&|\|\||[;|]/)) {
      const match = part.trim().match(/^(?:[A-Z_]+=\S+ )*entire ((?:[a-z]|--).*)$/);
      if (match) commands.push(match[1].trim());
    }
  }
  return commands;
}

async function problem(text) {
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
  for (const flag of text.match(/(?<=\s|^)--[a-z][a-z-]*/g) ?? []) {
    if (!new RegExp(`(^|[^\\w-])${flag}(?![\\w-])`).test(helpText)) {
      return `entire ${command.join(' ')} has no ${flag}`;
    }
  }
  return null;
}

test('the checker itself rejects a command and a flag that do not exist', async () => {
  assert.equal(await problem('search VALUE --json'), null);
  assert.match(await problem('trail close 4'), /no such command: entire trail close/);
  assert.match(await problem('nonsense'), /no such command/);
  assert.match(await problem('brain nonsense'), /no such command/);
  assert.match(await problem('graph nonsense'), /no such command/);
  assert.match(await problem('search VALUE --nonsense'), /has no --nonsense/);
});

test('the checker finds commands in code spans and in fenced code', () => {
  const markdown = 'Run `entire search "a b" --json` or `entire\ncheckpoint list`.\n\n```bash\ncd "<repo>" && X=0 entire version\n```\n';
  assert.deepEqual(commandsIn(markdown).sort(), ['checkpoint list', 'search VALUE --json', 'version']);
});

for (const file of [...markdownFiles('skills'), ...markdownFiles('devin')]) {
  test(`${file} names only real commands and flags`, async () => {
    const commands = [...new Set(commandsIn(readFileSync(path.join(root, file), 'utf8')))]
      .filter((text) => !PLUGINS_NOT_CHECKED.includes(text.split(' ')[0]));
    const problems = (await Promise.all(commands.map(problem))).filter(Boolean);
    assert.deepEqual(problems, []);
  });
}
