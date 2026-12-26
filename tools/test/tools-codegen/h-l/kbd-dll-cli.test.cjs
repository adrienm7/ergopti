// tools/test/tools-codegen/h-l/kbd-dll-cli.test.cjs

/**
 * ==============================================================================
 * MODULE: Keyboard Layout DLL CLI Behaviour Tests
 * DESCRIPTION:
 * The toolchain has its own tests; these pin the CLI around it: input
 * dispatch, writer choice, the "nothing is written unless every image reads
 * back" rule, the report, the output files and the refusals. The orchestration
 * runs on a copy bound to deterministic doubles; one end-to-end build with the
 * real compiler-free writer keeps the doubles honest.
 * ==============================================================================
 */

'use strict';

const { expand: repoPath } = require('#paths');
const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { spawnSync } = require('node:child_process');
const { REPO, makeTree } = require('../helpers/script-tree-native.cjs');

const SCRIPT = `${repoPath('{tools}')}/kbd-dll.cjs`;

// ============================
// ============================
// ======= 1/ Doubles =========
// ============================
// ============================

// Every double tags what it returns with where it came from.
const STUB_GENERATOR = `'use strict';
const state = { diffs: () => [] };
const modules = {
	'klc.cjs': { fromKlc: (bytes) => ({ from: 'klc', text: bytes.toString() }) },
	'model.cjs': {
		check: (json) => {
			if (json.bad) throw new Error('model refused');
			return { from: 'json', ...json };
		}
	},
	'build.cjs': {
		buildDlls: (model) => ({
			sources: { c: 'C-SOURCE', rc: 'RC-SOURCE', def: 'DEF-SOURCE' },
			dlls: { x86: Buffer.from('clang-x86'), x64: Buffer.from('clang-x64!') }
		})
	},
	'pe-writer.cjs': { writeDlls: () => ({ arm64: Buffer.from('pe-arm64') }) },
	'reader.cjs': {
		readDll: (bytes) => ({
			layout: bytes.toString(),
			machine: 'm-' + bytes.toString(),
			pointer: bytes.length,
			wow64: bytes.toString().includes('86'),
			checks: [1, 2, 3].slice(0, bytes.length % 4)
		})
	},
	'compare.cjs': { compareLayout: (model, layout) => state.diffs(model, layout) },
	'installer.cjs': {
		buildInstaller: (model, dlls) => ({
			file: model.dll_name + '-setup.exe',
			bytes: Buffer.from('EXE' + Object.keys(dlls).join()),
			script: 'NSI-SCRIPT'
		})
	}
};
module.exports = {
	state,
	kbdDll: (name) => modules[name],
	windowsBuild: (name) => modules[name],
	kbdSource: { fromSource: (document) => ({ model: { ...MODEL, from: document }, omitted: ['k'] }) }
};
const MODEL = {
	dll_name: 'tiny', layout_text: 'Tiny', lcid: '040c', columns: [0, 1],
	keys: [1, 2, 3], dead_keys: [1]
};
`;
const STUB_SOURCE = `exports.loadLayoutSource = () => ({ read: (text) => 'read:' + text });\n`;

const MODEL = {
	dll_name: 'tiny',
	layout_text: 'Tiny',
	lcid: '040c',
	columns: [0, 1],
	keys: [1, 2, 3],
	dead_keys: [1]
};

function plant(t) {
	const tree = makeTree(t, [SCRIPT]);
	tree.write(`${repoPath('{tools.lib}')}/layouts/generator.cjs`, STUB_GENERATOR);
	tree.write(`${repoPath('{tools.lib}')}/layouts/layout-source.cjs`, STUB_SOURCE);
	tree.write('in/model.json', JSON.stringify(MODEL));
	tree.write('in/layout.toml', 'toml-text');
	tree.write('in/layout.klc', 'klc-text');
	return {
		tree,
		cli: require(path.join(tree.root, SCRIPT)),
		stub: require(path.join(tree.root, `${repoPath('{tools.lib}')}/layouts/generator.cjs`)),
		at: (rel) => path.join(tree.root, rel)
	};
}

// ====================================
// ====================================
// ======= 2/ Input And Build =========
// ====================================
// ====================================

test('the input kind follows the extension, whatever its case', (t) => {
	const { tree, at } = plant(t);
	const modelOf = (rel) => {
		const out = `${rel}.out.json`;
		const run = tree.run(SCRIPT, ['model', at(rel), at(out)]);
		assert.equal(run.status, 0, run.stderr);
		return JSON.parse(tree.read(out));
	};
	assert.deepEqual(modelOf('in/layout.klc'), { from: 'klc', text: 'klc-text' });
	tree.write('in/UPPER.KLC', 'k');
	assert.equal(modelOf('in/UPPER.KLC').from, 'klc');
	assert.equal(modelOf('in/layout.toml').from, 'read:toml-text');
	assert.deepEqual(modelOf('in/model.json'), { from: 'json', ...MODEL });
});

test('only a layout source can hold what Windows has no key for', (t) => {
	const { tree, at } = plant(t);
	tree.write(
		`${repoPath('{tools.lib}')}/layouts/generator.cjs`,
		STUB_GENERATOR.replace("from: 'klc', text: bytes.toString()", "...MODEL, from: 'klc'")
	);
	for (const [rel, from, omitted] of [
		['in/layout.klc', 'klc', []],
		['in/model.json', 'json', []],
		['in/layout.toml', 'read:toml-text', ['k']]
	]) {
		const run = tree.run(SCRIPT, ['build', at(rel), at(`${rel}.out`)]);
		assert.equal(run.status, 0, run.stderr);
		assert.deepEqual(JSON.parse(run.stdout).omitted, omitted, rel);
		assert.equal(JSON.parse(tree.read(`${rel}.out/model.json`)).from, from);
	}
});

test('a JSON model is checked before use', (t) => {
	const { tree, at } = plant(t);
	tree.write('in/bad.json', '{"bad":true}');
	const run = tree.run(SCRIPT, ['model', at('in/bad.json'), at('out.json')]);
	assert.equal(run.status, 1);
	assert.equal(run.stderr, 'kbd-dll: model refused\n');
	assert.ok(!tree.exists('out.json'));
});

test('only the clang and pe writers exist', (t) => {
	const { cli } = plant(t);
	for (const writer of ['gcc', '', null, 'PE'])
		assert.throws(() => cli.buildVerified(MODEL, writer), {
			message: `kbd-dll: unknown writer ${writer}`
		});
});

test('clang is the default writer and the report describes every image', (t) => {
	const { cli } = plant(t);
	const built = cli.buildVerified(MODEL);
	assert.equal(built.model, MODEL);
	assert.equal(built.sources.c, 'C-SOURCE');
	assert.deepEqual(Object.keys(built.dlls), ['x86', 'x64']);
	assert.equal(built.installer.file, 'tiny-setup.exe');
	assert.deepEqual(built.report, {
		dll_name: 'tiny',
		layout_text: 'Tiny',
		lcid: '040c',
		columns: [0, 1],
		keys: 3,
		dead_keys: 1,
		writer: 'clang',
		images: {
			x86: {
				file: 'x86/tiny.dll',
				bytes: 9,
				machine: 'm-clang-x86',
				pointer_bytes: 9,
				wow64: true,
				checked_pointers: 1
			},
			x64: {
				file: 'x64/tiny.dll',
				bytes: 10,
				machine: 'm-clang-x64!',
				pointer_bytes: 10,
				wow64: false,
				checked_pointers: 2
			}
		},
		installer: { file: 'tiny-setup.exe', bytes: 'EXEx86,x64'.length, signed: false }
	});
});

test('the pe writer needs no sources', (t) => {
	const { cli } = plant(t);
	const built = cli.buildVerified(MODEL, 'pe');
	assert.equal(built.sources, null);
	assert.equal(built.report.writer, 'pe');
	assert.deepEqual(Object.keys(built.report.images), ['arm64']);
});

test('an image differing from its model stops the build with the differences', (t) => {
	const { cli, stub } = plant(t);
	stub.state.diffs = (model, layout) => (layout === 'clang-x64!' ? ['key 1'] : []);
	assert.throws(
		() => cli.buildVerified(MODEL),
		(error) => {
			assert.equal(error.message, 'kbd_dll_golden: x64 differs from its model');
			assert.deepEqual(error.details, ['key 1']);
			return true;
		}
	);
});

// ===============================
// ===============================
// ======= 3/ Command Line =======
// ===============================
// ===============================

const USAGE =
	'kbd-dll: Usage: kbd-dll.cjs build <file.klc|source.toml|model.json> <new-directory> ' +
	'[--writer clang|pe] | model <file.klc|source.toml> <out.json>\n';

test('model writes the model once, tab indented', (t) => {
	const { tree, at } = plant(t);
	const run = tree.run(SCRIPT, ['model', at('in/layout.klc'), at('out.json')]);
	assert.equal(run.status, 0, run.stderr);
	assert.equal(tree.read('out.json'), '{\n\t"from": "klc",\n\t"text": "klc-text"\n}\n');
	const again = tree.run(SCRIPT, ['model', at('in/model.json'), at('out.json')]);
	assert.equal(again.status, 1);
	assert.match(again.stderr, /^kbd-dll: EEXIST/);
	assert.match(tree.read('out.json'), /klc-text/);
});

test('build writes sources, images, installer and report, and prints the report', (t) => {
	const { tree, at } = plant(t);
	const run = tree.run(SCRIPT, ['build', at('in/layout.toml'), at('out')]);
	assert.equal(run.status, 0, run.stderr);
	assert.deepEqual(tree.list('out'), [
		'installer.nsi',
		'model.json',
		'report.json',
		'src',
		'tiny-setup.exe',
		'x64',
		'x86'
	]);
	assert.deepEqual(tree.list('out/src'), ['tiny.c', 'tiny.def', 'tiny.rc']);
	assert.equal(tree.read('out/src/tiny.c'), 'C-SOURCE');
	assert.equal(tree.read('out/src/tiny.rc'), 'RC-SOURCE');
	assert.equal(tree.read('out/src/tiny.def'), 'DEF-SOURCE');
	assert.equal(tree.read('out/x86/tiny.dll'), 'clang-x86');
	assert.equal(tree.read('out/x64/tiny.dll'), 'clang-x64!');
	assert.equal(tree.read('out/installer.nsi'), 'NSI-SCRIPT');
	assert.equal(tree.read('out/tiny-setup.exe'), 'EXEx86,x64');
	const model = { ...MODEL, from: 'read:toml-text' };
	assert.equal(tree.read('out/model.json'), `${JSON.stringify(model, null, '\t')}\n`);
	const report = JSON.parse(tree.read('out/report.json'));
	assert.deepEqual(report.omitted, ['k']);
	assert.equal(report.writer, 'clang');
	assert.equal(tree.read('out/report.json'), `${JSON.stringify(report, null, 2)}\n`);
	assert.equal(run.stdout, tree.read('out/report.json'));
});

test('--writer is honoured wherever it stands and writes no source folder', (t) => {
	const { tree, at } = plant(t);
	const inputs = at('in/model.json');
	for (const [out, args] of [
		['o1', ['build', inputs, at('o1'), '--writer', 'pe']],
		['o2', ['--writer', 'pe', 'build', inputs, at('o2')]]
	]) {
		const run = tree.run(SCRIPT, args);
		assert.equal(run.status, 0, run.stderr);
		assert.equal(JSON.parse(run.stdout).writer, 'pe');
		assert.ok(!tree.exists(`${out}/src`));
		assert.ok(tree.exists(`${out}/arm64/tiny.dll`));
	}
});

test('build refuses an existing directory and leaves no directory on a bad writer', (t) => {
	const { tree, at } = plant(t);
	tree.write('there/keep', 'x');
	const existing = tree.run(SCRIPT, ['build', at('in/model.json'), at('there')]);
	assert.equal(existing.status, 1);
	assert.match(existing.stderr, /^kbd-dll: EEXIST/);
	assert.deepEqual(tree.list('there'), ['keep']);
	const bad = tree.run(SCRIPT, ['build', at('in/model.json'), at('new'), '--writer', 'gcc']);
	assert.equal(bad.status, 1);
	assert.equal(bad.stderr, 'kbd-dll: kbd-dll: unknown writer gcc\n');
	assert.ok(!tree.exists('new'));
});

test('a read-back difference prints at most twenty details and writes nothing', (t) => {
	const { tree, at } = plant(t);
	tree.write(
		`${repoPath('{tools.lib}')}/layouts/generator.cjs`,
		STUB_GENERATOR.replace(
			'diffs: () => []',
			'diffs: () => Array.from({ length: 25 }, (_, i) => i)'
		)
	);
	const run = tree.run(SCRIPT, ['build', at('in/model.json'), at('out')]);
	assert.equal(run.status, 1);
	const [first, ...rest] = run.stderr.split('\n');
	assert.equal(first, 'kbd-dll: kbd_dll_golden: x86 differs from its model');
	assert.deepEqual(
		JSON.parse(rest.join('\n')),
		Array.from({ length: 20 }, (_, i) => i)
	);
	assert.ok(!tree.exists('out'));
});

test('any other command line prints the usage', (t) => {
	const { tree, at } = plant(t);
	const input = at('in/model.json');
	for (const args of [
		[],
		['build'],
		['build', input],
		['model', input],
		['model'],
		['other', input, at('x')]
	]) {
		const run = tree.run(SCRIPT, args);
		assert.equal(run.status, 1, args.join(' '));
		assert.equal(run.stderr, USAGE, args.join(' '));
	}
	assert.ok(!tree.exists('x'));
});

// ================================
// ================================
// ======= 4/ Real Toolchain ======
// ================================
// ================================

const hasMakensis = !spawnSync('makensis', ['-VERSION']).error;

test('the real compiler-free writer builds a verified bepo', { skip: !hasMakensis }, (t) => {
	const work = fs.mkdtempSync(path.join(os.tmpdir(), 'g6-kbd-'));
	t.after(() => fs.rmSync(work, { recursive: true, force: true }));
	const klc = path.join(REPO, `${repoPath('{tools.test}')}/fixtures/kbd-dll/bepo.klc`);
	const out = path.join(work, 'out');
	const run = spawnSync(
		process.execPath,
		[path.join(REPO, SCRIPT), 'build', klc, out, '--writer', 'pe'],
		{ encoding: 'utf8' }
	);
	assert.equal(run.status, 0, run.stderr);
	const report = JSON.parse(run.stdout);
	assert.deepEqual(Object.keys(report.images), ['x86', 'wow64', 'x64', 'arm64']);
	for (const image of Object.values(report.images))
		assert.equal(fs.statSync(path.join(out, image.file)).size, image.bytes);
	assert.equal(fs.statSync(path.join(out, report.installer.file)).size, report.installer.bytes);
});
