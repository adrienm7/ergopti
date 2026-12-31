// tools/test/mutation/tools/maintainer-moves/move-folder-run.test.js

/**
 * ==============================================================================
 * MODULE: Folder Mover Command Mutation Suite
 * DESCRIPTION:
 * move-folder.cjs run in a throwaway repository: a dry run writes nothing, an
 * applied move carries every reference, records the former path and stages
 * exactly what it wrote, and a refused move changes nothing.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import { createHash } from 'node:crypto';
import test from 'node:test';

import repoPaths from '../../../../lib/repo-paths.cjs';
import { askedWindows } from './lib/asked-windows.js';
import { DERIVED_PINS, assertRefused, json, manifestOf, repository } from './lib/repo.js';

const SCRIPT = 'move-folder.cjs';
const UP = '..';
const BASELINE = repoPaths.rel('tools.lint', 'baselines/repo-path-literal-baseline.json');
const DOCS = repoPaths.rel('docs');
const GUIDE = `${DOCS}/guide.md`;
const GEN = repoPaths.rel('tools.build', 'gen-all.cjs');
const OUTPUTS = repoPaths.rel('tools.build', 'generators.cjs');
const MIRRORS = repoPaths.rel('tools.build', 'build-remote-mirrors.cjs');
const RATCHET = repoPaths.rel('tools.test', 'test-repo-path-literals.cjs');

/** A generator, the list of its outputs and the mirror builder, as fakes. */
const BUILD = {
	[GEN]:
		"console.log('generating');const fs=require('fs');fs.mkdirSync('gen',{recursive:true});" +
		"fs.writeFileSync('gen/out.txt',require('../lib/repo-paths.cjs').rel('app')+'\\n');",
	[OUTPUTS]: "exports.allOutputs=()=>['gen/out.txt'];",
	[MIRRORS]:
		"console.log('mirroring');const fs=require('fs');fs.mkdirSync('frozen',{recursive:true});" +
		"fs.writeFileSync('frozen/copy.json','{}\\n');"
};

const MANIFEST = () =>
	manifestOf({
		anchors: { 'app.ui': '{app}/ui' },
		rest: {
			remote_contracts: { app: { frozen: ['frozen/copy.json'] } },
			literal_holders: [`${DOCS}/**`],
			history: ['history/**']
		}
	});

const FILES = {
	'.prettierrc': '{ "useTabs": true }\n',
	'old/app/main.js': `import '${UP}/${UP}/web/x.js';\n`,
	'old/app/ui/page.js': 'export default 1;\n',
	'web/x.js': `load('${UP}/old/app/main.js');\n`,
	[GUIDE]: 'See old/app/ui/page.js.\n',
	'notes.txt': 'old/app stays here\n',
	'history/log.md': `old/app and ${UP}/old/app\n`,
	'art.bin': Buffer.from(`\0 ${UP}/old/app/main.js`),
	[BASELINE]: json({
		files: {
			[GUIDE]: { slash: 3 },
			'web/x.js': { slash: 1 },
			'old/app/main.js': { slash: 2 }
		}
	})
};

/** The repository of one test. */
const world = (t, { files = FILES, manifest = MANIFEST(), build = BUILD } = {}) =>
	repository(t, { files, manifest, untracked: build });

const MOVE = ['--id', 'app', '--to', 'pkg/core/app'];

test('a dry run prints the plan and writes nothing', (t) => {
	const repo = world(t);
	const before = repo.snapshot();
	const run = repo.run(SCRIPT, MOVE);
	assert.equal(run.status, 0, run.stderr);
	assert.equal(
		run.stdout,
		[
			'Dry run (add --apply to act):',
			'  app: old/app -> pkg/core/app',
			'Folder moves: old/app -> pkg/core/app',
			'Files rewritten: 3',
			`  ${GUIDE}`,
			'  pkg/core/app/main.js',
			'  web/x.js',
			`Then: npm run gen; node ${RATCHET}`,
			''
		].join('\n')
	);
	assert.deepEqual(repo.snapshot(), before);
	assert.deepEqual(repo.status(), []);
	const bare = repo.run(SCRIPT, [...MOVE, '--no-gen']);
	assert.match(bare.stdout, /^Then: node tools\/test\/test-repo-path-literals\.cjs$/m);
});

test('a long list of rewritten files is cut after forty', (t) => {
	const names = (count) =>
		Object.fromEntries(
			Array.from({ length: count }, (_, i) => [`${DOCS}/p${100 + i}.md`, 'old/app/main.js\n'])
		);
	for (const [count, tail] of [
		[40, null],
		[41, '  ... and 1 more']
	]) {
		const repo = world(t, { files: { 'old/app/main.js': '\n', ...names(count) } });
		const lines = repo.run(SCRIPT, MOVE).stdout.split('\n');
		assert.equal(lines.filter((line) => line.startsWith(`  ${DOCS}/`)).length, 40);
		assert.equal(lines.find((line) => line.startsWith('  ...')) ?? null, tail);
	}
});

test('a move carries every reference, records the former path and stages it all', (t) => {
	const repo = world(t);
	const run = repo.run(SCRIPT, [...MOVE, '--apply']);
	assert.equal(run.status, 0, run.stderr);
	assert.match(run.stdout, /^Moving:\n {2}app: old\/app -> pkg\/core\/app\n/);
	assert.match(run.stdout, /Staged the moves.*commit nothing yet\.\n$/);
	// What the commands it runs say reaches the user.
	for (const said of [/^mirroring$/m, /^generating$/m, /^manifest\/paths\.json \d+ms/m])
		assert.match(run.stdout, said);
	assert.match(repo.read('manifest/paths.json'), /"roots": \{\n/, 'one field a line');
	assert.equal(repo.has('old/app'), false);
	assert.equal(repo.read('pkg/core/app/main.js'), `import '${UP}/${UP}/${UP}/web/x.js';\n`);
	assert.equal(repo.read('web/x.js'), `load('${UP}/pkg/core/app/main.js');\n`);
	assert.equal(repo.read(GUIDE), 'See pkg/core/app/ui/page.js.\n');
	for (const file of ['notes.txt', 'history/log.md', 'art.bin'])
		assert.equal(repo.read(file), String(FILES[file]), file);
	const manifest = repo.json('manifest/paths.json');
	assert.equal(manifest.roots.app, 'pkg/core/app');
	assert.deepEqual(manifest.former, { app: ['old/app'] });
	assert.ok(repo.read('manifest/paths.json').startsWith('{\n\t"schema": 1,'));
	assert.ok(repo.read('manifest/paths.json').includes('"history": ["history/**"]'), 'formatted');
	assert.equal(repo.read('gen/out.txt'), 'pkg/core/app\n');
	assert.equal(
		repo.read(BASELINE),
		json({
			files: {
				[GUIDE]: { slash: 3 },
				'pkg/core/app/main.js': { slash: 2 },
				'web/x.js': { slash: 1 }
			}
		})
	);
	assert.deepEqual(repo.status(), [
		'A  frozen/copy.json',
		'A  gen/out.txt',
		'A  pkg/core/app/main.js',
		'D  old/app/main.js',
		`M  ${GUIDE}`,
		'M  manifest/paths.json',
		`M  ${BASELINE}`,
		'M  web/x.js',
		'R  old/app/ui/page.js -> pkg/core/app/ui/page.js'
	]);
	assert.equal(repo.git('rev-list', '--count', 'HEAD').trim(), '1', 'nothing is committed');
});

test('a move opens no window for Git', (t) => {
	const repo = world(t);
	const { env, hidden } = askedWindows(repo);
	const run = repo.run(SCRIPT, [...MOVE, '--apply'], env);
	assert.equal(run.status, 0, run.stderr);
	assert.deepEqual(hidden('mv'), [true]);
});

test('a file a generator adds to a moved folder is staged with it', (t) => {
	const gen = `${BUILD[GEN]}fs.writeFileSync('pkg/core/app/made.txt','m');`;
	const repo = world(t, { build: { ...BUILD, [GEN]: gen } });
	const run = repo.run(SCRIPT, [...MOVE, '--apply']);
	assert.equal(run.status, 0, run.stderr);
	assert.ok(repo.status().includes('A  pkg/core/app/made.txt'), repo.status().join('\n'));
});

test('a contents move is announced as one', (t) => {
	const repo = world(t);
	const run = repo.run(SCRIPT, ['--id', 'app', '--to', 'old/app/in', '--contents']);
	assert.match(run.stdout, /^ {2}app: old\/app -> old\/app\/in \(contents\)$/m);
});

test('a move Git refuses stops the command with its words', (t) => {
	const repo = world(t);
	repo.put({ '.git/index.lock': '' });
	const run = repo.run(SCRIPT, [...MOVE, '--apply']);
	assert.equal(run.status, 1);
	assert.match(run.stderr, /^move-folder: git mv -- old\/app pkg\/core\/app failed: /);
});

test('--rewrite-literals reaches every text outside history', (t) => {
	const repo = world(t);
	const run = repo.run(SCRIPT, [...MOVE, '--apply', '--rewrite-literals', '--no-gen']);
	assert.equal(run.status, 0, run.stderr);
	assert.equal(repo.read('notes.txt'), 'pkg/core/app stays here\n');
	assert.equal(repo.read('history/log.md'), String(FILES['history/log.md']));
	assert.equal(repo.has('gen/out.txt'), false, '--no-gen runs no generator');
});

test('the digest that pins a rewritten file follows it, and no other', (t) => {
	const digest = (text) => createHash('sha256').update(text).digest('hex');
	const files = { ...FILES, 'other.txt': 'x\n' };
	const pins = (page) => json({ page: digest(page), other: digest(files['other.txt']) });
	files['review.json'] = pins(files['web/x.js']);
	const repo = world(t, { files });
	const run = repo.run(SCRIPT, [...MOVE, '--apply', '--no-gen']);
	assert.equal(run.status, 0, run.stderr);
	assert.equal(repo.read('review.json'), pins(repo.read('web/x.js')));
	assert.ok(repo.status().includes('M  review.json'));
});

/** A fingerprint of a source by its path and content, as a native build writes it. */
const printed = (file, text) => createHash('sha256').update(`${file}\n${text}`).digest('hex');
const PRINT = 'old/app/print.json';
const PRINTED = 'old/app/main.js';
const FINGERPRINTED = {
	...BUILD,
	[DERIVED_PINS]: `const path = require('node:path');
exports.DERIVED_PINS = [
	{ file: 'gone/print.json', source: 'gone/main.js', derive: () => null },
	{
		file: '${PRINT}',
		source: '${PRINTED}',
		settle: (holder) => JSON.stringify({ ...JSON.parse(holder), list: ['settled'] }),
		derive: (source, _holder, _lib, at) =>
			require('node:crypto')
				.createHash('sha256')
				.update(path.relative(process.cwd(), at).split(path.sep).join('/') + '\\n' + source)
				.digest('hex')
	}
];\n`
};

test('a fingerprint of moved sources is computed again and staged', (t) => {
	const files = {
		...FILES,
		[PRINT]: json({ list: ['moved'], pin: printed(PRINTED, FILES[PRINTED]) })
	};
	const repo = world(t, { files, build: FINGERPRINTED });
	const run = repo.run(SCRIPT, [...MOVE, '--apply', '--no-gen']);
	assert.equal(run.status, 0, run.stderr);
	const [print, source] = ['pkg/core/app/print.json', 'pkg/core/app/main.js'];
	assert.deepEqual(repo.json(print), {
		list: ['settled'],
		pin: printed(source, repo.read(source))
	});
	assert.deepEqual(
		repo.status().filter((line) => /^.[^ ]/.test(line)),
		[],
		'nothing is left out of the index'
	);
});

test('a fingerprint its sources no longer give refuses the move', (t) => {
	const files = { ...FILES, [PRINT]: json({ pin: printed(PRINTED, 'older') }) };
	refused(t, MOVE, /^move-folder: repin: the derivation of old\/app\/print\.json no longer/, {
		files,
		build: FINGERPRINTED
	});
});

test('a frozen copy inside the moved folder stays, with every path that names it', (t) => {
	const copy = 'old/app/frozen/kit';
	const manifest = MANIFEST();
	manifest.remote_contracts = { app: { frozen: [copy] }, 'app.ui': { frozen: ['old/app/ui'] } };
	const files = {
		...FILES,
		[`${copy}/run.sh`]: 'cd old/app\n',
		'install.txt': `fetch ${copy}/run.sh, then old/app/main.js\n`
	};
	const repo = world(t, { files, manifest });
	const run = repo.run(SCRIPT, [...MOVE, '--apply', '--rewrite-literals', '--no-gen']);
	assert.equal(run.status, 0, run.stderr);
	assert.equal(repo.read(`${copy}/run.sh`), 'cd old/app\n', 'the copy keeps its bytes');
	assert.equal(repo.has('pkg/core/app/frozen/kit'), false, 'and leaves no second one');
	assert.equal(repo.read('install.txt'), `fetch ${copy}/run.sh, then pkg/core/app/main.js\n`);
	assert.equal(repo.has('old/app/ui'), false, 'a contract still living at its frozen path moves');
});

test('--allow-remote-break builds no mirror', (t) => {
	const repo = world(t);
	const run = repo.run(SCRIPT, [...MOVE, '--apply', '--allow-remote-break', '--no-gen']);
	assert.equal(run.status, 0, run.stderr);
	assert.equal(repo.has('frozen'), false);
});

test('a failing mirror builder or generator fails the command', (t) => {
	for (const [file, message] of [
		[MIRRORS, 'The remote contract mirrors could not be written.'],
		[GEN, 'npm run gen failed.']
	]) {
		const repo = world(t, { build: { ...BUILD, [file]: 'process.exit(3);' } });
		const run = repo.run(SCRIPT, [...MOVE, '--apply']);
		assert.equal(run.status, 1);
		assert.equal(run.stderr, `move-folder: ${message}\n`);
	}
});

test('an output list that cannot be read stages nothing generated', (t) => {
	const build = { ...BUILD, [OUTPUTS]: 'process.exit(3);' };
	const repo = world(t, { build });
	const run = repo.run(SCRIPT, [...MOVE, '--apply']);
	assert.equal(run.status, 0, run.stderr);
	assert.ok(repo.status().includes('?? gen/'));
});

/** Refuses a move of one test's repository. */
function refused(t, args, message, { prepare = () => {}, ...options } = {}) {
	const repo = world(t, options);
	prepare(repo);
	assertRefused(repo, SCRIPT, [...args, '--apply'], message);
}

test('a dirty source refuses the move', (t) => {
	refused(t, MOVE, /^move-folder: Commit or discard these changes first:\n M old\/app\/main\.js/, {
		prepare: (repo) => repo.put({ 'old/app/main.js': 'edited\n' })
	});
});

test('a long list of dirty files is shown in full', (t) => {
	const names = Array.from({ length: 9 }, (_, i) => `old/app/file-${i}.js`);
	const files = Object.fromEntries(names.map((name) => [name, '1\n']));
	const repo = world(t, { files });
	repo.put(Object.fromEntries(names.map((name) => [name, '2\n'])));
	const run = repo.run(SCRIPT, [...MOVE, '--apply']);
	assert.equal(run.status, 1);
	assert.ok(run.stderr.includes(' M old/app/file-8.js\n'), run.stderr);
});

test('a taken target refuses the whole plan before any folder moves', (t) => {
	const manifest = manifestOf({ roots: { site: 'web' } });
	const files = { 'old/app/a.js': '1\n', 'web/x.js': '2\n' };
	const plan = [
		{ id: 'app', to: 'dest/app' },
		{ id: 'site', to: 'dest/site' }
	];
	// The shallower folder moves first: the taken place is the second one.
	const prepare = (repo) => repo.put({ 'plan.json': json(plan), 'dest/app/kept.txt': 'k\n' });
	const message = /^move-folder: dest\/app already exists\.\n$/;
	refused(t, ['--plan', 'plan.json'], message, { files, manifest, prepare });
});

test('two folders sent to one place are refused before any folder moves', (t) => {
	const manifest = manifestOf({ roots: { site: 'web' } });
	const files = { 'old/app/a.js': '1\n', 'web/x.js': '2\n' };
	const plan = [
		{ id: 'app', to: 'dest/one' },
		{ id: 'site', to: 'dest/one' }
	];
	const prepare = (repo) => repo.put({ 'plan.json': json(plan) });
	const message = /^move-folder: dest\/one already exists\.\n$/;
	refused(t, ['--plan', 'plan.json'], message, { files, manifest, prepare });
});

test('a place an earlier move of the plan leaves free can be taken', (t) => {
	const manifest = manifestOf({ roots: { site: 'web' } });
	const repo = world(t, { files: { 'old/app/a.js': '1\n', 'web/x.js': '2\n' }, manifest });
	const plan = [
		{ id: 'app', to: 'web' },
		{ id: 'site', to: 'dest/web' }
	];
	repo.put({ 'plan.json': json(plan) });
	const run = repo.run(SCRIPT, ['--plan', 'plan.json', '--apply', '--no-gen']);
	assert.equal(run.status, 0, run.stderr);
	assert.equal(repo.read('web/a.js'), '1\n');
	assert.equal(repo.read('dest/web/x.js'), '2\n');
});

test('a folder that leaves with its parent is refused before anything moves', (t) => {
	const plan = [
		{ id: 'app', to: 'pkg/core/app' },
		{ id: 'app.ui', to: 'pkg/ui' }
	];
	refused(
		t,
		['--plan', 'plan.json'],
		/^move-folder: old\/app\/ui leaves with old\/app; move it in a second run\.\n$/,
		{ prepare: (repo) => repo.put({ 'plan.json': json(plan) }) }
	);
});

test('a folder without a tracked file is refused before anything moves', (t) => {
	const manifest = manifestOf({ roots: { ghost: 'ghost' } });
	const plan = [
		{ id: 'app', to: 'pkg/core/app' },
		{ id: 'ghost', to: 'dest/ghost' }
	];
	refused(t, ['--plan', 'plan.json'], /^move-folder: ghost holds no tracked file\.\n$/, {
		files: { 'old/app/a.js': '1\n' },
		manifest,
		prepare: (repo) => repo.put({ 'plan.json': json(plan) })
	});
});

test('an argument the command does not know is refused', (t) => {
	refused(t, ['--frobnicate'], /^move-folder: Unknown argument --frobnicate\.\n$/);
});
