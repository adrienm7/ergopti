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
const products = require('../lib/product/products.cjs');
const { parseArgs } = require('../ci/drills/rename-drill.cjs');
const { drillTarget, fixedRoots } = require('../ci/drills/rename-drill-roots.cjs');
const { SCRIPT, drill } = require('./lib/rename-drill-fixture.cjs');
const { assertSilentImport } = require('./lib/silent-import.cjs');

const ROOT = repoPaths.REPO_ROOT;

const words = (call) => [path.basename(call.cmd), ...call.args].join(' ');
const gitOf = (call) =>
	[call.cmd, ...call.args.filter((arg) => !/^(-c|user\.|core\.)/.test(arg))].join(' ');
const linked = (done) =>
	assert.equal(
		fs.realpathSync(path.join(done.scratch, 'node_modules')),
		fs.realpathSync(path.join(ROOT, 'node_modules'))
	);

/** The anchors the drill would find, and literals that keep one of them. */
const movable = repoPaths.manifest.movable;
const served = movable.filter((id) =>
	repoPaths.rel(id).startsWith(`${repoPaths.rel('site.assets')}/`)
);

const first = (ids) => `Roots that move with the manifest alone: ${ids.join(', ')}`;
const STAYS = Object.entries(fixedRoots()).map(([id, why]) => `  stays: ${id} (${why})`);

function theReadyRootsAreListed(work) {
	const all = drill(work, ['--list']);
	assert.equal(all.status, 0, all.stderr);
	assert.equal(all.stdout, [first(movable), ...STAYS].join('\n') + '\n');
	assert.deepEqual(all.calls, []);
	const holder = movable[movable.length - 1];
	const spelled = `const at = '${repoPaths.rel(holder)}/a.js';\n`;
	const inside = drill(work, ['--list'], { files: { 'x.js': spelled } });
	assert.match(
		inside.stdout,
		new RegExp(`^  moves with its literals rewritten: ${holder} \\(\\d+ left\\)$`, 'm')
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
		'git init -q',
		'git add -Af',
		'git commit -q -m drill base'
	]);
	assert.ok(done.calls[4].args.includes('core.hooksPath=/dev/null'));
	assert.ok(done.calls[4].args.includes('user.email=drill@invalid'));
	const mover = path.join(done.scratch, repoPaths.rel('tools.maintainer', 'move-folder.cjs'));
	const plan = path.join(done.run, 'rename-drill-plan-77.json');
	assert.equal(
		lines[5],
		`${node} ${mover} --plan ${path.join(done.scratch, '..', path.basename(plan))} --apply --allow-remote-break`
	);
	const moved = done.calls[5].plan;
	assert.ok(!fs.existsSync(plan), 'the plan is no leftover beside the copy');
	assert.deepEqual(
		moved.map((entry) => entry.id),
		movable
	);
	assert.ok(moved.every((entry) => entry.to.includes('_77')));
	const gate = (file, ...args) =>
		[node, path.join(done.scratch, repoPaths.rel('tools.test', file)), ...args].join(' ');
	assert.deepEqual(lines.slice(6, 14), [
		gate('test-repo-path-literals.cjs', '--totals'),
		gate('test-product-name-literals.cjs', '--totals'),
		gate('test-move-folder.cjs'),
		gate('test-rename-product.cjs'),
		gate('test-source-identities.cjs'),
		gate('test-generators-registered.cjs'),
		gate('test-generator-output-ownership.cjs'),
		gate('test-i18n-product-placeholders.cjs')
	]);
	assert.deepEqual(done.calls.slice(14, 17).map(gitOf), [
		'git add -A -- . :(exclude)node_modules',
		'git commit -q -m drill moved',
		`git archive --format=tar -o ${path.join(work, 'moved.tar')} HEAD`
	]);
	assert.ok(served.length > 0);
	assert.equal(lines.length, 17);
	assert.match(done.stdout, new RegExp(`^Site build skipped: ${served.join(', ')} is served`, 'm'));
	assert.match(done.stdout, /^Rename drill passed: .+ -> zz_drill/m);
	assert.ok(done.stdout.includes(`$ git init -q\n`));
	linked(done);
	// A hook's Git variables stay out, and no argument passes through a shell.
	assert.ok(done.calls.every((call) => call.git === undefined && call.shell === false));
	assert.ok(
		!fs.existsSync(path.join(path.dirname(done.scratch), path.basename(done.calls[0].args[3])))
	);
	assert.equal(fs.readdirSync(done.scratch).filter((name) => name.endsWith('.tar')).length, 0);
}

function theBuildRunsWhenNoServedRootMoves(work) {
	// A layout whose movable roots lie outside the folder the site serves.
	const layout = JSON.stringify(require.resolve('../lib/repo-paths.cjs'));
	const extra =
		`{ const layout = require(${layout}); require.cache[${layout}].exports = { ...layout, ` +
		`rel: (id, ...rest) => (id === 'site.assets' ? 'elsewhere' : layout.rel(id, ...rest)) }; }\n`;
	const built = drill(work, [], { extra });
	assert.equal(built.status, 0, built.stderr);
	assert.equal(words(built.calls.at(-1)), 'npm run build');
	assert.doesNotMatch(built.stdout, /Site build skipped/);
	const skipped = drill(work, ['--skip-build'], { extra });
	assert.equal(skipped.status, 0, skipped.stderr);
	assert.ok(!skipped.calls.map(words).includes('npm run build'));
	// Without --emit nothing is committed after the move.
	assert.ok(!skipped.calls.map(gitOf).includes('git commit -q -m drill moved'));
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

const PWSH = 'pwsh -NoProfile -File';
const AHK = 'ahk.exe /ErrorStdOut tests/run_all.ahk';
const LUA = (os, ...args) => [os, ['lua5.4', 'tests/run.lua', ...args].join(' ')];
const JIT = (name) => ['linux', `luajit tests/run.lua --only ${name}`];
/** What each platform must run, as [folder the command starts in, command line]. */
const GATES = {
	folder: {
		windows: [
			['build', `${PWSH} windows/build_windows_nav_owner.ps1`],
			['build', `${PWSH} windows/build_windows_screen_vision.ps1`],
			['build', `${PWSH} windows/build_windows_script_assemblies.ps1`],
			['build', `${PWSH} windows/build_windows_network_pac.ps1 -Publish`],
			['windows', `${AHK} --dry-run`],
			['windows', `${AHK} --module=meta`]
		],
		macos: [LUA('macos', '--module=meta'), ['macos', 'swift build --package-path launcher']]
	},
	product: {
		linux: [JIT('legacy-folder-migration'), JIT('product-names-2026-12-17')],
		macos: [LUA('macos', '--only', 'legacy-folder-migration')],
		windows: [
			['windows', `${AHK} --only legacy folder`],
			['windows', `${AHK} --only product-names-2026-12-17`]
		]
	}
};

/** The folder a gate starts in, by the short name the table above gives it. */
function folderOf(name) {
	if (name === 'build') return repoPaths.rel('tools.build');
	const root = Object.keys(repoPaths.manifest.anchors).find((id) => id.endsWith('.windows'));
	return repoPaths.rel(`${root.split('.')[0]}.${name}`);
}

/** The commands of one platform's gates in the moved copy. */
function expectGates(done, gates, from) {
	const ran = done.calls.slice(from, from + gates.length);
	assert.deepEqual(
		ran.map((call) => [call.cwd, [call.cmd, ...call.args].join(' '), call.lua]),
		gates.map(([folder, line]) => [path.join(done.scratch, folderOf(folder)), line, 'lua5.4'])
	);
}

function aMovedTreeRunsOnlyItsPlatformGates(work) {
	const archive = path.join(work, 'tree.tar');
	fs.writeFileSync(archive, 'tar');
	for (const [product, table] of [
		[[], GATES.folder],
		[['--product'], GATES.product]
	])
		for (const [platform, gates] of Object.entries(table)) {
			const done = drill(work, ['--moved', archive, '--platform', platform, ...product], {
				env: { AHK: 'ahk.exe' }
			});
			assert.equal(done.status, 0, done.stderr);
			assert.deepEqual(done.calls.slice(1, 5).map(gitOf), [
				'git init -q',
				'git add -A',
				'git commit -q -m drill moved',
				'git update-ref refs/remotes/origin/dev HEAD'
			]);
			expectGates(done, gates, 5);
			linked(done);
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
	expectGates(inPlace, GATES.folder.macos, 14);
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
		'git init -q',
		'git add -Af',
		'git commit -q -m drill base',
		'git update-ref refs/remotes/origin/dev HEAD'
	]);
	const tool = (id, file, ...args) =>
		[node, path.join(done.scratch, repoPaths.rel(id, file)), ...args].join(' ');
	const gates = [
		['test-product-name-literals.cjs', '--totals'],
		['test-rename-product.cjs'],
		['test-source-identities.cjs'],
		['test-legacy-folder-names.cjs'],
		['test-log-file-names-single-source.cjs'],
		['test-repo-path-literals.cjs', '--totals'],
		['test-packaging-paths-exist.cjs'],
		['test-markdown-links.cjs'],
		['test-dev-tool-paths.cjs'],
		['test-menu-manifest.cjs'],
		['test-linux-package-layout.cjs'],
		['test-macos-bundle-payload.cjs'],
		['test-homebrew-cask.cjs'],
		['test-update-asset-signature.cjs'],
		['test-module-readmes.cjs'],
		['test-site-learn-content.cjs'],
		['test-gui-title-audit.cjs'],
		['test-generator-output-ownership.cjs']
	].map(([file, ...args]) => tool('tools.test', file, ...args));
	gates.unshift(
		tool('tools.maintainer', 'rename-product.cjs', '--product', 'app', '--name', name, '--apply')
	);
	gates.push(tool('tools.test', 'test-i18n-product-placeholders.cjs', '--expect-app', name));
	assert.deepEqual(lines.slice(6, 6 + gates.length), gates);
	const moved = 6 + gates.length;
	// The packages link must not leave the scratch tree dirty before the rename.
	const exclude = path.join(done.scratch, '.git', 'info', 'exclude');
	assert.equal(fs.readFileSync(exclude, 'utf8'), 'node_modules\n');
	expectGates(done, GATES.product.linux, moved);
	linked(done);
	assert.match(lines[0], /^git archive --format=tar -o .*rename-drill-head-\d+\.tar HEAD$/);
	const archived = done.calls[0].args[3];
	assert.ok(!fs.existsSync(path.join(path.dirname(done.scratch), path.basename(archived))));
	const after = moved + GATES.product.linux.length;
	assert.deepEqual(done.calls.slice(after).map(gitOf), [
		'git add -A',
		'git commit -q -m drill renamed',
		`git archive --format=tar -o ${emitted} HEAD`
	]);
	assert.match(done.stdout, new RegExp(`the application is now ${name} in the scratch copy\\.`));
	const plain = drill(work, ['--product']);
	assert.equal(plain.status, 0, plain.stderr);
	assert.equal(plain.calls.length, moved);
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

// The application's root and its Linux folder, found by role so no product name is written here.
const APP = Object.keys(repoPaths.manifest.anchors).find((id) => id.endsWith('.windows'));
const APP_ROOT = APP.split('.')[0];
const APP_LINUX = `${APP_ROOT}.linux`;

/** Each call of the mover: the roots of its plan, and its options after the common ones. */
const movesOf = (done) =>
	done.calls
		.filter((call) => call.plan)
		.map(({ plan, args }) => [
			plan.map(({ id }) => id),
			args.slice(args.indexOf('--allow-remote-break') + 1)
		]);

/** The roots at zero move first, alone, so that a reader which spells one again breaks. */
function theSpelledRootsMoveAfterTheOthers(work) {
	const [last, ...others] = [...movable].reverse();
	const files = { 'x.js': `const at = '${repoPaths.rel(last)}/a';\n` };
	const done = drill(work, ['--skip-build'], { files });
	assert.equal(done.status, 0, done.stderr);
	assert.deepEqual(movesOf(done), [
		[others.reverse(), ['--no-gen']],
		[[last], ['--rewrite-literals']]
	]);
	const at = done.calls.findIndex((call) => call.plan);
	assert.equal(gitOf(done.calls[at + 1]), 'git commit -q -m drill: roots at zero');
}

/** A literal or a climb in one file, and which roots it keeps from moving. */
function onlyRealLiteralsBlock(work) {
	const spelled = movable.map((id) => `const at = '${repoPaths.rel(id)}/a';`).join('\n');
	const names = ['x.md', `${path.posix.dirname(repoPaths.MANIFEST_REL)}/x.json`];
	names.push('a/package-lock.json', 'uv.lock', '.claude/x.js');
	const exempt = Object.fromEntries(names.map((name) => [name, spelled]));
	const untouched = drill(work, ['--list'], { files: exempt }).stdout;
	assert.equal(untouched.split('\n')[0], first(movable));
	const blocked = drill(work, [], { files: { 'x.js': spelled } });
	assert.equal(blocked.status, 0, blocked.stderr);
	assert.ok(blocked.stdout.startsWith(first(['(none)']) + '\n'));
	// Every root is spelled: one move, which rewrites the literals and regenerates.
	assert.deepEqual(movesOf(blocked), [[movable, ['--rewrite-literals']]]);
	// A climb out of its own root keeps that root, and no other, from moving.
	const home = repoPaths.rel(APP_ROOT);
	const climbing = drill(work, ['--list'], {
		files: { [`${home}/src/x.js`]: `require('${'../'.repeat(2)}x');\n` }
	});
	const rest = movable.filter((id) => id !== APP_ROOT).join(', ');
	assert.equal(climbing.stdout.split('\n')[0], first([rest]));
}

function theLayoutIsChecked(work) {
	const anchors = (more) =>
		`Object.assign(require(${JSON.stringify(require.resolve('../lib/repo-paths.cjs'))}).manifest.anchors, ${JSON.stringify(more)});\n`;
	const two = drill(work, ['--list'], { extra: anchors({ 'other.windows': '{tools}' }) });
	assert.notEqual(two.status, 0);
	assert.match(two.stderr, /Expected one \.windows driver anchor, found 2\./);
}

/** A layout without its Linux driver, and a name that is not one word. */
function theLinuxDriverAndTheNameAreRead(work) {
	const layout = JSON.stringify(require.resolve('../lib/repo-paths.cjs'));
	const without = drill(work, ['--list'], {
		extra: `delete require(${layout}).manifest.anchors[${JSON.stringify(APP_LINUX)}];\n`
	});
	assert.notEqual(without.status, 0);
	assert.match(without.stderr, /Expected one Linux driver anchor, found 0\./);
	const named = drill(work, ['--product'], {
		// The shared preload helper is already declared in the preload this test writes.
		extra: `require.cache[${JSON.stringify(require.resolve('../lib/product/products.cjs'))}] = { loaded: true, exports: { name: () => 'Ab+ 1c' } };\n`
	});
	assert.equal(named.status, 0, named.stderr);
	assert.match(named.stdout, /the application is now Cba in the scratch copy\./);
}

function theTargetsAreNamedAfterTheirRoot() {
	assert.match(drillTarget('tools.test', '9'), /\/zz_drill_tools_test_9$/);
	// Of two serving folders, the nearer one keeps the root published.
	const { public: served } = repoPaths.manifest;
	served.push({ url: 'x', from: APP_LINUX });
	try {
		const inside = Object.keys(repoPaths.ids).find((id) =>
			repoPaths.rel(id).startsWith(`${repoPaths.rel(APP_LINUX)}/`)
		);
		const target = drillTarget(inside, '9');
		assert.equal(path.posix.dirname(target), repoPaths.rel(APP_LINUX));
	} finally {
		served.pop();
	}
}

function aScratchFolderIsMadeWhenNoneIsGiven(work) {
	const temp = fs.mkdtempSync(path.join(work, 'runner-'));
	const done = drill(work, ['--product'], { env: { RUNNER_TEMP: temp }, given: false });
	assert.equal(done.status, 0, done.stderr);
	const [made] = fs.readdirSync(temp);
	assert.match(made, /^rename-drill-/);
	assert.equal(done.calls[1].cwd, path.join(temp, made));
	// Outside a runner, the temporary folder of the host is used.
	const host = fs.mkdtempSync(path.join(work, 'host-'));
	const env = { RUNNER_TEMP: '', TMPDIR: host, TEMP: host, TMP: host };
	const local = drill(work, ['--product'], { env, given: false });
	assert.equal(local.status, 0, local.stderr);
	const [own] = fs
		.readdirSync(host)
		.filter((name) => fs.statSync(path.join(host, name)).isDirectory());
	assert.equal(local.calls[1].cwd, path.join(host, own));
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
	onlyRealLiteralsBlock(work);
	theSpelledRootsMoveAfterTheOthers(work);
	theLayoutIsChecked(work);
	theLinuxDriverAndTheNameAreRead(work);
	theTargetsAreNamedAfterTheirRoot();
	aScratchFolderIsMadeWhenNoneIsGiven(work);
	console.log('PASS rename drill: the commands it chains in each mode, and what stops it');
} finally {
	fs.rmSync(work, { recursive: true, force: true });
}
