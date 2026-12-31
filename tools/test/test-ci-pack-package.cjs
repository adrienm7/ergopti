// tools/test/test-ci-pack-package.cjs

/**
 * ==============================================================================
 * MODULE: Package Packing Tests
 * DESCRIPTION:
 * Packs small planted packages with the real compiler and the real npm, and
 * reads what an installer would receive: the files, the manifest, the joined
 * module and every refusal.
 *
 * ROOT CAUSE ENCODED:
 * The packer was only run over every published package, a gate too slow to say
 * which of its rules broke.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { execFileSync, spawnSync } = require('node:child_process');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { pathToFileURL } = require('node:url');
const Pack = require('../ci/publishing/pack-package.cjs');
const { assertSilentImport } = require('./lib/silent-import.cjs');

const SCRIPT = require.resolve('../ci/publishing/pack-package.cjs');
/** Longer than the other build takes to fail on a busy machine. */
const SLOWER_BUILD_MS = 5000;
const work = fs.mkdtempSync(path.join(os.tmpdir(), 'pack-'));
const license = path.join(work, 'LICENSE.source');
const tree = { root: path.join(work, 'tree'), places: { shared: 'shared-data' } };

/** Plants files under a folder of the work folder and answers it. */
function plant(name, files) {
	const root = path.join(work, name);
	for (const [file, content] of Object.entries(files)) {
		fs.mkdirSync(path.dirname(path.join(root, file)), { recursive: true });
		const text = typeof content === 'string' ? content : JSON.stringify(content);
		fs.writeFileSync(path.join(root, file), text);
	}
	return root;
}

/** Packs a planted package and unpacks what was packed. */
async function packed(dir) {
	const out = fs.mkdtempSync(path.join(work, 'out-'));
	const result = await Pack.packPackage(dir, out, { license, tree });
	execFileSync('tar', ['-xzf', result.file, '-C', out]);
	const inside = (file) => fs.readFileSync(path.join(out, 'package', file), 'utf8');
	return { ...result, inside, root: path.join(out, 'package'), out };
}

const manifest = (name, more) => ({ name: `@planted/${name}`, version: '1.2.3', ...more });

async function aScriptPackageCarriesWhatItsUsersLoad() {
	const dir = plant('js', {
		'package.json': manifest('js', {
			main: 'code/driver.js',
			scripts: { build: 'x' },
			devDependencies: { x: '1' },
			overrides: { x: '1' },
			exports: { '.': './code/index.js' },
			files: ['code', 'types', 'extra', 'docs', 'tests', 'coverage'],
			publishConfig: {
				access: 'public',
				exports: {
					'.': { types: './types/code/index.d.ts', default: './code/index.js' },
					'./style': './code/style.css',
					'./extra/*': './extra/*'
				},
				include: { 'extra/own.json': 'own.json', 'extra/deep/shared.json': '{shared}/s.json' }
			}
		}),
		'code/index.js': '/** @returns {number} */\nexport const one = () => 1;\n',
		'code/style.css': 'a {}\n',
		// Nothing but the spaces between the values may go: neither those of a text, nor an order, nor a « 1.0 ».
		'own.json': '{\n\t"b": [1.0, "a  \\" : b"],\n\t"2": { "é": " " },\n\t"1": null\n}\n',
		'README.md': 'read\n',
		'README.fr.md': 'lis\n',
		...Object.fromEntries(
			['docs', 'tests', 'coverage', 'node_modules'].map((left) => [path.join(left, 'a'), 'a'])
		),
		// A component beside a JavaScript package is nobody's to compile.
		'Root.svelte': '<b></b>\n'
	});
	plant('tree/shared-data', { 's.json': '2' });
	const result = await packed(dir);
	assert.equal(result.name, '@planted/js');
	assert.equal(result.version, '1.2.3');
	assert.equal(result.file, path.join(result.out, 'planted-js-1.2.3.tgz'));
	assert.equal(result.bytes, fs.statSync(result.file).size);
	assert.deepEqual(result.files, [
		'LICENSE',
		'README.md',
		'code/index.js',
		'code/style.css',
		'extra/deep/shared.json',
		'extra/own.json',
		'package.json',
		'types/code/index.d.ts'
	]);
	assert.equal(result.inside('extra/own.json'), '{"b":[1.0,"a  \\" : b"],"2":{"é":" "},"1":null}');
	assert.equal(result.inside('LICENSE'), 'the licence\n');
	assert.equal(result.inside('extra/deep/shared.json'), '2');
	const text = result.inside('package.json');
	const published = JSON.parse(text);
	assert.equal(text, `${JSON.stringify(published, null, '\t')}\n`);
	assert.match(published.gitHead, /^[0-9a-f]{40}$/);
	delete published.gitHead;
	assert.deepEqual(published, {
		name: '@planted/js',
		version: '1.2.3',
		exports: JSON.parse(fs.readFileSync(path.join(dir, 'package.json'))).publishConfig.exports,
		files: ['code', 'types', 'extra', 'docs', 'tests', 'coverage'],
		publishConfig: { access: 'public' }
	});
}

async function aTypeScriptPackageIsCompiled() {
	const exports = { '.': { types: './dist/index.d.ts', default: './dist/index.js' } };
	const dir = plant('ts', {
		'package.json': manifest('ts', {
			type: 'module',
			exports: { '.': './code/index.ts' },
			publishConfig: { exports }
		}),
		'code/index.ts': 'export const two: number = 2;\n',
		'code/Widget.svelte': '<b></b>\n',
		'code/Widget.svelte.d.ts': 'export {};\n',
		'code/Widget.svelte.bak': 'old'
	});
	const result = await packed(dir);
	assert.match(result.inside('dist/index.js'), /export const two = 2;/);
	assert.match(result.inside('dist/index.d.ts'), /two: number/);
	assert.equal(result.inside('dist/Widget.svelte'), '<b></b>\n');
	assert.equal(result.inside('dist/Widget.svelte.d.ts'), 'export {};\n');
	assert.ok(!result.files.includes('dist/Widget.svelte.bak'));
}

const classic = (name, classicScripts, files) =>
	plant(name, {
		'package.json': manifest(name, {
			publishConfig: { exports: { '.': './dist/index.mjs' }, classicScripts }
		}),
		'data.js': 'var DATA = { all: 1, list: [{ id: "one" }, { id: "two" }], extra: 2 };\n',
		// Ends in a comment with no new line: the join must not swallow what follows.
		'vendor.js': 'const local = "v";\nexports.value = local; // end',
		...files
	});

async function classicScriptsBecomeOneModule() {
	const data = { script: 'data.js', global: 'DATA', keep: { list: ['two'], all: true } };
	const shape = { scripts: ['vendor.js', 'lib.js'], commonjs: { 'vendor.js': 'Vendor' }, data };
	const source = 'var Lib = { read: () => JSON.stringify(DATA) + Vendor.value, two: 2 };\n';
	const named = await packed(
		classic(
			'named',
			{ ...shape, global: 'Lib' },
			// A folder left by an earlier build is written into, not refused.
			{ 'lib.js': source, 'dist/old.txt': 'old' }
		)
	);
	assert.equal(JSON.parse(named.inside('package.json')).type, 'module');
	const module = await import(pathToFileURL(path.join(named.root, 'dist/index.mjs')).href);
	assert.deepEqual(Object.keys(module).sort(), ['read', 'two']);
	assert.equal(module.read(), '{"list":[{"id":"two"}],"all":1}v');
	assert.ok(named.files.includes('dist/index.d.mts'), named.files.join(' '));
	const globals = await packed(
		classic(
			'globals',
			{ scripts: ['one.js', 'two.js'], globals: { first: 'One', second: 'Two' } },
			// The first ends in a comment with no new line, which must not swallow the next.
			{ 'one.js': 'var One = { n: 1 }; // end', 'two.js': 'var Two = { n: 2 };\n' }
		)
	);
	const both = await import(pathToFileURL(path.join(globals.root, 'dist/index.mjs')).href);
	assert.deepEqual([both.first.n, both.second.n], [1, 2]);
}

async function whatItCannotPackIsRefused() {
	const refused = async (dir, message) => {
		const out = fs.mkdtempSync(path.join(work, 'refused-'));
		await assert.rejects(Pack.packPackage(dir, out, { license, tree }), message);
		assert.deepEqual(fs.readdirSync(out), []);
	};
	const bare = (name, more, files = {}) =>
		plant(name, { 'package.json': manifest(name, more), ...files });
	const unprepared = /@planted\/bare: not prepared, its package\.json has no publishConfig/;
	await refused(bare('bare', {}), unprepared);
	await refused(bare('bare', { publishConfig: {} }), unprepared);
	await refused(
		bare('empty', { publishConfig: { exports: { '.': './absent.js' } } }),
		/@planted\/empty: "exports" names no entry/
	);
	await refused(
		bare('unknown', { publishConfig: { exports: {}, include: { a: '{nope}/a' } } }),
		/publishConfig\.include: unknown id « nope »/
	);
	await refused(
		bare(
			'hole',
			{ publishConfig: { exports: { a: './i.js', b: './types/i.d.ts', c: './gone.json' } } },
			{ 'i.js': 'export const a = 1;\n' }
		),
		/@planted\/hole: exports name no file: \.\/gone\.json$/
	);
	await refused(
		bare(
			'broken',
			{ publishConfig: { exports: { '.': './i.ts' } } },
			{ 'i.ts': 'export const a: number = "no";\n' }
		),
		/tsc i\.ts --ignoreConfig --target ES2022 .* failed \(2\)\ni\.ts\(1,14\): error TS2322/
	);
	const data = (keep) => ({
		scripts: ['lib.js'],
		global: 'Lib',
		data: { script: 'data.js', global: 'DATA', keep }
	});
	const lib = { 'lib.js': 'var Lib = {};\n' };
	await refused(classic('k1', data({ none: true }), lib), /the data has no « none »/);
	await refused(
		classic('k2', data({ list: ['three'] }), lib),
		/« list » of the data has no « three »/
	);
	await refused(
		classic('k3', { scripts: ['lib.js'], global: 'Lib' }, { 'lib.js': 'var Other = {};\n' }),
		/the scripts define no Lib/
	);
}

/**
 * Both builds write in the staged package: removed under the slower one, its folder filled
 * again, and « directory not empty » hid what the first had said.
 */
async function aFailedBuildWaitsForTheOther() {
	const ended = path.join(work, 'slow-build-ended');
	const slow = path.join(work, 'slow-build.cjs');
	fs.writeFileSync(
		slow,
		`if (process.argv.includes('--removeComments')) {
			Atomics.wait(new Int32Array(new SharedArrayBuffer(4)), 0, 0, ${SLOWER_BUILD_MS});
			process.on('exit', () => require('node:fs').writeFileSync(${JSON.stringify(ended)}, ''));
		}`
	);
	const dir = plant('slow', {
		'package.json': manifest('slow', { publishConfig: { exports: { '.': './i.ts' } } }),
		'i.ts': 'export const a: number = "no";\n'
	});
	const kept = process.env.NODE_OPTIONS;
	process.env.NODE_OPTIONS = `${kept ?? ''} --require ${JSON.stringify(slow)}`;
	try {
		const out = fs.mkdtempSync(path.join(work, 'slow-out-'));
		await assert.rejects(Pack.packPackage(dir, out, { license, tree }), /error TS2322/);
		assert.ok(fs.existsSync(ended), 'the package was removed while a build still wrote in it');
	} finally {
		if (kept === undefined) delete process.env.NODE_OPTIONS;
		else process.env.NODE_OPTIONS = kept;
	}
}

function itsSmallRulesHold() {
	assert.deepEqual(Pack.exportTargets('./a'), ['./a']);
	assert.deepEqual(Pack.exportTargets({ a: './a', b: { c: './c', d: null } }), ['./a', './c']);
	for (const none of [null, undefined, 3]) assert.deepEqual(Pack.exportTargets(none), []);
	assert.deepEqual(Pack.fileTree(['a/b/c', 'a/d', 'e']), {
		a: { b: { c: true }, d: true },
		e: true
	});
	assert.equal(Pack.ownedFile('dir', 'a/{shared}', tree), path.join('dir', 'a/{shared}'));
	assert.equal(Pack.ownedFile('dir', 'x{shared}/a', tree), path.join('dir', 'x{shared}/a'));
	assert.equal(
		Pack.ownedFile('dir', '{shared}/a/b', tree),
		path.join(tree.root, 'shared-data', 'a/b')
	);
	assert.deepEqual([Pack.TYPES_DIR, Pack.DIST_DIR], ['types', 'dist']);
	assert.ok(fs.existsSync(Pack.npmCli()));
	const exists = fs.existsSync;
	fs.existsSync = () => false;
	try {
		assert.throws(() => Pack.npmCli(), /no npm beside Node: looked for .*npm-cli\.js and /);
	} finally {
		fs.existsSync = exists;
	}
}

/** The command on a tree whose git answers are planted. */
function theCommandPacksACleanTreeOnly() {
	const dir = plant('cli', {
		'package.json': manifest('cli', { publishConfig: { exports: { '.': './i.js' } } }),
		'i.js': 'export const a = 1;\n'
	});
	const stub = path.join(work, 'git.cjs');
	const run = (args, status = '') => {
		fs.writeFileSync(
			stub,
			`const childProcess = require('node:child_process');
const { promisify } = require('node:util');
const real = childProcess.execFile;
const fake = (...args) => real(...args);
fake[promisify.custom] = async (command, args, options) => {
	if (command !== 'git') return promisify(real)(command, args, options);
	const asked = args.join(' ');
	if (asked === 'status --porcelain') return { stdout: ${JSON.stringify(status)} };
	if (asked === 'rev-parse HEAD') return { stdout: '${'a'.repeat(40)}\\n' };
	throw new Error('unplanted git ' + asked);
};
childProcess.execFile = fake;
`
		);
		return spawnSync(process.execPath, ['--require', stub, SCRIPT, ...args], { encoding: 'utf8' });
	};
	const out = path.join(work, 'cli-out', 'deep');
	const done = run([dir, out]);
	assert.equal(done.status, 0, done.stderr);
	assert.equal(done.stdout, `${path.join(out, 'planted-cli-1.2.3.tgz')}\n`);
	const dirty = run([dir, out], ' M a\n');
	assert.equal(dirty.status, 1);
	assert.equal(dirty.stderr, 'pack-package: commit or discard these changes first:\nM a\n');
	for (const args of [[], [dir], [dir, out, 'more']]) {
		const usage = run(args);
		assert.equal(usage.status, 2, args.join(' '));
		assert.equal(usage.stderr, 'usage: pack-package.cjs <package folder> <output folder>\n');
	}
	assertSilentImport(SCRIPT);
}

process.exitCode = 1;
(async () => {
	fs.writeFileSync(license, 'the licence\n');
	itsSmallRulesHold();
	await aScriptPackageCarriesWhatItsUsersLoad();
	await aTypeScriptPackageIsCompiled();
	await classicScriptsBecomeOneModule();
	await whatItCannotPackIsRefused();
	await aFailedBuildWaitsForTheOther();
	theCommandPacksACleanTreeOnly();
	console.log('PASS package packing: what an installer receives, and what is refused');
	process.exitCode = 0;
})()
	.catch((error) => console.error(error))
	.finally(() => fs.rmSync(work, { recursive: true, force: true }));
