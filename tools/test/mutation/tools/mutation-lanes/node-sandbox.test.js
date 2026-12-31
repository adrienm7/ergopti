// tools/test/mutation/tools/mutation-lanes/node-sandbox.test.js

/**
 * ==============================================================================
 * MODULE: Sandboxes of the Node Lane
 * DESCRIPTION:
 * A mutated script runs in a copy that looks like the checkout to Git, holds no
 * credential, reaches no network, and is put back after each mutant. A hole in
 * any of these lets a mutant write the real checkout or poison the next one.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import { spawnSync } from 'node:child_process';
import fs from 'node:fs';
import path from 'node:path';
import test from 'node:test';

import { NodeSandbox } from '../../../../mutation/node-sandbox.cjs';
import { commit, copyTree, git, repository, write } from './lib/repository.js';

const posix = process.platform === 'win32' && 'the lanes end process groups';
const FILES = { '.gitignore': '.scratch\n', 'a.txt': 'one\n', 'dir/b.txt': 'two\n' };

/** A sandbox of a small repository, after the source was prepared. */
function inSandbox(body, prepare = () => {}, files = FILES) {
	const made = repository(files);
	try {
		prepare(made.source);
		const root = copyTree(made.source, path.join(made.base, 'w0'));
		return body({ ...made, root, sandbox: new NodeSandbox(made.source, root) });
	} catch (error) {
		made.dispose();
		throw error;
	}
}

/** The same, for a test that ends later. */
const later = (body, prepare) => () =>
	inSandbox(async (made) => {
		try {
			await body(made);
		} finally {
			made.dispose();
		}
	}, prepare);

const now = (body, prepare) => () =>
	inSandbox((made) => {
		body(made);
		made.dispose();
	}, prepare);

const read = (root, file) => fs.readFileSync(path.join(root, file), 'utf8');
const exists = (root, file) => fs.existsSync(path.join(root, file));

test(
	'the copy has the commits, the branches and the index of the source, and no remote',
	now(
		({ source, root }) => {
			const same = (...args) => assert.equal(git(root, ...args), git(source, ...args));
			same('rev-parse', 'HEAD');
			same('for-each-ref', '--format=%(refname) %(objectname)');
			same('log', '--format=%H %s');
			same('status', '--porcelain');
			assert.equal(
				git(root, 'status', '--porcelain'),
				'M  a.txt\n?? dir/new.txt\n'.replace('?? dir/new.txt', 'A  dir/new.txt')
			);
			assert.equal(git(root, 'remote'), '');
			assert.equal(git(root, 'config', 'core.checkStat'), 'minimal\n');
			assert.equal(git(root, 'config', 'core.trustctime'), 'false\n');
		},
		(source) => {
			write(source, { 'c.txt': 'three\n' });
			commit(source, 'second');
			git(source, 'branch', 'side', 'HEAD~1');
			git(source, 'tag', 'v1', 'HEAD~1');
			write(source, { 'a.txt': 'staged\n', 'dir/new.txt': 'new\n' });
			git(source, 'add', '-A');
		}
	)
);

test(
	'a shallow source gives a shallow copy',
	now(
		({ source, root }) => {
			assert.equal(read(root, '.git/shallow'), read(source, '.git/shallow'));
		},
		(source) => {
			fs.writeFileSync(path.join(source, '.git/shallow'), git(source, 'rev-parse', 'HEAD'));
		}
	)
);

test('a source that is no repository is refused by the command Git refused', () => {
	const made = repository(FILES);
	try {
		const bare = path.join(made.base, 'bare');
		const root = path.join(made.base, 'w0');
		fs.mkdirSync(bare);
		fs.mkdirSync(root);
		assert.throws(() => new NodeSandbox(bare, root), /^Error: git rev-parse in .*bare: /);
	} finally {
		made.dispose();
	}
});

test(
	'the copy links each package of the source, with a cache of its own',
	now(
		({ source, root }) => {
			const own = path.join(root, 'node_modules');
			assert.equal(fs.lstatSync(own).isSymbolicLink(), false);
			assert.deepEqual(fs.readdirSync(own).sort(), ['.cache', 'left', 'right']);
			assert.deepEqual(fs.readdirSync(path.join(own, '.cache')), []);
			assert.equal(
				fs.readlinkSync(path.join(own, 'left')),
				path.join(source, 'node_modules', 'left')
			);
		},
		(source) => {
			write(source, {
				'node_modules/left/index.js': '1',
				'node_modules/right/index.js': '2',
				'node_modules/.cache/fact': 'real'
			});
			fs.appendFileSync(path.join(source, '.git/info/exclude'), '/node_modules\n');
		}
	)
);

test('a link to packages the source does not have is dropped, never written through', () => {
	const made = repository(FILES);
	try {
		const real = path.join(made.base, 'elsewhere');
		const root = copyTree(made.source, path.join(made.base, 'w0'));
		write(real, { '.cache/fact': 'real' });
		fs.symlinkSync(real, path.join(root, 'node_modules'), 'junction');
		new NodeSandbox(made.source, root);
		assert.equal(fs.lstatSync(path.join(root, 'node_modules')).isSymbolicLink(), false);
		assert.deepEqual(fs.readdirSync(path.join(root, 'node_modules')), ['.cache']);
		assert.equal(read(real, '.cache/fact'), 'real');
	} finally {
		made.dispose();
	}
});

test(
	'clean puts back what a check changed, added, removed or hid',
	now(({ root, sandbox }) => {
		write(root, { 'a.txt': 'mutated\n', 'left.txt': 'x', '.scratch': 'x', 'new/deep': 'x' });
		fs.rmSync(path.join(root, 'dir/b.txt'));
		write(sandbox.home, { kept: 'x' });
		write(sandbox.temporary, { kept: 'x' });
		write(root, { 'node_modules/.cache/fact': 'wrong' });
		sandbox.clean();
		assert.equal(read(root, 'a.txt'), 'one\n');
		assert.equal(read(root, 'dir/b.txt'), 'two\n');
		for (const gone of ['left.txt', '.scratch', 'new']) assert.equal(exists(root, gone), false);
		assert.deepEqual(fs.readdirSync(sandbox.home), []);
		assert.deepEqual(fs.readdirSync(sandbox.temporary), []);
		assert.deepEqual(fs.readdirSync(path.join(root, 'node_modules/.cache')), []);
	})
);

test(
	'clean puts back the staged version of a file, not the committed one',
	now(
		({ root, sandbox }) => {
			write(root, { 'a.txt': 'mutated\n' });
			sandbox.clean();
			assert.equal(read(root, 'a.txt'), 'staged\n');
		},
		(source) => {
			write(source, { 'a.txt': 'staged\n' });
			git(source, 'add', '-A');
		}
	)
);

test(
	'clean reaches into a folder a mutant closed',
	{ skip: posix },
	now(({ root, sandbox }) => {
		write(root, { 'closed/left': 'x', 'dir/b.txt': 'mutated\n' });
		fs.chmodSync(path.join(root, 'closed'), 0);
		fs.chmodSync(path.join(root, 'dir'), 0);
		sandbox.clean();
		assert.equal(exists(root, 'closed'), false);
		assert.equal(read(root, 'dir/b.txt'), 'two\n');
	})
);

test(
	'a check inherits its tools but no credential, and no network',
	now(({ root, sandbox }) => {
		const planted = {
			LC_ALL: 'C',
			GH_TOKEN: 'secret',
			XPATH: 'secret',
			PATHS: 'secret',
			XLC_ALL: 'secret',
			NODE_PATH: '/modules'
		};
		const before = { ...process.env };
		Object.assign(process.env, planted);
		let env;
		try {
			env = sandbox.environment({ EXTRA: '1', TERM: 'mine' });
		} finally {
			for (const name of Object.keys(planted))
				if (name in before) process.env[name] = before[name];
				else delete process.env[name];
		}
		for (const name of ['GH_TOKEN', 'XPATH', 'PATHS', 'XLC_ALL'])
			assert.equal(env[name], undefined);
		assert.equal(env.PATH, process.env.PATH);
		assert.equal(env.LC_ALL, 'C');
		assert.equal(env.NODE_PATH, '/modules');
		assert.equal(env.EXTRA, '1');
		assert.equal(env.TERM, 'mine');
		assert.equal(env.HOME, `${root}-home`);
		assert.equal(env.USERPROFILE, `${root}-home`);
		for (const name of ['TMPDIR', 'TMP', 'TEMP']) assert.equal(env[name], `${root}-tmp`);
		assert.equal(env.HTTP_PROXY, 'http://127.0.0.1:9');
		assert.equal(env.HTTPS_PROXY, 'http://127.0.0.1:9');
		assert.equal(env.NO_PROXY, 'localhost,127.0.0.1');
		assert.match(env.NODE_OPTIONS, /^--require ".*node-hook\.cjs" --max-old-space-size=2048$/);
	})
);

test(
	'a check ends with its status, run in the copy with its environment',
	later(async ({ root, sandbox }) => {
		write(root, {
			'say.cjs': `require('node:fs').writeFileSync('said', process.env.SAID);
process.exit(Number(process.env.SAID));`
		});
		const result = await sandbox.run(['say.cjs'], { SAID: '7' }, 20000);
		assert.equal(result.status, 7);
		assert.equal(result.timedOut, false);
		assert.ok(result.ms >= 0 && result.ms < 20000, String(result.ms));
		assert.equal(read(root, 'said'), '7');
	})
);

const refuses =
	(process.platform !== 'linux' && 'only Linux refuses it') ||
	(spawnSync('luajit', ['-v']).error && 'needs luajit');

test(
	'a check reaches its own processes, never every one of the user',
	{ skip: refuses },
	later(async ({ root, sandbox }) => {
		// Signal 0 only asks whether there is a process to signal.
		write(root, {
			'ask.cjs': `const asked = (id) => {
	try { return process.kill(id, 0); } catch (error) { return error.code; }
};
require('node:fs').writeFileSync('said', [asked(-1), asked(process.pid)].join());`
		});
		assert.equal((await sandbox.run(['ask.cjs'], {}, 20000)).status, 0);
		assert.equal(read(root, 'said'), 'ESRCH,true');
	})
);

/** Whether a process still runs. */
function runs(pid) {
	try {
		return !/^\d+ \(.*\) Z/s.test(fs.readFileSync(`/proc/${pid}/stat`, 'utf8'));
	} catch {
		return false;
	}
}

test(
	'what an ended check left in its group ends with it',
	{ skip: process.platform !== 'linux' && 'reads /proc' },
	later(async ({ root, sandbox }) => {
		write(root, {
			'leave.cjs': `const child = require('node:child_process')
	.spawn(process.execPath, ['-e', 'setTimeout(() => {}, 30000)'], { stdio: 'ignore' });
require('node:fs').writeFileSync('pid', String(child.pid));
child.unref();`
		});
		assert.equal((await sandbox.run(['leave.cjs'], {}, 20000)).status, 0);
		const pid = Number(read(root, 'pid'));
		try {
			for (let turn = 0; turn < 100 && runs(pid); turn += 1)
				await new Promise((resolve) => setTimeout(resolve, 20));
			assert.equal(runs(pid), false);
		} finally {
			if (runs(pid)) process.kill(pid, 'SIGKILL');
		}
	})
);
