// tools/test/test-ci-rename-drill-command.cjs

/**
 * ==============================================================================
 * MODULE: Rename Drill Command Test
 * DESCRIPTION:
 * Runs the drill with its child processes recorded instead of run, over a
 * planted list of scanned files, and reads the commands it would chain.
 *
 * ROOT CAUSE ENCODED:
 * Only the drill's target paths were tested, so a gate dropped from its chain,
 * or a failed one ignored, would leave a green job that proved nothing.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const childProcess = require('node:child_process');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const repoPaths = require('../lib/repo-paths.cjs');
const products = require('../lib/products.cjs');
const { PLATFORM_GATES, PRODUCT_PLATFORM_GATES, parseArgs } = require('../ci/rename-drill.cjs');
const { preloadPatch } = require('./lib/preload-patch.cjs');
const { assertSilentImport } = require('./lib/silent-import.cjs');

const SCRIPT = require.resolve('../ci/rename-drill.cjs');
const ROOT = repoPaths.REPO_ROOT;
const GENERATORS = require.resolve('../build/generators.cjs');

/** Records every command and stands in for the archive and the extraction. */
const FAKE_SPAWN = `(() => {
	const fs = require('node:fs');
	const path = require('node:path');
	const real = require('node:child_process').spawnSync;
	return { spawnSync: (cmd, args, options) => {
		// Only the drill's own commands inherit the console; the generators read Git.
		if (options?.stdio !== 'inherit') return real(cmd, args, options);
		fs.appendFileSync(process.env.DRILL_LOG, JSON.stringify({ cmd, args, cwd: options.cwd, lua: options.env.LUA }) + '\\n');
		if (args[0] === 'archive') fs.writeFileSync(args[args.indexOf('-o') + 1], 'tar');
		if (cmd === 'tar') {
			const manifest = path.join(options.cwd, ${JSON.stringify(repoPaths.MANIFEST_REL)});
			fs.mkdirSync(path.dirname(manifest), { recursive: true });
			fs.copyFileSync(path.join(${JSON.stringify(ROOT)}, ${JSON.stringify(repoPaths.MANIFEST_REL)}), manifest);
		}
		const call = [cmd, ...args].join(' ');
		if (process.env.DRILL_FAIL && call.includes(process.env.DRILL_FAIL)) return { status: 3 };
		if (process.env.DRILL_BROKEN && call.includes(process.env.DRILL_BROKEN)) return { error: new Error('spawn ENOENT') };
		return { status: 0 };
	} };
})()`;

/** Runs the drill; `files` maps each scanned file to its text. */
function drill(work, args, { files = {}, env = {} } = {}) {
	const run = fs.mkdtempSync(path.join(work, 'run-'));
	const log = path.join(run, 'calls');
	const preload = path.join(run, 'preload.cjs');
	fs.writeFileSync(
		preload,
		`Object.assign(require('node:child_process'), ${FAKE_SPAWN});\n` +
			// Listing every generated file reads the whole checkout, and the planted list replaces the scan.
			`require.cache[${JSON.stringify(GENERATORS)}] = { loaded: true, exports: { allOutputs: () => [] } };\n` +
			preloadPatch([
				[
					require.resolve('../lib/literal-ratchet.cjs'),
					`{ scannedFiles: () => ${JSON.stringify(Object.keys(files))}, readText: (file) => (${JSON.stringify(files)})[file] }`
				]
			])
	);
	const scratch = path.join(run, 'scratch');
	const done = childProcess.spawnSync(
		process.execPath,
		['--require', preload, SCRIPT, ...args, '--scratch', scratch],
		{
			encoding: 'utf8',
			env: { ...process.env, GITHUB_RUN_ID: '', AHK: '', DRILL_LOG: log, ...env }
		}
	);
	const calls = fs.existsSync(log)
		? fs
				.readFileSync(log, 'utf8')
				.trim()
				.split('\n')
				.map((line) => JSON.parse(line))
		: [];
	return { ...done, calls, scratch, run };
}

const words = (call) => [path.basename(call.cmd), ...call.args].join(' ');
const gitOf = (call) => call.args.filter((arg) => !/^(-c|user\.|core\.)/.test(arg)).join(' ');

/** The anchors the drill would find, and literals that keep one of them. */
const movable = repoPaths.manifest.movable;
const served = movable.filter((id) =>
	repoPaths.rel(id).startsWith(`${repoPaths.rel('site.assets')}/`)
);

function theReadyRootsAreListed(work) {
	const all = drill(work, ['--list']);
	assert.equal(all.status, 0, all.stderr);
	assert.equal(all.stdout, `Movable roots ready for the drill: ${movable.join(', ')}\n`);
	assert.deepEqual(all.calls, []);
	const holder = movable[movable.length - 1];
	const spelled = `const at = '${repoPaths.rel(holder)}/a.js';\n`;
	const inside = drill(work, ['--list'], { files: { 'x.js': spelled } });
	assert.match(
		inside.stdout,
		new RegExp(`^  not yet: ${holder} \\(\\d+ literal\\(s\\) left\\)$`, 'm')
	);
	assert.doesNotMatch(inside.stdout.split('\n')[0], new RegExp(`(: |, )${holder}(,|$)`));
}

function aFolderMoveRunsEveryGate(work) {
	const done = drill(work, ['--emit', path.join(work, 'moved.tar')], {
		env: { GITHUB_RUN_ID: '77' }
	});
	assert.equal(done.status, 0, done.stderr);
	const lines = done.calls.map(words);
	const node = path.basename(process.execPath);
	const at = (start) => lines.findIndex((line) => line.startsWith(start));
	assert.match(lines[0], /^git archive --format=tar -o .*rename-drill-head-\d+\.tar HEAD$/);
	assert.equal(done.calls[0].cwd, ROOT);
	assert.match(lines[1], /^tar -xf rename-drill-\d+\.tar$/);
	assert.deepEqual(done.calls.slice(2, 5).map(gitOf), [
		'init -q',
		'add -A',
		'commit -q -m drill base'
	]);
	assert.ok(done.calls[4].args.includes('core.hooksPath=/dev/null'));
	assert.ok(done.calls[4].args.includes('user.email=drill@invalid'));
	const mover = path.join(done.scratch, repoPaths.rel('tools.maintainer', 'move-folder.cjs'));
	const plan = path.join(done.run, 'rename-drill-plan-77.json');
	assert.equal(
		lines[5],
		`${node} ${mover} --plan ${path.join(done.scratch, '..', path.basename(plan))} --apply --allow-remote-break`
	);
	const moved = JSON.parse(fs.readFileSync(plan, 'utf8'));
	assert.deepEqual(
		moved.map((entry) => entry.id),
		movable
	);
	assert.ok(moved.every((entry) => entry.to.endsWith('_77')));
	const gate = (file, ...args) =>
		[node, path.join(done.scratch, repoPaths.rel('tools.test', file)), ...args].join(' ');
	assert.deepEqual(lines.slice(6, 13), [
		gate('test-repo-path-literals.cjs', '--totals'),
		gate('test-product-name-literals.cjs', '--totals'),
		gate('test-move-folder.cjs'),
		gate('test-rename-product.cjs'),
		gate('test-generators-registered.cjs'),
		gate('test-generator-output-ownership.cjs'),
		gate('test-i18n-product-placeholders.cjs')
	]);
	assert.deepEqual(done.calls.slice(13, 16).map(gitOf), [
		'add -A -- . :(exclude)node_modules',
		'commit -q -m drill moved',
		`archive --format=tar -o ${path.join(work, 'moved.tar')} HEAD`
	]);
	assert.ok(served.length > 0);
	assert.equal(lines.length, 16);
	assert.match(done.stdout, new RegExp(`^Site build skipped: ${served.join(', ')} is served`, 'm'));
	assert.match(done.stdout, /^Rename drill passed: .+ -> zz_drill/m);
	assert.ok(done.stdout.includes(`$ git init -q\n`));
	assert.ok(fs.lstatSync(path.join(done.scratch, 'node_modules')).isSymbolicLink());
	assert.ok(
		!fs.existsSync(path.join(path.dirname(done.scratch), path.basename(done.calls[0].args[3])))
	);
	assert.equal(fs.readdirSync(done.scratch).filter((name) => name.endsWith('.tar')).length, 0);
}

function theBuildRunsWhenNoServedRootMoves(work) {
	const files = Object.fromEntries(
		served.map((id, index) => [`x${index}.js`, `const at = '${repoPaths.rel(id)}/a';\n`])
	);
	const built = drill(work, [], { files });
	assert.equal(built.status, 0, built.stderr);
	assert.equal(words(built.calls.at(-1)), 'npm run build');
	assert.doesNotMatch(built.stdout, /Site build skipped/);
	const skipped = drill(work, ['--skip-build'], { files });
	assert.ok(!skipped.calls.map(words).includes('npm run build'));
	// Without --emit nothing is committed after the move.
	assert.ok(!skipped.calls.map(gitOf).includes('commit -q -m drill moved'));
}

function aFailedCommandStopsTheDrill(work) {
	const failed = drill(work, [], { env: { DRILL_FAIL: 'move-folder' } });
	assert.equal(failed.status, 1);
	assert.match(failed.stderr, /move-folder\.cjs --plan .* failed with status 3\./);
	assert.equal(failed.calls.length, 6);
	const broken = drill(work, [], { env: { DRILL_BROKEN: 'archive' } });
	assert.match(broken.stderr, /spawn ENOENT/);
	assert.equal(broken.calls.length, 1);
}

/** The commands of one platform's gates in the moved copy. */
function expectGates(done, gates, from) {
	const ran = done.calls.slice(from, from + gates.length);
	assert.deepEqual(
		ran.map((call) => [call.cwd, call.cmd, call.args, call.lua]),
		gates.map(([id, command, args]) => [
			path.join(done.scratch, repoPaths.rel(id)),
			command === '{ahk}' ? 'ahk.exe' : command,
			args,
			'lua5.4'
		])
	);
}

function aMovedTreeRunsOnlyItsPlatformGates(work) {
	const archive = path.join(work, 'tree.tar');
	fs.writeFileSync(archive, 'tar');
	for (const [product, table] of [
		[[], PLATFORM_GATES],
		[['--product'], PRODUCT_PLATFORM_GATES]
	])
		for (const [platform, gates] of Object.entries(table)) {
			const done = drill(work, ['--moved', archive, '--platform', platform, ...product], {
				env: { AHK: 'ahk.exe' }
			});
			assert.equal(done.status, 0, done.stderr);
			assert.deepEqual(done.calls.slice(1, 5).map(gitOf), [
				'init -q',
				'add -A',
				'commit -q -m drill moved',
				'update-ref refs/remotes/origin/dev HEAD'
			]);
			expectGates(done, gates, 5);
			assert.equal(done.calls.length, 5 + gates.length);
			assert.ok(
				done.stdout.endsWith(`Rename drill passed the ${platform} gates in the moved tree.\n`)
			);
		}
	const nothing = drill(work, ['--moved', archive, '--platform', 'windows']);
	assert.equal(nothing.status, 1);
	assert.match(nothing.stderr, /Set AHK to the AutoHotkey64\.exe path for the Windows gates\./);
	const inPlace = drill(work, ['--platform', 'macos']);
	assert.equal(inPlace.status, 0, inPlace.stderr);
	expectGates(inPlace, PLATFORM_GATES.macos, 13);
}

function aProductRenameRunsItsGates(work) {
	const emitted = path.join(work, 'renamed.tar');
	const done = drill(work, ['--product', '--platform', 'linux', '--emit', emitted]);
	assert.equal(done.status, 0, done.stderr);
	const lines = done.calls.map(words);
	const node = path.basename(process.execPath);
	const reversed = [...products.name('app', 'display').toLowerCase()]
		.reverse()
		.join('')
		.replace(/[^a-z]/g, '');
	const name = reversed[0].toUpperCase() + reversed.slice(1);
	assert.deepEqual(done.calls.slice(2, 6).map(gitOf), [
		'init -q',
		'add -A',
		'commit -q -m drill base',
		'update-ref refs/remotes/origin/dev HEAD'
	]);
	const tool = (id, file, ...args) =>
		[node, path.join(done.scratch, repoPaths.rel(id, file)), ...args].join(' ');
	assert.deepEqual(lines.slice(6, 13), [
		tool(
			'tools.maintainer',
			'rename-product.cjs',
			'--product',
			'app',
			'--set',
			`display=${name}`,
			'--set',
			`file_stem=${name}`,
			'--set',
			`folder=${name.toLowerCase()}`,
			'--apply'
		),
		tool('tools.test', 'test-product-name-literals.cjs', '--totals'),
		tool('tools.test', 'test-rename-product.cjs'),
		tool('tools.test', 'test-legacy-folder-names.cjs'),
		tool('tools.test', 'test-log-file-names-single-source.cjs'),
		tool('tools.test', 'test-generator-output-ownership.cjs'),
		tool('tools.test', 'test-i18n-product-placeholders.cjs', '--expect-app', name)
	]);
	expectGates(done, PRODUCT_PLATFORM_GATES.linux, 13);
	const after = 13 + PRODUCT_PLATFORM_GATES.linux.length;
	assert.deepEqual(done.calls.slice(after).map(gitOf), [
		'add -A -- . :(exclude)node_modules',
		'commit -q -m drill renamed',
		`archive --format=tar -o ${emitted} HEAD`
	]);
	assert.match(done.stdout, new RegExp(`the application is now ${name} in the scratch copy\\.`));
	const plain = drill(work, ['--product']);
	assert.equal(plain.calls.length, 13);
}

function theArgumentsAreClosed(work) {
	assert.deepEqual(parseArgs([]), {
		scratch: null,
		build: true,
		list: false,
		platform: null,
		emit: null,
		moved: null,
		product: null
	});
	assert.throws(() => parseArgs(['--amend']), /^Error: Unknown argument --amend\.$/);
	assert.throws(
		() => parseArgs(['--platform', 'linux']),
		/^Error: --platform linux has no folder gates\.$/
	);
	assert.equal(parseArgs(['--platform', 'linux', '--product']).platform, 'linux');
	const full = drill(work, []);
	fs.writeFileSync(path.join(full.scratch, 'x'), '');
	const again = childProcess.spawnSync(
		process.execPath,
		[SCRIPT, '--product', '--scratch', full.scratch],
		{
			encoding: 'utf8'
		}
	);
	assert.equal(again.status, 1);
	assert.match(again.stderr, /scratch is not empty\./);
	assertSilentImport(SCRIPT);
}

const work = fs.mkdtempSync(path.join(os.tmpdir(), 'drill-command-'));
try {
	theReadyRootsAreListed(work);
	aFolderMoveRunsEveryGate(work);
	theBuildRunsWhenNoServedRootMoves(work);
	aFailedCommandStopsTheDrill(work);
	aMovedTreeRunsOnlyItsPlatformGates(work);
	aProductRenameRunsItsGates(work);
	theArgumentsAreClosed(work);
	console.log('PASS rename drill: the commands it chains in each mode, and what stops it');
} finally {
	fs.rmSync(work, { recursive: true, force: true });
}
