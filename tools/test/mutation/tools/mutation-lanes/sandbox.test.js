// tools/test/mutation/tools/mutation-lanes/sandbox.test.js

/**
 * ==============================================================================
 * MODULE: Mutation Sandboxes
 * DESCRIPTION:
 * Each worker mutates a copy of the working tree, never the tree. A mutant may
 * close folders; the copies must still go, and a removal that fails is told,
 * not thrown, so the report of a run survives it.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import { execFileSync } from 'node:child_process';
import fs from 'node:fs';
import { createRequire } from 'node:module';
import os from 'node:os';
import path from 'node:path';
import test from 'node:test';

import repoPaths from '../../../../lib/repo-paths.cjs';
import sandboxes from '../../../../mutation/sandbox.cjs';
import gitEnvironment from '../../../lib/isolated-git-env.cjs';

const { isolatedGitEnv } = gitEnvironment;
const { openFolders, openSandboxes, removeTree, treeFiles, twins, withTemporary } = sandboxes;
const ROOT = repoPaths.REPO_ROOT;
const posix = process.platform === 'win32' && 'POSIX modes and links';
const TOOLS = repoPaths.rel('tools');
const SELF = `${TOOLS}/mutation/sandbox.cjs`;

/** Runs a body with a temporary folder. */
function inFolder(body) {
	const base = fs.realpathSync(fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-sandbox-')));
	try {
		return body(base);
	} finally {
		openFolders(base);
		fs.rmSync(base, { recursive: true, force: true });
	}
}

const mode = (file) => fs.statSync(file).mode & 0o7777;

test('the tree holds tracked and new files, and only those present', { skip: posix }, () => {
	inFolder((tree) => {
		const git = (...args) => execFileSync('git', args, { cwd: tree, env: isolatedGitEnv() });
		git('init', '--quiet');
		for (const file of ['kept', 'gone', 'fresh', 'ignored'])
			fs.writeFileSync(path.join(tree, file), 'x');
		fs.writeFileSync(path.join(tree, '.gitignore'), 'ignored\n');
		git('add', 'kept', 'gone', '.gitignore');
		fs.rmSync(path.join(tree, 'gone'));
		fs.symlinkSync('no-such-target', path.join(tree, 'dangling'));
		assert.deepEqual(treeFiles(tree).sort(), ['.gitignore', 'fresh', 'kept']);
	});
	const files = treeFiles();
	assert.ok(files.includes(SELF));
	assert.equal(
		files.some((file) => file.startsWith('node_modules/')),
		false
	);
});

test('each worker gets its own copy of the listed files, then none stays', () => {
	const { roots, dispose } = openSandboxes(2, [SELF, 'package.json']);
	const base = path.dirname(roots[0]);
	try {
		assert.deepEqual(
			roots.map((root) => path.relative(base, root)),
			['w0', 'w1']
		);
		for (const root of roots) {
			for (const file of [SELF, 'package.json'])
				assert.deepEqual(
					fs.readFileSync(path.join(root, file)),
					fs.readFileSync(path.join(ROOT, file))
				);
			assert.equal(fs.existsSync(path.join(root, `${TOOLS}/mutation/cache.cjs`)), false);
			const modules = path.join(ROOT, 'node_modules');
			if (fs.existsSync(modules))
				assert.equal(fs.readlinkSync(path.join(root, 'node_modules')), modules);
		}
		fs.writeFileSync(path.join(roots[0], 'package.json'), 'mutated');
		assert.notEqual(fs.readFileSync(path.join(roots[1], 'package.json'), 'utf8'), 'mutated');
	} finally {
		dispose();
	}
	assert.equal(fs.existsSync(base), false);
});

test('a file that cannot be copied stops the run, and nothing of it stays', () => {
	inFolder((base) => {
		const tmp = process.env.TMPDIR;
		try {
			process.env.TMPDIR = base;
			assert.throws(
				() => openSandboxes(1, ['no-such-file']),
				/the sandbox copy failed: .*no-such-file/s
			);
		} finally {
			if (tmp === undefined) delete process.env.TMPDIR;
			else process.env.TMPDIR = tmp;
		}
		assert.deepEqual(fs.readdirSync(base), []);
	});
});

test('a copy that cannot be removed is told, not thrown', { skip: posix }, () => {
	inFolder((base) => {
		const [tmp, warn] = [process.env.TMPDIR, console.warn];
		const said = [];
		let made;
		try {
			process.env.TMPDIR = base;
			made = openSandboxes(1, ['package.json']);
			fs.chmodSync(base, 0o500);
			console.warn = (text) => said.push(text);
			made.dispose();
		} finally {
			console.warn = warn;
			if (tmp === undefined) delete process.env.TMPDIR;
			else process.env.TMPDIR = tmp;
			fs.chmodSync(base, 0o700);
		}
		const kept = path.dirname(made.roots[0]);
		assert.equal(said.length, 1);
		assert.match(said[0], /^The sandboxes stay in .*: \S+/);
		assert.ok(said[0].includes(kept));
	});
});

test('temporary files that cannot be removed are told, and the run keeps its answer', async () => {
	const base = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-sandbox-'));
	const [remove, warn, said] = [fs.rmSync, console.warn, []];
	try {
		console.warn = (text) => said.push(text);
		const answer = await withTemporary(base, async ({ TMPDIR }) => {
			// A child of the run may still write there while it is removed.
			fs.rmSync = () => {
				throw Object.assign(new Error('not empty'), { code: 'ENOTEMPTY' });
			};
			return TMPDIR;
		});
		assert.equal(path.dirname(answer), base);
		assert.deepEqual(said, [`The temporary files of a run stay in ${answer}: not empty`]);
	} finally {
		[fs.rmSync, console.warn] = [remove, warn];
		fs.rmSync(base, { recursive: true, force: true });
	}
});

test('closed folders get their owner back, other bits and files untouched', { skip: posix }, () => {
	inFolder((base) => {
		const outer = path.join(base, 'outer');
		const inner = path.join(outer, 'inner');
		const file = path.join(inner, 'file');
		const away = path.join(base, 'away');
		fs.mkdirSync(inner, { recursive: true });
		fs.mkdirSync(away);
		fs.writeFileSync(file, 'x');
		fs.symlinkSync(away, path.join(inner, 'link'));
		fs.chmodSync(away, 0o500);
		fs.chmodSync(file, 0o400);
		fs.chmodSync(inner, 0o1005);
		fs.chmodSync(outer, 0o050);
		openFolders(outer);
		assert.equal(mode(outer), 0o750);
		assert.equal(mode(inner), 0o1705);
		assert.equal(mode(file), 0o400);
		assert.equal(mode(away), 0o500);
		assert.doesNotThrow(() => openFolders(path.join(base, 'absent')));
	});
});

test('a tree with folders nobody may open is removed', { skip: posix }, () => {
	inFolder((base) => {
		const tree = path.join(base, 'tree');
		fs.mkdirSync(path.join(tree, 'closed/inside'), { recursive: true });
		fs.chmodSync(path.join(tree, 'closed'), 0);
		removeTree(tree);
		assert.equal(fs.existsSync(tree), false);
		assert.doesNotThrow(() => removeTree(tree));
	});
});

/** Runs a body with a tree of its own holding some files. */
function inTree(files, body) {
	inFolder((tree) => {
		for (const [file, text] of Object.entries(files)) {
			fs.mkdirSync(path.join(tree, path.dirname(file)), { recursive: true });
			fs.writeFileSync(path.join(tree, file), text);
		}
		body(tree);
	});
}

test('the twins of a file share its name and its bytes', () => {
	const files = { 'package.json': '{"a":1}', 'other.json': '{"a":1}', 'inner/package.json': '{}' };
	inTree(files, (tree) => {
		assert.deepEqual(twins('package.json', Object.keys(files), tree), ['package.json']);
	});
	assert.deepEqual(twins('package.json', ['package.json', 'package-lock.json']), ['package.json']);
});

test('a source and its mount are twins, the source first', () => {
	const files = { 'b/y.lua': 'same', 'c/x.lua': 'else', 'b/x.lua': 'same', 'a/x.lua': 'same' };
	inTree(files, (tree) => {
		assert.deepEqual(twins('a/x.lua', Object.keys(files), tree), ['a/x.lua', 'b/x.lua']);
	});
});

test(
	'a removal refused for another reason is told, the tree left as it is',
	{ skip: posix },
	() => {
		inFolder((base) => {
			const closed = path.join(base, 'tree', 'closed');
			fs.mkdirSync(closed, { recursive: true });
			fs.chmodSync(closed, 0);
			assert.throws(() => removeTree(path.join(base, 'tree'), { maxRetries: -1 }), {
				code: 'ERR_OUT_OF_RANGE'
			});
			assert.equal(mode(closed), 0);
		});
	}
);

test('a checkout without packages gives copies without any link to them', () => {
	inFolder((base) => {
		const tree = path.join(base, 'tree');
		const files = {
			[SELF]: fs.readFileSync(path.join(ROOT, SELF), 'utf8'),
			[repoPaths.rel('tools.lib', 'host/git-bash.cjs')]: "exports.bashExecutable = () => 'bash';\n",
			[repoPaths.rel('tools.lib', 'host/git-paths.cjs')]: 'exports.gitPaths = () => [];\n',
			[repoPaths.rel('tools.lib', 'repo-paths.cjs')]:
				"exports.REPO_ROOT = require('node:path').resolve(__dirname, '../..');\n",
			'a.txt': 'a'
		};
		for (const [file, text] of Object.entries(files)) {
			fs.mkdirSync(path.dirname(path.join(tree, file)), { recursive: true });
			fs.writeFileSync(path.join(tree, file), text);
		}
		const copy = createRequire(import.meta.url)(path.join(tree, SELF));
		const { roots, dispose } = copy.openSandboxes(1, ['a.txt']);
		try {
			const link = fs.lstatSync(path.join(roots[0], 'node_modules'), { throwIfNoEntry: false });
			assert.equal(link, undefined);
		} finally {
			dispose();
		}
	});
});
