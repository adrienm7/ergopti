// tools/test/mutation/tools/test_runners/rename_folder_apply.test.js

/**
 * ==============================================================================
 * MODULE: A Folder Rename, Applied
 * DESCRIPTION:
 * What the command does to a checkout and in which order, what it says of the
 * plan, and that it touches nothing before every reason to refuse was looked at.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import { createRequire } from 'node:module';
import path from 'node:path';
import test from 'node:test';
import repoPaths from '../../../../lib/repo-paths.cjs';
import { fakeConsole, fakeProcess, load, tool } from '../lib/load-source.js';

const SCRIPT = tool('maintainer', 'rename-folder.cjs');
const ROOT = repoPaths.REPO_ROOT;
const at = (...parts) => path.join(ROOT, ...parts);
// Where Node finds it: a checkout may link its packages.
const PRETTIER = path.relative(
	ROOT,
	createRequire(at(SCRIPT)).resolve('prettier/bin/prettier.cjs')
);
const FROM = 'app/src/_shared';
const TO = 'app/src/common';
const MANIFEST = {
	roots: { app: 'app' },
	anchors: { 'app.shared': '{app}/src/_shared' },
	history: ['old/**'],
	former: { 'app.shared': 'app/src/first' }
};
const TREE = {
	[`${FROM}/a.lua`]: 'the _shared tree',
	'b.lua': 'reads _shared',
	'old/x.md': '[x](../src/_shared/a) of _shared',
	'old/y.cjs': '[x](../src/_shared/a)',
	'old/z.md': '_shared alone',
	'free.txt': 'nothing',
	'image.png': 'a\0_shared',
	'about.md': '_shared',
	[repoPaths.MANIFEST_REL]: '_shared'
};

/** The require and module of a script run as a command, with a require.resolve(). */
function runnable(fakes) {
	const real = createRequire(at(SCRIPT));
	const module = { exports: {} };
	const require = (id) => fakes[id] ?? fakes[id.replace(/^node:/, '')] ?? real(id);
	return { module, require: Object.assign(require, { main: module, resolve: real.resolve }) };
}

/** The rules and the repairs of a move, each telling what it was given. */
const rules = (context, did) => ({
	'../lib/modules/rename-rules.cjs': {
		expandWith: (_, glob) => glob,
		moveContext: () => context,
		rewriteText: (_, rel, text) => ({
			text: text.replaceAll('_shared', 'common'),
			renamed: { prose: 1, path: rel === 'b.lua' ? 2 : 0 },
			kept: rel === 'b.lua' ? ['local _shared'] : []
		})
	},
	'../lib/modules/rename-fixups.cjs': {
		checkReceipts: (_, receipts, rewrites) => (
			assert.equal(receipts, 'the receipts'),
			rewrites.length
		),
		hashPins: (_, rewrites, scanned) => {
			did.push(['scanned', scanned]);
			return ['one pin'];
		},
		tiedTranslations: () => ['README.fr.md'],
		restampTranslations: (_, given) => did.push(['restamp', given]),
		resealPins: (_, given) => did.push(['reseal', given]),
		resealDerived: (_, before, after, target) =>
			did.push(['reseal derived', before, after, target(`${FROM}/x`)])
	}
});

/**
 * Runs the command over a tree held in memory.
 * @param {string[]} args The command line, beside the move file.
 * @param {object} [options]
 * @param {function(string[]): object} [options.ends] How a program ends.
 */
function rename(
	args,
	{ ends = () => ({}), move = {}, tree = TREE, exists = [], history = [] } = {}
) {
	const did = [];
	const files = new Map(Object.entries(tree).map(([name, text]) => [at(name), text]));
	files.set('/move.json', JSON.stringify(move));
	const process_ = fakeProcess({ argv: ['node', SCRIPT, '--move=/move.json', ...args] });
	const console_ = fakeConsole();
	const label = (name) => (path.isAbsolute(name) ? path.relative(ROOT, name) : name);
	const context = {
		root: ROOT,
		manifest: MANIFEST,
		anchor: 'app.shared',
		oldName: '_shared',
		newName: 'common',
		token: /_shared/g,
		ids: { 'app.shared': FROM },
		describing: new Set(['about.md']),
		receipts: 'the receipts',
		installed: [{ glob: '/usr/$', pattern: '', hits: 2 }],
		keeps: [{ glob: 'k.sh', pattern: 'tree', hits: 1 }],
		builds: ['build/one.cjs'],
		...move.context
	};
	const module = runnable({
		fs: {
			readFileSync(name) {
				if (files.has(name))
					return name === '/move.json' ? files.get(name) : Buffer.from(files.get(name));
				throw Object.assign(new Error(`cannot read ${name}`), { code: move.code ?? 'ENOENT' });
			},
			existsSync: (name) => exists.includes(name),
			writeFileSync: (name, text) => did.push(['write', label(name), text])
		},
		child_process: {
			spawnSync(program, given, options) {
				assert.equal(options.cwd, ROOT);
				const words = [program === process_.execPath ? 'node' : program, ...given.map(label)];
				did.push([...words, options.stdio ?? `${options.encoding} ${options.maxBuffer}`]);
				return { status: 0, stdout: '', stderr: '', ...ends(words) };
			}
		},
		'../lib/repo-paths.cjs': { ...repoPaths, manifest: MANIFEST },
		'../lib/host/git-paths.cjs': {
			gitPaths(root, given) {
				did.push(['paths', root === ROOT, ...given]);
				return given.length > 2
					? [`${FROM}/a.lua`]
					: [...Object.keys(tree), ...history, 'gone.lua'];
			}
		},
		'./move-folder.cjs': { outsideHistory: (text, rewrite) => rewrite(text) },
		'../audit/structure/repin.cjs': {
			deriveAll({ root, pinned, moves }) {
				assert.equal(root, ROOT);
				did.push(['derive', pinned, moves && [...moves]]);
				return moves ? 'after' : 'before';
			}
		},
		...rules(context, did)
	});
	load(SCRIPT, { process: process_, console: console_, globals: module });
	return { exports: module.module.exports, did, files, console: console_, code: process_.exitCode };
}
const writes = ({ did }) =>
	did.filter(([what]) => what === 'write').map(([, name, text]) => [name, text]);

test('a dry run says what it would do and changes nothing', () => {
	const world = rename([]);
	assert.equal(world.code, undefined);
	assert.deepEqual(world.did, [
		['paths', true, 'ls-files', '-z'],
		['scanned', [`${FROM}/a.lua`, 'b.lua', 'free.txt', 'image.png', 'gone.lua']]
	]);
	assert.deepEqual(
		world.console.lines,
		[
			'Dry run (add --apply to act):',
			`  ${FROM} -> ${TO}`,
			'  Files rewritten: 3',
			'  Hash pins resealed: 1 (3 review receipts)',
			'  French READMEs restamped: 1',
			'  Renamed tokens, path: 2',
			'  Renamed tokens, prose: 2',
			'  Identifiers left as written: 1 in 1 files',
			'  Kept by rule (2): /usr/$ ',
			'  Kept by rule (1): k.sh tree'
		].map((line) => ['log', line])
	);
});

test('the report holds each file and what was left in it', () => {
	const world = rename(['--report=/r.json']);
	const [[name, text]] = writes(world);
	assert.equal(path.resolve(ROOT, name), '/r.json');
	assert.equal(text, `${JSON.stringify(JSON.parse(text), null, '\t')}\n`);
	assert.equal(world.console.out.at(-1), '  Report: /r.json');
	assert.deepEqual(JSON.parse(text), {
		from: FROM,
		to: TO,
		totals: { prose: 2, path: 2 },
		files: [`${TO}/a.lua`, 'b.lua', 'old/x.md'],
		identifiers: { 'b.lua': ['local _shared'] },
		keeps: [
			{ file: '/usr/$', line: '', hits: 2 },
			{ file: 'k.sh', line: 'tree', hits: 1 }
		]
	});
});

test('an applied move goes in order: the folder, the texts, the fixes, the seals, the outputs', () => {
	const world = rename(['--apply']);
	assert.equal(world.code, undefined, world.console.err.join());
	const { did } = world;
	const node = (...words) => ['node', ...words, 'inherit'];
	const git = (...words) => ['git', ...words, 'utf8 268435456'];
	const lint = (name) => repoPaths.rel('tools.lint', name);
	const add = git('add', '-A', '--', '.');
	assert.deepEqual(
		did.slice(2).filter(([what]) => what !== 'write'),
		[
			git('status', '--porcelain', '--untracked-files=no'),
			['derive', true, undefined],
			['paths', true, 'ls-files', '-z', '--', FROM],
			git('mv', '--', FROM, TO),
			node(PRETTIER, '--write', repoPaths.MANIFEST_REL),
			node(lint('lint-conventions.js'), '--fix-banners'),
			add,
			node(lint('check-american-english.cjs'), '--staged', '--write'),
			add,
			node(lint('format.cjs'), '--staged'),
			node(tool('agents', 'sync-skills.cjs'), 'write'),
			['restamp', ['README.fr.md']],
			['reseal', ['one pin']],
			['derive', undefined, [[`${FROM}/a.lua`, `${TO}/a.lua`]]],
			['reseal derived', 'before', 'after', `${TO}/x`],
			node('build/one.cjs'),
			node(tool('build', 'gen-all.cjs')),
			add
		]
	);
	const moved = did.findIndex(([what, verb]) => what === 'git' && verb === 'mv');
	const formatted = did.findIndex(
		([what, name]) => what === 'node' && name.endsWith('prettier.cjs')
	);
	const wrote = did.flatMap(([what], index) => (what === 'write' ? [index] : []));
	assert.ok(wrote.every((index) => index > moved && index < formatted));
	const [[manifest, text], ...rest] = writes(world);
	assert.equal(manifest, repoPaths.MANIFEST_REL);
	assert.equal(
		text,
		`${JSON.stringify({ ...MANIFEST, anchors: { 'app.shared': '{app}/src/common' }, former: { 'app.shared': ['app/src/first', FROM] } }, null, '\t')}\n`
	);
	assert.deepEqual(rest, [
		[`${TO}/a.lua`, 'the common tree'],
		['b.lua', 'reads common'],
		['old/x.md', '[x](../src/common/a) of _shared']
	]);
	assert.equal(world.console.out[0], 'Renaming:');
	assert.equal(
		world.console.out.at(-1),
		'Staged the move, the rewritten files and the generated outputs; commit nothing yet.'
	);
	const bare = rename(['--apply', '--no-gen']);
	const nodes = (given) => given.filter(([what]) => what === 'node').map(([, name]) => name);
	assert.deepEqual(
		nodes(bare.did),
		nodes(did).filter((name) => !name.endsWith('gen-all.cjs'))
	);
});

test('a tree with changes, or a folder already there, is refused before the move', () => {
	const refused = (options) => {
		const { did, code, console: said } = rename(['--apply'], options);
		assert.equal(code, 1);
		assert.ok(!did.some(([what, verb]) => what === 'write' || verb === 'mv'));
		return said.err;
	};
	assert.deepEqual(
		refused({ ends: (words) => (words[1] === 'status' ? { stdout: ' M a\n' } : {}) }),
		['rename-folder: Commit or discard these changes first:\n M a\n']
	);
	assert.deepEqual(refused({ exists: [at(TO)] }), [`rename-folder: ${TO} already exists.`]);
	const keeps = [
		{ glob: 'gone.sh', pattern: 'p', hits: 0 },
		{ glob: 'k', pattern: 'q', hits: 1 }
	];
	const installed = [{ glob: '/usr', pattern: 'r', hits: 0 }];
	assert.deepEqual(refused({ move: { context: { keeps, installed } } }), [
		'rename-folder: keep rules matching nothing (dev moved; update move.json):\n  /usr r\n  gone.sh p'
	]);
});

test('a program that fails stops the move and is named', () => {
	const failing = (word) =>
		rename(['--apply'], {
			ends: (words) => (words.some((one) => one.includes(word)) ? { status: 2, stderr: 'why' } : {})
		});
	const git = failing('mv');
	assert.deepEqual(
		[git.code, git.console.err, writes(git)],
		[1, [`rename-folder: git mv -- ${FROM} ${TO} failed:\nwhy`], []]
	);
	const script = failing('format.cjs');
	assert.deepEqual([script.code, script.console.err], [1, ['rename-folder: format.cjs failed.']]);
	assert.ok(!script.did.some(([what]) => what === 'reseal'));
});

test('a file that cannot be read is an error, unless it is gone or a folder', () => {
	assert.equal(rename([], { move: { code: 'EISDIR' } }).code, undefined);
	const denied = rename([], { move: { code: 'EACCES' } });
	assert.deepEqual(
		[denied.code, denied.console.err],
		[1, [`rename-folder: cannot read ${at('gone.lua')}`]]
	);
});

test('a folder of the roots is renamed there, and a first move has no former name', () => {
	const { exports } = rename([]);
	const manifest = { roots: { 'app.shared': 'x/_shared' }, anchors: {} };
	const result = exports.plan({}, { root: ROOT, manifest: MANIFEST });
	assert.deepEqual([result.from, result.to, result.root], [FROM, TO, ROOT]);
	const roots = rename([], {
		move: { context: { manifest, ids: { 'app.shared': 'x/_shared' } } }
	}).exports.plan({}, { root: ROOT, manifest });
	assert.deepEqual(roots.manifest, {
		roots: { 'app.shared': 'x/common' },
		anchors: {},
		former: { 'app.shared': ['x/_shared'] }
	});
	assert.deepEqual(['x/_shared', 'x/_shared/a', 'x/_shared2', 'y'].map(roots.target), [
		'x/common',
		'x/common/a',
		'x/_shared2',
		'y'
	]);
});

test('the command line is refused unless it names its move', () => {
	const refused = (argv) => {
		const process_ = fakeProcess({ argv: ['node', SCRIPT, ...argv] });
		const console_ = fakeConsole();
		load(SCRIPT, {
			main: true,
			process: process_,
			console: console_,
			fakes: { fs: {}, child_process: {} }
		});
		return [process_.exitCode, console_.err];
	};
	assert.deepEqual(refused([]), [1, ['rename-folder: --move=<move file> is required.']]);
	assert.deepEqual(refused(['--other']), [1, ['rename-folder: Unknown argument: --other']]);
	assert.deepEqual(refused(['x--move=1']), [1, ['rename-folder: Unknown argument: x--move=1']]);
});

test('a file is binary by a zero in its first 8192 bytes, and is left as it is', () => {
	const tree = {
		'start.bin': '\0 _shared',
		'late.bin': `${'x'.repeat(8191)}\0 _shared`,
		'text.txt': `${'x'.repeat(8192)}\0 _shared`
	};
	const report = JSON.parse(writes(rename(['--report=/r.json'], { tree }))[0][1]);
	assert.deepEqual(report.files, ['text.txt']);
});

test('only a link to the folder is changed in a page of history, and a page that is gone is none', () => {
	const tree = {
		[repoPaths.MANIFEST_REL]: '_shared',
		'old/anchor.md': '[x](../free.md#the_shared) [y](../src/_shared/a)',
		'old/free.md': '[x](../free.md)'
	};
	const world = rename(['--apply'], { tree, history: ['old/gone.md'] });
	assert.equal(world.code, undefined, world.console.err.join());
	assert.deepEqual(writes(world).slice(1), [
		['old/anchor.md', '[x](../free.md#the_shared) [y](../src/common/a)']
	]);
});
