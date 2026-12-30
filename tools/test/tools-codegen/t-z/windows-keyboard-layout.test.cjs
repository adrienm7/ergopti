// tools/test/tools-codegen/t-z/windows-keyboard-layout.test.cjs

/**
 * ==============================================================================
 * MODULE: Windows Keyboard Layout Codegen Wiring
 * DESCRIPTION:
 * Runs codegen-windows-keyboard-layout.cjs in a throwaway tree with a stand-in
 * Lua runtime and a stand-in layout generator that record what they receive:
 * which inputs reach the generator, what is written, and what stops the run.
 * ==============================================================================
 */

'use strict';

const { expand: repoPath } = require('#paths');
const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const { spawnSync } = require('node:child_process');
const { makeTree } = require('../helpers/script-tree-catalogue.cjs');

// ==========================================
// ==========================================
// ======= 1/ Fixture =======================
// ==========================================
// ==========================================

const SCRIPT = `${repoPath('{tools.codegen}')}/layouts/codegen-windows-keyboard-layout.cjs`;
const DATA = `${repoPath('{ergoptia.shared}')}/layouts/data`;
const LAYOUT = `${repoPath('{layouts.registry}')}/demo`;
const GENERATOR = `${repoPath('{generator}')}/src/common`;
const NATIVE = `${repoPath('{layouts}')}/_generated/windows/native`;
const SKIP = process.platform === 'win32' && 'the stand-in Lua runtime is a shell script';

const STUB_GENERATOR = `
'use strict';
exports.generate = (canonical, context) => ({
	files: new Map([['demo_dll.c', JSON.stringify({ canonical, context })], ['demo_dll.h', 'header']]),
	klc: 'klc text',
	model: { seen: true }
});
exports.encodeKlc = (text) => Buffer.from('encoded:' + text);
`;

/** A Lua stand-in: answers -v, then prints its arguments as the canonical JSON. */
const runtime = (name, { version = 0, parse = 0, stderr = '' } = {}) =>
	'#!/bin/sh\n' +
	`if [ "$1" = "-v" ]; then exit ${version}; fi\n` +
	(stderr ? `echo "${stderr}" >&2\n` : '') +
	`[ ${parse} = 0 ] || exit ${parse}\n` +
	`printf '{"runtime":"${name}","script":"%s","shared":"%s","keylayout":"%s"}' "$1" "$2" "$3"\n`;

/** A tree holding the fixtures, and a bin folder with the given runtimes. */
function load(t, runtimes = { luajit: runtime('luajit') }) {
	const repo = makeTree(t, {
		copy: [SCRIPT],
		files: {
			[`${DATA}/windows_system_layout.json`]: JSON.stringify({
				registry_id: 'demo',
				dll_name: 'demo_dll'
			}),
			[`${DATA}/mac_keycodes.json`]: '{"mac":1}',
			[`${DATA}/keycodes/physical_keys.json`]: '{"keys":2}',
			[`${LAYOUT}/meta.toml`]: 'name = "Demo"\n',
			[`${GENERATOR}/windows-keyboard-layout.cjs`]: STUB_GENERATOR,
			[`${GENERATOR}/kbd-dll/source.cjs`]: 'module.exports = {};\n'
		}
	});
	const bin = repo.path('bin');
	fs.mkdirSync(bin);
	for (const [name, text] of Object.entries(runtimes))
		fs.writeFileSync(path.join(bin, name), text, { mode: 0o755 });
	const run = (args = []) => repo.run(SCRIPT, args, { PATH: bin });
	const sources = () => {
		const code =
			`const api = require(${JSON.stringify(repo.path(SCRIPT))});` +
			'const out = api.buildSources();' +
			'console.log(JSON.stringify({ ...out, files: [...out.files], outputs: api.outputs(),' +
			' outDir: api.OUT_DIR, specPath: api.SPEC_PATH }));';
		return spawnSync(process.execPath, ['-e', code], {
			cwd: repo.dir,
			encoding: 'utf8',
			env: { ...process.env, PATH: bin }
		});
	};
	return { repo, run, sources };
}

// ==========================================
// ==========================================
// ======= 2/ Inputs ========================
// ==========================================
// ==========================================

test('the generator receives the parsed layout and the spec tables', { skip: SKIP }, (t) => {
	const { repo, sources } = load(t);
	const result = sources();
	assert.equal(result.status, 0, result.stderr);
	const out = JSON.parse(result.stdout);
	const spec = { registry_id: 'demo', dll_name: 'demo_dll' };
	assert.deepEqual(out.spec, spec);
	assert.equal(out.klc, 'klc text');
	const received = JSON.parse(out.files[0][1]);
	assert.deepEqual(received.context, {
		meta: { name: 'Demo' },
		spec,
		keycodes: { mac: 1 },
		physicalKeys: { keys: 2 },
		sourceRel: `${LAYOUT}/demo.keylayout`
	});
	assert.deepEqual(received.canonical, {
		runtime: 'luajit',
		script: repo.path(`${repoPath('{tools.codegen}')}/layouts/keylayout_canonical.lua`),
		shared: repo.path(repoPath('{ergoptia.shared}')),
		keylayout: repo.path(`${LAYOUT}/demo.keylayout`)
	});
	assert.deepEqual(
		out.outputs,
		['c', 'h', 'rc', 'def'].map((ext) => `${NATIVE}/demo_dll.${ext}`)
	);
	assert.equal(out.outDir, repo.path(NATIVE));
	assert.equal(out.specPath, repo.path(`${DATA}/windows_system_layout.json`));
});

test(
	'the first runtime that answers is used, luajit before lua5.4 before lua',
	{ skip: SKIP },
	(t) => {
		const used = (runtimes) => {
			const result = load(t, runtimes).sources();
			assert.equal(result.status, 0, result.stderr);
			return JSON.parse(JSON.parse(result.stdout).files[0][1]).canonical.runtime;
		};
		const all = { luajit: runtime('luajit'), 'lua5.4': runtime('lua5.4'), lua: runtime('lua') };
		assert.equal(used(all), 'luajit');
		assert.equal(used({ ...all, luajit: runtime('luajit', { version: 1 }) }), 'lua5.4');
		assert.equal(used({ lua: runtime('lua') }), 'lua');
	}
);

test('no Lua runtime stops the generation with the reason', { skip: SKIP }, (t) => {
	const { run, repo } = load(t, {});
	const result = run();
	assert.equal(result.status, 1);
	assert.match(
		result.stderr,
		/^Error: codegen:windows-keyboard-layout needs luajit, lua5\.4 or lua on PATH$/m
	);
	assert.ok(!repo.exists(NATIVE));
});

test('a layout the parser refuses stops the generation with its message', { skip: SKIP }, (t) => {
	const { run, repo } = load(t, {
		luajit: runtime('luajit', { parse: 2, stderr: '  bad dead key  ' })
	});
	const result = run();
	assert.equal(result.status, 1);
	assert.match(
		result.stderr,
		/the shared keylayout parser refused .*demo\.keylayout: bad dead key\n/
	);
	assert.ok(!repo.exists(NATIVE));
});

test('a parser that ends without a word is still named with its layout', { skip: SKIP }, (t) => {
	const { run, repo } = load(t, { luajit: runtime('luajit', { parse: 2 }) });
	const result = run();
	assert.equal(result.status, 1);
	assert.match(result.stderr, /the shared keylayout parser refused .*demo\.keylayout: \n/);
	assert.ok(!repo.exists(NATIVE));
});

// ==========================================
// ==========================================
// ======= 3/ Command =======================
// ==========================================
// ==========================================

test('the command writes the DLL sources and no .klc by default', { skip: SKIP }, (t) => {
	const { run, repo } = load(t);
	const result = run();
	assert.equal(result.status, 0, result.stderr);
	assert.deepEqual(fs.readdirSync(repo.path(NATIVE)), ['demo_dll.c', 'demo_dll.h']);
	assert.equal(repo.read(`${NATIVE}/demo_dll.h`), 'header');
	assert.match(result.stdout, /wrote 2 files to .*_generated\/windows\/native\n/);
	assert.doesNotMatch(result.stdout, /\.klc/);
});

test('--klc also writes the encoded MSKLC source, relative to the folder', { skip: SKIP }, (t) => {
	const { run, repo } = load(t);
	const result = run(['--klc', 'out/deep']);
	assert.equal(result.status, 0, result.stderr);
	assert.equal(repo.read('out/deep/demo_dll.klc'), 'encoded:klc text');
	assert.ok(result.stdout.includes(`wrote ${repo.path('out/deep/demo_dll.klc')}\n`));
});

test('unknown, incomplete or repeated arguments write nothing', { skip: SKIP }, (t) => {
	const { run, repo } = load(t);
	for (const [args, named] of [
		[['--verbose'], '--verbose'],
		[['--klc'], '--klc'],
		[['out'], 'out'],
		[['--klc', 'a', '--klc', 'b'], '--klc'],
		[['--kl', 'a'], '--kl']
	]) {
		const result = run(args);
		assert.equal(result.status, 1, args.join(' '));
		assert.ok(result.stderr.includes(`unknown or duplicate argument: ${named}`), result.stderr);
		assert.ok(!repo.exists(NATIVE));
	}
});
