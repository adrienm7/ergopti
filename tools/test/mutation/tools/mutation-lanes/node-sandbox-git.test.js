// tools/test/mutation/tools/mutation-lanes/node-sandbox-git.test.js

/**
 * ==============================================================================
 * MODULE: Git and Processes of the Node Sandboxes
 * DESCRIPTION:
 * What the copy takes from the source's repository, when it is put back at all,
 * and how a refusal of Git, of the system or of a process shows.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import { spawnSync } from 'node:child_process';
import fs from 'node:fs';
import path from 'node:path';
import test from 'node:test';
import { fileURLToPath } from 'node:url';

import { NodeSandbox } from '../../../../mutation/node-sandbox.cjs';
import { commit, copyTree, git, repository, write } from './lib/repository.js';

const posix = process.platform === 'win32' && 'the lanes end process groups';
const linux = process.platform !== 'linux' && 'reads /proc';
const FILES = { '.gitignore': '.scratch\n', 'a.txt': 'one\n', 'dir/b.txt': 'two\n' };
const OLD = new Date('2001-01-01T00:00:00Z');

/** Runs a body on a repository and the copy of it, prepared first. */
async function inRepository(body, prepare = () => {}) {
	const made = repository(FILES);
	try {
		prepare(made.source);
		const root = copyTree(made.source, path.join(made.base, 'w0'));
		await body({ ...made, root, open: () => new NodeSandbox(made.source, root) });
	} finally {
		made.dispose();
	}
}

test('a detached source gives a copy at the same commit', () =>
	inRepository(
		({ source, root, open }) => {
			open();
			assert.equal(git(root, 'rev-parse', 'HEAD'), git(source, 'rev-parse', 'HEAD'));
		},
		(source) => {
			write(source, { 'c.txt': 'three\n' });
			commit(source, 'second');
			git(source, 'checkout', '-q', '--detach', 'HEAD~1');
		}
	));

test('a file tracked though ignored stays tracked, a new one is not cleaned away', () =>
	inRepository(
		({ root, open }) => {
			const sandbox = open();
			assert.match(git(root, 'ls-files'), /^\.scratch$/m);
			write(root, { 'a.txt': 'mutated\n' });
			sandbox.clean();
			assert.equal(fs.readFileSync(path.join(root, 'new.txt'), 'utf8'), 'new\n');
			assert.equal(fs.readFileSync(path.join(root, '.scratch'), 'utf8'), 'forced\n');
		},
		(source) => {
			write(source, { '.scratch': 'forced\n' });
			git(source, 'add', '-f', '.scratch');
			write(source, { 'new.txt': 'new\n' });
		}
	));

test('a copy nothing changed is not written again, staged changes included', () =>
	inRepository(
		({ root, open }) => {
			const sandbox = open();
			const file = path.join(root, 'dir/b.txt');
			fs.utimesSync(file, OLD, OLD);
			sandbox.clean();
			assert.equal(fs.statSync(file).mtime.getTime(), OLD.getTime());
		},
		(source) => {
			write(source, { 'a.txt': 'staged\n', 'node_modules/p/index.js': '1' });
			git(source, 'add', 'a.txt');
			fs.appendFileSync(path.join(source, '.git/info/exclude'), '/node_modules\n');
		}
	));

/** The Git commands clean ran, through a logging Git placed first on the PATH. */
function cleanCommands(base, sandbox) {
	const real = process.env.PATH.split(path.delimiter)
		.map((folder) => path.join(folder, 'git'))
		.find((file) => fs.existsSync(file));
	const bin = path.join(base, 'bin');
	const log = path.join(base, 'git.log');
	write(bin, {
		git: `#!/bin/sh\nprintf '%s\\n' "$*" >> ${JSON.stringify(log)}\nexec ${JSON.stringify(real)} "$@"\n`
	});
	fs.chmodSync(path.join(bin, 'git'), 0o755);
	const before = process.env.PATH;
	process.env.PATH = `${bin}${path.delimiter}${before}`;
	try {
		sandbox.clean();
	} finally {
		process.env.PATH = before;
	}
	return fs.readFileSync(log, 'utf8').split('\n').filter(Boolean);
}

// The file times above cannot tell a restore that rewrote nothing: Git skips a
// file whose stat matches. Only the commands show that an unchanged copy, with
// staged changes and ignored packages, is not restored at all.
test('a copy nothing changed is only cleaned, a changed one is restored', { skip: posix }, () =>
	inRepository(
		({ base, root, open }) => {
			const sandbox = open();
			assert.deepEqual(cleanCommands(base, sandbox), [
				'status --porcelain --ignored',
				'clean -ffdxq -e node_modules'
			]);
			fs.rmSync(path.join(base, 'git.log'));
			write(root, { 'a.txt': 'mutated\n' });
			assert.deepEqual(cleanCommands(base, sandbox), [
				'status --porcelain --ignored',
				'checkout-index -f -a',
				'clean -ffdxq -e node_modules'
			]);
		},
		(source) => {
			write(source, { 'a.txt': 'staged\n', 'node_modules/p/index.js': '1' });
			git(source, 'add', 'a.txt');
			fs.appendFileSync(path.join(source, '.git/info/exclude'), '/node_modules\n');
		}
	)
);

// Git status lists neither an empty folder nor, as its own row, a file named like
// the packages folder; a check that leaves one must not pass it to the next mutant.
test('a file named like the packages folder and an empty folder are removed', () =>
	inRepository(
		({ root, open }) => {
			const sandbox = open();
			write(root, { 'node_modules.log': 'left\n' });
			fs.mkdirSync(path.join(root, 'empty'));
			sandbox.clean();
			assert.equal(fs.existsSync(path.join(root, 'node_modules.log')), false);
			assert.equal(fs.existsSync(path.join(root, 'empty')), false);
			assert.equal(fs.existsSync(path.join(root, 'node_modules/p/index.js')), true);
		},
		(source) => {
			write(source, { '.gitignore': '*.log\n/node_modules\n', 'node_modules/p/index.js': '1' });
			git(source, 'add', '.gitignore');
		}
	));

test('many changes, more than a small buffer holds, are all put back', () =>
	inRepository(({ root, open }) => {
		const sandbox = open();
		const names = Array.from({ length: 40 }, (_, index) => `left-over-file-${index}.txt`);
		write(root, Object.fromEntries(names.map((name) => [name, 'x'])));
		sandbox.clean();
		assert.deepEqual(
			names.filter((name) => fs.existsSync(path.join(root, name))),
			[]
		);
	}));

test('a folder a check may read but not write keeps its mode', { skip: posix }, () =>
	inRepository(({ root, open }) => {
		const sandbox = open();
		const folder = path.join(root, 'dir');
		fs.chmodSync(folder, 0o500);
		sandbox.clean();
		assert.equal(fs.statSync(folder).mode & 0o777, 0o500);
		fs.chmodSync(folder, 0o700);
	})
);

test('a copy whose references cannot be written is refused with what Git said', () =>
	inRepository(
		({ root, open }) => {
			write(root, { '.git/refs/heads/side.lock': '' });
			assert.throws(open, /^Error: git update-ref in .*w0: .*side/s);
		},
		(source) => git(source, 'branch', 'side')
	));

test('a host without Git says so', () =>
	inRepository(({ open }) => {
		const before = process.env.PATH;
		process.env.PATH = '';
		try {
			assert.throws(open, { code: 'ENOENT' });
		} finally {
			process.env.PATH = before;
		}
	}));

test('a check that cannot be started is refused, not left waiting', () =>
	inRepository(async ({ root, open }) => {
		const sandbox = open();
		fs.rmSync(root, { recursive: true });
		await assert.rejects(sandbox.run(['a.cjs'], {}, 200), { code: 'ENOENT' });
		// Its time limit must not fire afterwards on a process that never was.
		await new Promise((resolve) => setTimeout(resolve, 600));
	}));

test('a check printing a great deal still ends', () =>
	inRepository(async ({ root, open }) => {
		const sandbox = open();
		write(root, { 'loud.cjs': "process.stdout.write('x'.repeat(4 * 1024 * 1024));\n" });
		const { status, timedOut } = await sandbox.run(['loud.cjs'], {}, 20000);
		assert.deepEqual([status, timedOut], [0, false]);
	}));

/** Whether a process still runs. */
function runs(pid) {
	try {
		return !/^\d+ \(.*\) Z/s.test(fs.readFileSync(`/proc/${pid}/stat`, 'utf8'));
	} catch {
		return false;
	}
}

// The check waits until its child is deaf to the polite signal, then ends.
const DEAF = `const fs = require('node:fs');
const child = require('node:child_process').spawn(process.execPath, ['-e',
	"process.on('SIGTERM', () => {}); require('node:fs').writeFileSync('deaf', ''); setTimeout(() => {}, 30000)"
], { stdio: 'ignore' });
fs.writeFileSync('pid', String(child.pid));
child.unref();
setInterval(() => fs.existsSync('deaf') && process.exit(0), 20);
`;

test('a left over process that ignores requests to end is killed', { skip: linux }, () =>
	inRepository(async ({ root, open }) => {
		const sandbox = open();
		write(root, { 'leave.cjs': DEAF });
		assert.equal((await sandbox.run(['leave.cjs'], {}, 20000)).status, 0);
		const pid = Number(fs.readFileSync(path.join(root, 'pid'), 'utf8'));
		try {
			for (let turn = 0; turn < 100 && runs(pid); turn += 1)
				await new Promise((resolve) => setTimeout(resolve, 20));
			assert.equal(runs(pid), false);
		} finally {
			if (runs(pid)) process.kill(pid, 'SIGKILL');
		}
	})
);

test('a group that cannot be ended is not passed over', { skip: posix }, () =>
	inRepository(({ base, source, root, open }) => {
		open();
		write(root, { 'quiet.cjs': '' });
		const module = fileURLToPath(new URL('../../../../mutation/node-sandbox.cjs', import.meta.url));
		// The refusal is raised in an event handler, so it ends a process of its own.
		const script = `const { NodeSandbox } = require(${JSON.stringify(module)});
const sandbox = new NodeSandbox(${JSON.stringify(source)}, ${JSON.stringify(root)});
process.kill = () => { throw Object.assign(new Error('refused'), { code: 'EPERM' }); };
require('node:fs').writeFileSync(${JSON.stringify(path.join(root, 'quiet.cjs'))}, '');
sandbox.run(['quiet.cjs'], {}, 20000).then(() => process.exit(0));`;
		const result = spawnSync(process.execPath, ['-e', script], {
			cwd: base,
			encoding: 'utf8',
			timeout: 60000
		});
		assert.notEqual(result.status, 0);
		assert.match(result.stderr, /refused/);
	})
);
