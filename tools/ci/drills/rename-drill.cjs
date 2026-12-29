// tools/ci/drills/rename-drill.cjs

/**
 * ==============================================================================
 * MODULE: Rename Drill
 * DESCRIPTION:
 * Proves on every CI run that the repository survives a folder move (restructure
 * plan section 1.8): exports HEAD to a scratch folder, makes it a Git
 * repository, moves every movable root to a throwaway place with
 * tools/maintainer/move-folder.cjs, regenerates, then runs the path ratchet, the
 * site build and a fast subset of Node gates in the scratch copy.
 *
 * TWO WAYS TO MOVE:
 * A root that no file outside the literal holders spells moves with the
 * manifest alone: a reader that spells it again breaks here. The others move as
 * the mover moves them for good, with --rewrite-literals; until 2026-12-29 the
 * drill left them out, so the largest one, the application, was never moved.
 * A root that cannot move by itself is listed with its reason (fixedRoots).
 *
 * PLATFORM GATES:
 * `--platform windows` also builds the native helpers with the PowerShell
 * build scripts and loads and runs the AutoHotkey suite's fast subset in the
 * moved copy; `--platform macos` runs the Lua meta group and `swift build` of
 * the native launcher there. Some generators need Linux tools (the pinned
 * Debian makensis), so the rename-drill workflow moves on Linux,
 * keeps the moved tree with `--emit <tar>`, and the Windows and macOS jobs
 * run their gates in it with `--moved <tar>`: a move that only Windows or
 * macOS code notices fails too.
 *
 * PRODUCT RENAME (`--product`, maintainer decision 2026-12-16): the
 * same scratch copy, but the application is renamed instead of a folder:
 * the product rename tool gives every field a dummy name (the current display
 * name reversed, so no file can spell it) and regenerates, then the product gates run (the
 * ratchets, the folder and log-name gates, the rename tool's own test) and,
 * per OS, the folder-migration tests, which must move the folders of the
 * replaced name with no other edit.
 *
 * USAGE: node tools/ci/drills/rename-drill.cjs [--scratch <dir>] [--skip-build] [--list]
 *                                       [--product]
 *                                       [--platform windows|macos] [--emit <tar>]
 *        (the same script) --moved <tar> --platform windows|macos
 * ==============================================================================
 */

'use strict';

// A hook's GIT_DIR / GIT_INDEX_FILE must not reach the moved tree's git calls.
require('../../test/lib/isolated-git-env.cjs').isolateProcessGitEnv();

const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { spawnSync } = require('node:child_process');
const repoPaths = require('../../lib/repo-paths.cjs');
const { scannedFiles, readText } = require('../../lib/quality/literal-ratchet.cjs');
const { makeCounter } = require('../../test/test-repo-path-literals.cjs');
const { allOutputs } = require('../../build/generators.cjs');

/** The Node gates run in the moved copy: fast, and each reads the manifest. */
const FAST_SUBSET = [
	// Moved files change their baseline keys, so the ratchets compare totals.
	['tools.test', 'test-repo-path-literals.cjs', '--totals'],
	['tools.test', 'test-product-name-literals.cjs', '--totals'],
	['tools.test', 'test-move-folder.cjs'],
	['tools.test', 'test-rename-product.cjs'],
	['tools.test', 'test-generators-registered.cjs'],
	['tools.test', 'test-generator-output-ownership.cjs'],
	// The translations name the products through placeholders, so the renamed
	// manifest alone renames every shown text (maintainer decision 2026-12-17).
	['tools.test', 'test-i18n-product-placeholders.cjs']
];

/**
 * The anchor id of one OS driver, found by its role so the product name stays
 * out of this file.
 * @param {string} os windows or macos.
 * @returns {string}
 */
function driverId(os) {
	const found = Object.keys(repoPaths.manifest.anchors).filter((id) => id.endsWith(`.${os}`));
	if (found.length !== 1)
		throw new Error(`Expected one .${os} driver anchor, found ${found.length}.`);
	return found[0];
}

/**
 * The gates each platform runs in the moved copy, as [cwd id, command, args]
 * with ids resolved against the moved copy's manifest. `{ahk}` is the
 * AutoHotkey interpreter of the AHK environment variable.
 */
const PLATFORM_GATES = {
	windows: [
		['tools.build', 'pwsh', ['-NoProfile', '-File', 'build_windows_nav_owner.ps1']],
		['tools.build', 'pwsh', ['-NoProfile', '-File', 'build_windows_screen_vision.ps1']],
		['tools.build', 'pwsh', ['-NoProfile', '-File', 'build_windows_script_assemblies.ps1']],
		['tools.build', 'pwsh', ['-NoProfile', '-File', 'build_windows_network_pac.ps1', '-Publish']],
		// Every #Include resolves and every test registers, then the source-scanning group runs.
		[driverId('windows'), '{ahk}', ['/ErrorStdOut', 'tests/run_all.ahk', '--dry-run']],
		[driverId('windows'), '{ahk}', ['/ErrorStdOut', 'tests/run_all.ahk', '--module=meta']]
	],
	macos: [
		[driverId('macos'), 'lua5.4', ['tests/run.lua', '--module=meta']],
		[driverId('macos'), 'swift', ['build', '--package-path', 'launcher']]
	]
};

/**
 * The anchor id of the Linux driver: the .linux anchor beside the Windows
 * driver (the layout has a .linux anchor of its own).
 * @returns {string}
 */
function linuxDriverId() {
	const parent = path.posix.dirname(repoPaths.rel(driverId('windows')));
	const found = Object.keys(repoPaths.manifest.anchors).filter(
		(id) => id.endsWith('.linux') && repoPaths.rel(id) === `${parent}/linux`
	);
	if (found.length !== 1)
		throw new Error(`Expected one Linux driver anchor, found ${found.length}.`);
	return found[0];
}

/** The Node gates run after a product rename: each reads the renamed manifest. */
const PRODUCT_FAST_SUBSET = [
	['tools.test', 'test-product-name-literals.cjs', '--totals'],
	['tools.test', 'test-rename-product.cjs'],
	['tools.test', 'test-legacy-folder-names.cjs'],
	['tools.test', 'test-log-file-names-single-source.cjs'],
	// Every reader of the repository's paths, of the renamed files and of the pins
	// a rename carries along: the paths it broke went unseen until 2026-12-25.
	['tools.test', 'test-repo-path-literals.cjs', '--totals'],
	['tools.test', 'test-packaging-paths-exist.cjs'],
	['tools.test', 'test-markdown-links.cjs'],
	['tools.test', 'test-dev-tool-paths.cjs'],
	['tools.test', 'test-menu-manifest.cjs'],
	['tools.test', 'test-linux-package-layout.cjs'],
	['tools.test', 'test-macos-bundle-payload.cjs'],
	['tools.test', 'test-homebrew-cask.cjs'],
	['tools.test', 'test-update-asset-signature.cjs'],
	['tools.test', 'test-module-readmes.cjs'],
	['tools.test', 'test-site-learn-content.cjs'],
	['tools.test', 'test-gui-title-audit.cjs'],
	['tools.test', 'test-generator-output-ownership.cjs']
];

/**
 * The folder-migration tests of each OS after a product rename, as
 * [cwd id, command, args]; they derive every name, so they must pass with the
 * dummy name and move the folders of the replaced one.
 */
const PRODUCT_PLATFORM_GATES = {
	linux: [
		[linuxDriverId(), 'luajit', ['tests/run.lua', '--only', 'legacy-folder-migration']],
		[linuxDriverId(), 'luajit', ['tests/run.lua', '--only', 'product-names-2026-12-17']]
	],
	macos: [[driverId('macos'), 'lua5.4', ['tests/run.lua', '--only', 'legacy-folder-migration']]],
	windows: [
		[
			driverId('windows'),
			'{ahk}',
			['/ErrorStdOut', 'tests/run_all.ahk', '--only', 'legacy folder']
		],
		[
			driverId('windows'),
			'{ahk}',
			['/ErrorStdOut', 'tests/run_all.ahk', '--only', 'product-names-2026-12-17']
		]
	]
};

function parseArgs(argv) {
	const opts = {
		scratch: null,
		build: true,
		list: false,
		platform: null,
		emit: null,
		moved: null,
		product: null
	};
	for (let i = 0; i < argv.length; i++) {
		if (argv[i] === '--scratch') opts.scratch = path.resolve(argv[++i]);
		else if (argv[i] === '--skip-build') opts.build = false;
		else if (argv[i] === '--list') opts.list = true;
		else if (argv[i] === '--emit') opts.emit = path.resolve(argv[++i]);
		else if (argv[i] === '--moved') opts.moved = path.resolve(argv[++i]);
		else if (argv[i] === '--product') opts.product = true;
		else if (argv[i] === '--platform') {
			opts.platform = argv[++i];
			if (
				!Object.hasOwn(PLATFORM_GATES, opts.platform) &&
				!Object.hasOwn(PRODUCT_PLATFORM_GATES, opts.platform)
			)
				throw new Error(
					`--platform must be one of ${[...new Set([...Object.keys(PLATFORM_GATES), ...Object.keys(PRODUCT_PLATFORM_GATES)])].join(', ')}.`
				);
		} else throw new Error(`Unknown argument ${argv[i]}.`);
	}
	if (opts.moved && !opts.platform) throw new Error('--moved needs --platform.');
	if (opts.moved && opts.emit) throw new Error('--moved and --emit exclude each other.');
	const gates = opts.product ? PRODUCT_PLATFORM_GATES : PLATFORM_GATES;
	if (opts.platform && !Object.hasOwn(gates, opts.platform))
		throw new Error(
			`--platform ${opts.platform} has no ${opts.product ? 'product' : 'folder'} gates.`
		);
	return opts;
}

/**
 * Runs the platform gates in the moved copy, each from the folder its id now
 * names there.
 * @param {string} scratch Absolute path of the moved copy.
 * @param {string} platform A key of PLATFORM_GATES.
 */
function runPlatformGates(scratch, platform, gates = PLATFORM_GATES) {
	const manifest = JSON.parse(fs.readFileSync(path.join(scratch, repoPaths.MANIFEST_REL), 'utf8'));
	const moved = repoPaths.resolveIds(manifest);
	for (const [id, command, args] of gates[platform]) {
		let cmd = command;
		if (cmd === '{ahk}') {
			cmd = process.env.AHK;
			if (!cmd) throw new Error('Set AHK to the AutoHotkey64.exe path for the Windows gates.');
		}
		run(path.join(scratch, moved[id]), cmd, args, { LUA: 'lua5.4' });
	}
}

/**
 * The movable roots nothing outside the literal holders spells any more: no
 * literal of the root or of an anchor inside it, and no hop out of it.
 * @returns {{ready: string[], blocked: Record<string, number>}}
 */
function readyRoots() {
	const { manifest, ids } = repoPaths;
	const files = scannedFiles({
		exemptGlobs: [
			`${path.posix.dirname(repoPaths.MANIFEST_REL)}/**`,
			...manifest.literal_holders,
			...manifest.history,
			'**/package-lock.json',
			'uv.lock',
			'.claude/**'
		],
		exemptFiles: allOutputs()
	});
	const texts = files.map((f) => [f, readText(f)]).filter(([, t]) => t !== null);
	const rootValues = Object.keys(manifest.roots).map((id) => ids[id]);
	const ready = [];
	const blocked = {};
	for (const id of manifest.movable) {
		const root = ids[id];
		const values = Object.values(ids).filter((v) => v === root || v.startsWith(`${root}/`));
		const count = makeCounter(values, rootValues, manifest.independent_projects);
		let total = 0;
		for (const [file, text] of texts) {
			const counts = count(file, text);
			// A hop only matters when it leaves this root.
			if (!file.startsWith(`${root}/`)) delete counts.hop;
			total += Object.values(counts).reduce((a, b) => a + b, 0);
		}
		if (total === 0) ready.push(id);
		else blocked[id] = total;
	}
	return { ready, blocked };
}

// The roots a tool looks for by name, or that only hold modules, each with its reason.
const FIXED_BY_NAME = {
	tools: 'its files find the repository root by their depth, and package.json names it',
	docs: 'GitHub and the package readers look for this folder by name',
	github: 'GitHub reads its workflows and actions in this folder only',
	agents: 'the coding agents look for their skills in this folder only',
	packages: 'it only holds modules, whose folders are their names'
};

/**
 * The roots that cannot move by themselves, each with its reason.
 * @returns {Record<string, string>}
 */
function fixedRoots() {
	const fixed = {};
	for (const id of Object.keys(repoPaths.manifest.roots)) {
		if (repoPaths.manifest.movable.includes(id)) continue;
		const root = repoPaths.rel(id);
		if (fs.existsSync(repoPaths.abs(id, 'module.json')))
			fixed[id] = 'its folder is the name of the module';
		else if (/\/src\/[a-z]+$/.test(root) && fs.existsSync(repoPaths.abs(id, '../../module.json')))
			fixed[id] = 'the module template fixes the place of its code';
		else if (Object.hasOwn(FIXED_BY_NAME, id)) fixed[id] = FIXED_BY_NAME[id];
		else
			throw new Error(`${id} (${root}) is neither movable in the manifest nor fixed for a reason.`);
	}
	return fixed;
}

/**
 * The throwaway path a root moves to. A root the public map serves moves
 * inside the folder that serves it, so it stays published (at a new URL) and
 * the generators that derive its URLs from the map still resolve it; any other
 * root keeps its own name in a throwaway folder, since the application's folder is
 * the application's name. A module root never moves: its folder is its name.
 * @param {string} id A movable root id.
 * @param {string} suffix The run's unique suffix.
 * @returns {string} Repository-relative target path.
 */
function drillTarget(id, suffix) {
	const name = `zz_drill_${id.replace(/\W/g, '_')}_${suffix}`;
	const root = repoPaths.rel(id);
	// A module's folder is its name (the module manifest check): moving it renames
	// the npm package, which is a module rename, not a path move.
	if (fs.existsSync(path.join(repoPaths.REPO_ROOT, root, 'module.json')))
		throw new Error(
			`${id} (${root}) is a module root; remove it from the manifest's movable list.`
		);
	const servers = repoPaths.manifest.public
		.map((entry) => repoPaths.rel(entry.from))
		.filter((from) => root.startsWith(`${from}/`))
		.sort((a, b) => b.length - a.length);
	return servers.length
		? `${servers[0]}/${name}`
		: `zz_drill_${suffix}/${path.posix.basename(root)}`;
}

function run(cwd, cmd, args, env = {}) {
	console.log(`$ ${cmd} ${args.join(' ')}`);
	const result = spawnSync(cmd, args, {
		cwd,
		stdio: 'inherit',
		env: { ...process.env, ...env },
		shell: false
	});
	if (result.error) throw result.error;
	if (result.status !== 0)
		throw new Error(`${cmd} ${args.join(' ')} failed with status ${result.status}.`);
}

/** The committer of the scratch repositories, without the checkout's hooks. */
const DRILL_IDENT = [
	'-c',
	'user.name=Rename drill',
	'-c',
	'user.email=drill@invalid',
	'-c',
	'core.hooksPath=/dev/null'
];

/**
 * An empty scratch folder: the one given, or a fresh temporary one.
 * @param {string|null} given --scratch value.
 * @returns {string} Absolute path.
 */
function emptyScratch(given) {
	const scratch =
		given || fs.mkdtempSync(path.join(process.env.RUNNER_TEMP || os.tmpdir(), 'rename-drill-'));
	fs.mkdirSync(scratch, { recursive: true });
	if (fs.readdirSync(scratch).length) throw new Error(`${scratch} is not empty.`);
	return scratch;
}

/**
 * Extracts a tar into the scratch folder. tar reads it by a bare name from
 * there: GNU tar, first on PATH under Git for Windows, takes the "C:" of an
 * absolute Windows path for a remote host.
 * @param {string} archive Absolute path of the tar, outside the scratch folder.
 * @param {string} scratch Absolute path of the empty scratch folder.
 */
function extractInto(archive, scratch) {
	const name = `rename-drill-${process.pid}.tar`;
	fs.copyFileSync(archive, path.join(scratch, name));
	run(scratch, 'tar', ['-xf', name]);
	fs.rmSync(path.join(scratch, name));
}

/** Shares the checkout's installed packages with a copy instead of a second npm ci. */
function linkPackages(scratch) {
	fs.symlinkSync(
		path.join(repoPaths.REPO_ROOT, 'node_modules'),
		path.join(scratch, 'node_modules'),
		'junction'
	);
}

function main() {
	const opts = parseArgs(process.argv.slice(2));
	if (opts.moved) {
		// The tree a Linux drill moved and regenerated: only this OS's gates run.
		const scratch = emptyScratch(opts.scratch);
		extractInto(opts.moved, scratch);
		// The gates read Git as in a checkout: one commit, with origin/dev on it,
		// so the history checks see no new commit instead of no repository.
		run(scratch, 'git', ['init', '-q']);
		run(scratch, 'git', ['add', '-A']);
		run(scratch, 'git', [...DRILL_IDENT, 'commit', '-q', '-m', 'drill moved']);
		run(scratch, 'git', ['update-ref', 'refs/remotes/origin/dev', 'HEAD']);
		linkPackages(scratch);
		runPlatformGates(
			scratch,
			opts.platform,
			opts.product ? PRODUCT_PLATFORM_GATES : PLATFORM_GATES
		);
		console.log(`Rename drill passed the ${opts.platform} gates in the moved tree.`);
		return;
	}
	if (opts.product) {
		productDrill(opts);
		return;
	}
	const { ready, blocked } = readyRoots();
	console.log(`Roots that move with the manifest alone: ${ready.join(', ') || '(none)'}`);
	for (const [id, n] of Object.entries(blocked))
		console.log(`  moves with its literals rewritten: ${id} (${n} left)`);
	for (const [id, why] of Object.entries(fixedRoots())) console.log(`  stays: ${id} (${why})`);
	if (opts.list) return;

	const scratch = emptyScratch(opts.scratch);
	const root = repoPaths.REPO_ROOT;
	// git archive writes exactly the tracked tree of HEAD.
	const archive = path.join(path.dirname(scratch), `rename-drill-head-${process.pid}.tar`);
	run(root, 'git', ['archive', '--format=tar', '-o', archive, 'HEAD']);
	extractInto(archive, scratch);
	fs.rmSync(archive);
	run(scratch, 'git', ['init', '-q']);
	run(scratch, 'git', ['add', '-A']);
	run(scratch, 'git', [...DRILL_IDENT, 'commit', '-q', '-m', 'drill base']);
	// The site build and the gates need the installed packages, not a second npm ci.
	linkPackages(scratch);

	const suffix = process.env.GITHUB_RUN_ID || String(process.pid);
	const planOf = (ids) => ids.map((id) => ({ id, to: drillTarget(id, suffix) }));
	const plan = [...planOf(ready), ...planOf(Object.keys(blocked))];
	const mover = path.join(scratch, repoPaths.rel('tools.maintainer', 'move-folder.cjs'));
	const move = (moves, ...options) => {
		const planFile = path.join(scratch, '..', `rename-drill-plan-${suffix}.json`);
		fs.writeFileSync(planFile, JSON.stringify(moves));
		const always = ['--plan', planFile, '--apply', '--allow-remote-break'];
		run(scratch, process.execPath, [mover, ...always, ...options]);
		fs.rmSync(planFile);
	};
	const rest = plan.slice(ready.length);
	// The generators read the whole tree: they run once, after the last move.
	if (ready.length) move(plan.slice(0, ready.length), ...(rest.length ? ['--no-gen'] : []));
	if (rest.length) {
		// The mover refuses a folder that holds uncommitted changes.
		run(scratch, 'git', [...DRILL_IDENT, 'commit', '-q', '-m', 'drill: roots at zero']);
		move(rest, '--rewrite-literals');
	}
	for (const [id, file, ...args] of FAST_SUBSET)
		run(scratch, process.execPath, [path.join(scratch, repoPaths.rel(id, file)), ...args]);
	if (opts.platform) runPlatformGates(scratch, opts.platform);
	if (opts.emit) {
		// The moved and regenerated tree, for the Windows and macOS gates. The
		// packages link is a symlink, which the ignore rule node_modules/ (a
		// folder pattern) does not match, so it is left out by name.
		run(scratch, 'git', ['add', '-A', '--', '.', ':(exclude)node_modules']);
		run(scratch, 'git', [...DRILL_IDENT, 'commit', '-q', '-m', 'drill moved']);
		run(scratch, 'git', ['archive', '--format=tar', '-o', opts.emit, 'HEAD']);
	}
	// A root the site serves keeps its URL only through the public map of
	// restructure batch M2; until then a moved served root would 404 at
	// prerender, so the build proves only moves of unserved roots.
	const servedRoot = repoPaths.rel('site.assets');
	const served = plan
		.map(({ id }) => id)
		.filter((id) => repoPaths.rel(id).startsWith(`${servedRoot}/`));
	if (opts.build && served.length)
		console.log(
			`Site build skipped: ${served.join(', ')} is served by the site and has no public map yet (batch M2).`
		);
	else if (opts.build) run(scratch, 'npm', ['run', 'build']);
	console.log(`Rename drill passed: ${plan.map((m) => `${m.id} -> ${m.to}`).join(', ')}`);
}

/**
 * Renames the application to a dummy name in a scratch copy of HEAD and runs
 * the product gates there (feature PRODUCT RENAME).
 * @param {ReturnType<typeof parseArgs>} opts
 */
function productDrill(opts) {
	const scratch = emptyScratch(opts.scratch);
	const root = repoPaths.REPO_ROOT;
	const archive = path.join(path.dirname(scratch), `rename-drill-head-${process.pid}.tar`);
	run(root, 'git', ['archive', '--format=tar', '-o', archive, 'HEAD']);
	extractInto(archive, scratch);
	fs.rmSync(archive);
	run(scratch, 'git', ['init', '-q']);
	// Forced: HEAD tracks some files an ignore rule covers, and links name them.
	run(scratch, 'git', ['add', '-Af']);
	run(scratch, 'git', [...DRILL_IDENT, 'commit', '-q', '-m', 'drill base']);
	run(scratch, 'git', ['update-ref', 'refs/remotes/origin/dev', 'HEAD']);
	linkPackages(scratch);
	// The rename needs a clean tree, and the ignore rule names a folder, not this link.
	fs.appendFileSync(path.join(scratch, '.git', 'info', 'exclude'), 'node_modules\n');
	// The current name reversed: a real word in no file, so every hit the
	// gates find after the rename was derived, never typed.
	const current = require('../../lib/product/products.cjs').name('app', 'display');
	const reversed = [...current.toLowerCase()]
		.reverse()
		.join('')
		.replace(/[^a-z]/g, '');
	const name = reversed.charAt(0).toUpperCase() + reversed.slice(1);
	const renamer = path.join(scratch, repoPaths.rel('tools.maintainer', 'rename-product.cjs'));
	run(scratch, process.execPath, [renamer, '--product', 'app', '--name', name, '--apply']);
	for (const [id, file, ...args] of PRODUCT_FAST_SUBSET)
		run(scratch, process.execPath, [path.join(scratch, repoPaths.rel(id, file)), ...args]);
	// Every shown catalogue names the application by its new name.
	run(scratch, process.execPath, [
		path.join(scratch, repoPaths.rel('tools.test', 'test-i18n-product-placeholders.cjs')),
		'--expect-app',
		name
	]);
	if (opts.platform) runPlatformGates(scratch, opts.platform, PRODUCT_PLATFORM_GATES);
	if (opts.emit) {
		run(scratch, 'git', ['add', '-A']);
		run(scratch, 'git', [...DRILL_IDENT, 'commit', '-q', '-m', 'drill renamed']);
		run(scratch, 'git', ['archive', '--format=tar', '-o', opts.emit, 'HEAD']);
	}
	console.log(`Product rename drill passed: the application is now ${name} in the scratch copy.`);
}

if (require.main === module) main();

module.exports = { readyRoots, fixedRoots, drillTarget, parseArgs, PLATFORM_GATES };
