// tools/test/test-macos-background-bundles.cjs

/**
 * ==============================================================================
 * MODULE: macOS Helper Bundles Stay Out of the Dock
 * DESCRIPTION:
 * Every .app bundle the macOS build produces or installs, except the main
 * application and the user's own tools, must declare LSUIElement or
 * LSBackgroundOnly. This gate keeps the inventory of those bundles, proves
 * how each one is kept out of the Dock, proves both builds run the checker on
 * their real output (macos_background_bundles.py of the build tools), and drives the
 * checker over a fixture tree so it cannot pass a helper without the key.
 *
 * ROOT CAUSE ENCODED:
 * Field report 2026-12-20 (v1.2.1-dev.7, managed Mac): a blank Dock tile
 * flashed twice a second while the permissions assistant was open. A helper
 * started in a loop from a bundle that lacks both keys shows one tile per
 * start. The relaunch loop is bounded by its own fix; this gate makes sure no
 * helper bundle can show a tile at all, and that a new bundle name cannot
 * enter the build without being classified here.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const childProcess = require('node:child_process');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const identifiers = require('../lib/product/identifiers.cjs');
const products = require('../lib/product/products.cjs');
const repoPaths = require('../lib/repo-paths.cjs');

const ROOT = repoPaths.REPO_ROOT;
const BUILD = repoPaths.rel('tools.build');
const BUILD_SCRIPT = `${BUILD}/macos/build_macos_app.sh`;
const PRODUCT_BUILD = `${BUILD}/remap-runtime/product/owned_runtime_product_build.py`;
const CHECKER = `${BUILD}/macos/macos_background_bundles.py`;
const WORKFLOW = repoPaths.rel('github.workflows', 'remap-runtime-build.yml');
const MACOS_LAUNCHER = `${repoPaths.rel('ergoptia.macos')}/launcher`;
// The launcher's Swift target: the one folder of Sources/ that holds main.swift.
const LAUNCHER = (() => {
	const sources = `${MACOS_LAUNCHER}/Sources`;
	const targets = fs
		.readdirSync(path.join(ROOT, sources))
		.filter((name) => fs.existsSync(path.join(ROOT, sources, name, 'main.swift')));
	assert.equal(targets.length, 1, `exactly one launcher target holds main.swift: ${targets}`);
	return `${sources}/${targets[0]}`;
})();
// The bundle names built from the application's file name, current and former.
const APP = identifiers.app.bundle;
const ENGINE = identifiers.app.engine_bundle;
const FORMER_APP = identifiers.macos_former.bundle;
const STEM = products.name('app', 'file_stem');
const INSTALLER = `${STEM}-Runtime-Installer`;
const REMAP_CORE = `${STEM}-Remap-Core.app`;
const REMAP_CONSOLE = `${STEM}-Remap-Console.app`;
let checks = 0;

/**
 * Runs one named check and counts it.
 * @param {string} name What the check proves.
 * @param {Function} run Throws on failure.
 */
function check(name, run) {
	run();
	checks += 1;
	console.log(`ok ${checks} - ${name}`);
}

/**
 * Reads a repository file.
 * @param {string} rel Path from the repository root.
 * @returns {string} Its text.
 */
function read(rel) {
	return fs.readFileSync(path.join(ROOT, rel), 'utf8');
}

// Every bundle name the build sources mention, with how it is kept out of the Dock.
// main: the application itself (and its former names), which keeps its tile.
// background: built or installed by the application; `proof` is the source text that sets the key.
// user-app: a tool the user opens from the menu, with windows; its tile is intended.
// alias, third-party, not-a-bundle: named in sources but not a bundle this build ships.
const LEDGER = {
	[APP]: { kind: 'main' },
	'Ergopti.app': { kind: 'main', why: 'former file name of the application' },
	[FORMER_APP]: { kind: 'main', why: 'former file name of the application' },
	[ENGINE]: {
		kind: 'background',
		proof: [BUILD_SCRIPT, 'plutil -replace LSUIElement -bool true "$hs_plist"']
	},
	'Hammerspoon.app': {
		kind: 'alias',
		why: `the official download the build renames to ${ENGINE}, and the engine's former folder`
	},
	[`${INSTALLER}.app`]: {
		kind: 'background',
		proof: [PRODUCT_BUILD, '"LSBackgroundOnly": True,']
	},
	[REMAP_CORE]: {
		kind: 'background',
		why: "built from Karabiner-Elements' CoreService, whose Info.plist.in sets LSUIElement; the runtime workflow checks the signed product"
	},
	[REMAP_CONSOLE]: {
		kind: 'background',
		why: "built from Karabiner-Elements' ConsoleUserServer, whose Info.plist.in sets LSUIElement; the runtime workflow checks the signed product"
	},
	'Helper.app': {
		kind: 'alias',
		why: 'the staged copy of the runtime installer, same bytes'
	},
	'Karabiner-Core-Service.app': {
		kind: 'alias',
		why: 'the upstream name the runtime patch renames to the remap core'
	},
	'Karabiner-Elements.app': {
		kind: 'third-party',
		why: "pqrs' app, installed by the user, never by this build"
	},
	'Karabiner-VirtualHIDDevice-Daemon.app': {
		kind: 'third-party',
		why: "pqrs' signed driver daemon, started by launchd as root outside the user's session"
	},
	'.Karabiner-VirtualHIDDevice-Manager.app': {
		kind: 'third-party',
		why: "pqrs' signed driver manager, run once to activate the driver extension"
	},
	'Console.app': { kind: 'not-a-bundle', why: "Apple's Console, named in a comment" },
	'App Cloner.app': { kind: 'user-app' },
	'Encryptor.app': { kind: 'user-app' }
};

// The sources that build, stage, install or start a bundle on macOS.
const SCANNED = [
	BUILD_SCRIPT,
	PRODUCT_BUILD,
	`${BUILD}/remap-runtime/remap_runtime_build.py`,
	`${BUILD}/remap-runtime/artifact/remap_runtime_artifact.py`,
	`${BUILD}/remap-runtime/remap_runtime_patch.py`,
	WORKFLOW,
	...fs
		.readdirSync(path.join(ROOT, BUILD, 'owned-runtime-installer'))
		.filter((name) => name.endsWith('.swift'))
		.map((name) => `${BUILD}/owned-runtime-installer/${name}`),
	...fs
		.readdirSync(path.join(ROOT, LAUNCHER), { recursive: true })
		.map((name) => name.split(path.sep).join('/'))
		.filter((name) => name.endsWith('.swift'))
		.map((name) => `${LAUNCHER}/${name}`)
];

/**
 * The bundle names a source mentions: a capitalized name, or a hidden one, ending in .app.
 * @param {string} text Source text.
 * @returns {string[]} Names.
 */
function bundleNames(text) {
	return [...text.matchAll(/\.?[A-Z][A-Za-z0-9_-]*\.app\b/g)].map((match) => match[0]);
}

/**
 * The bundles the repository tracks, by their folder name.
 * @returns {string[]} Names such as "Encryptor.app".
 */
function trackedBundles() {
	const listed = childProcess.execFileSync(
		'git',
		['ls-files', '-z', '--', '*.app/Contents/Info.plist'],
		{ maxBuffer: 64 * 1024 * 1024, cwd: ROOT, encoding: 'utf8' }
	);
	return listed
		.split('\0')
		.filter((rel) => /\.app\/Contents\/Info\.plist$/.test(rel))
		.map((rel) => rel.match(/([^/]+\.app)\/Contents\/Info\.plist$/)[1]);
}

check('every bundle name the macOS build sources mention is classified', () => {
	const unknown = new Set();
	for (const rel of SCANNED)
		for (const name of bundleNames(read(rel))) if (!LEDGER[name]) unknown.add(`${name} (${rel})`);
	for (const name of trackedBundles()) if (!LEDGER[name]) unknown.add(`${name} (tracked bundle)`);
	assert.deepEqual(
		[...unknown],
		[],
		'classify each new bundle in LEDGER: background with its proof, or why not'
	);
	// The scan must see the bundles it exists for, or it proves nothing.
	const seen = new Set(SCANNED.flatMap((rel) => bundleNames(read(rel))));
	for (const name of [ENGINE, `${INSTALLER}.app`, REMAP_CORE])
		assert.ok(seen.has(name), `the scan no longer finds ${name}`);
});

check('each background bundle the build writes sets its key in source', () => {
	for (const [name, entry] of Object.entries(LEDGER)) {
		if (entry.kind !== 'background') continue;
		assert.ok(entry.proof || entry.why, `${name} names how it stays out of the Dock`);
		if (!entry.proof) continue;
		const [rel, text] = entry.proof;
		assert.ok(read(rel).includes(text), `${rel} no longer contains ${text} for ${name}`);
	}
	// The installer's key sits inside the plist dictionary the builder writes for it.
	const build = read(PRODUCT_BUILD);
	const start = build.indexOf(`"CFBundleExecutable": "${INSTALLER}"`);
	assert.ok(start >= 0, 'the installer plist dictionary must exist');
	const dict = build.slice(start, build.indexOf('}', start));
	assert.ok(
		dict.includes('"LSBackgroundOnly": True'),
		'the installer plist must declare LSBackgroundOnly'
	);
});

check('both app builds and the runtime workflow run the checker on their real output', () => {
	const script = read(BUILD_SCRIPT);
	assert.ok(
		script.includes(
			'check_background_bundles() {\n\tpython3 "$BUILD_SCRIPT_DIR/macos_background_bundles.py" check "$APP_PATH" --main "$APP_PATH"'
		),
		'the build runs the checker beside it on the signed app'
	);
	assert.ok(
		script.includes('BUILD_SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"'),
		'the checker is found beside the build script'
	);
	assert.ok(fs.existsSync(path.join(ROOT, CHECKER)), `${CHECKER} sits beside the build script`);
	for (const builder of ['build_native_helper() {', 'main() {']) {
		const start = script.indexOf(builder);
		assert.ok(start >= 0, `${builder} must exist`);
		const body = script.slice(start, script.indexOf('\n}\n', start));
		const verified = body.indexOf('verify_app_signature "$APP_PATH"');
		const checked = body.indexOf('check_background_bundles');
		assert.ok(
			verified >= 0 && checked > verified,
			`${builder} must check the signed app's bundles`
		);
		const zipped = body.indexOf('zip_app');
		assert.ok(zipped < 0 || checked < zipped, `${builder} checks before zipping`);
	}
	const workflow = read(WORKFLOW);
	const packaged = workflow.indexOf('remap_runtime_publish.py package "$signed"');
	const checked = workflow.indexOf(`python3 ${CHECKER} check "$signed"`);
	assert.ok(
		checked >= 0 && checked < packaged,
		'the runtime workflow checks the signed products before packaging'
	);
	assert.doesNotMatch(workflow.slice(checked, workflow.indexOf('\n', checked)), /\|\| true/);
});

check("the checker's user tools are the ledger's, and every tracked bundle is one", () => {
	const checker = read(CHECKER);
	const listed = /USER_APPS = \(([^)]*)\)/
		.exec(checker)[1]
		.match(/"[^"]+"/g)
		.map((quoted) => JSON.parse(quoted));
	const ledger = Object.keys(LEDGER).filter((name) => LEDGER[name].kind === 'user-app');
	assert.deepEqual(listed.sort(), ledger.sort());
	for (const name of trackedBundles())
		assert.equal(LEDGER[name].kind, 'user-app', `${name} is tracked as a bundle`);
});

check('the native relaunches outside Lua keep their bounds', () => {
	// The launcher relaunches the embedded engine at most once after an early exit.
	const main = read(`${LAUNCHER}/main.swift`);
	assert.ok(main.includes('!hsBootstrapRecoveryUsed,'), 'the engine relaunch is guarded');
	assert.ok(main.includes('hsBootstrapRecoveryUsed = true'), 'the engine relaunch is spent once');
	// launchd spaces the lease guardian's KeepAlive restarts.
	const plist = read(`${MACOS_LAUNCHER}/${identifiers.service_labels.macos_remap_guardian}.plist`);
	assert.match(plist, /<key>KeepAlive<\/key>/);
	assert.match(
		plist,
		/<key>ThrottleInterval<\/key>\s*<integer>\d+<\/integer>/,
		"the guardian's KeepAlive needs its ThrottleInterval"
	);
});

/**
 * Writes one bundle with the given Info.plist body.
 * @param {string} dir Bundle folder.
 * @param {string|null} entries Plist dictionary entries, or null for an unreadable plist.
 */
function writeBundle(dir, entries) {
	fs.mkdirSync(path.join(dir, 'Contents'), { recursive: true });
	const body =
		entries === null
			? 'not a plist'
			: `<?xml version="1.0" encoding="UTF-8"?>\n<plist version="1.0"><dict>${entries}</dict></plist>\n`;
	fs.writeFileSync(path.join(dir, 'Contents', 'Info.plist'), body);
}

/**
 * Runs the checker.
 * @param {string[]} args Its arguments.
 * @returns {{status: number, stderr: string}} The result.
 */
function runChecker(args) {
	const result = childProcess.spawnSync('python3', ['-I', path.join(ROOT, CHECKER), ...args], {
		encoding: 'utf8'
	});
	assert.equal(result.error, undefined, String(result.error));
	return result;
}

check('the checker refuses a nested helper without the key, and passes once it has it', () => {
	const tmp = fs.mkdtempSync(path.join(os.tmpdir(), 'background-bundles-'));
	try {
		const main = path.join(tmp, 'Main.app');
		writeBundle(main, '<key>LSUIElement</key><false/>');
		const ok = [
			[
				'Contents/Frameworks/Sparkle.framework/Versions/B/Updater.app',
				'<key>LSUIElement</key><string>1</string>'
			],
			['Contents/Frameworks/Engine.app', '<key>LSUIElement</key><true/>'],
			['Contents/Helpers/Daemon.app', '<key>LSBackgroundOnly</key><true/>'],
			['Contents/Resources/apps/Encryptor.app', '']
		];
		const bad = [
			['Contents/Helpers/Flashing.app', '<key>CFBundleExecutable</key><string>x</string>'],
			['Contents/Helpers/Foreground.app', '<key>LSUIElement</key><false/>'],
			['Contents/Helpers/Zero.app', '<key>LSUIElement</key><string>0</string>'],
			['Contents/Helpers/Broken.app', null]
		];
		for (const [rel, entries] of [...ok, ...bad]) writeBundle(path.join(main, rel), entries);
		const refused = runChecker(['check', main, '--main', main]);
		assert.equal(refused.status, 1, refused.stderr);
		for (const [rel] of bad)
			assert.ok(refused.stderr.includes(path.basename(rel)), `${rel} is reported`);
		for (const [rel] of ok)
			assert.ok(!refused.stderr.includes(path.basename(rel)), `${rel} is not reported`);
		assert.ok(!refused.stderr.includes(`${main}:`), 'the main app keeps its tile');
		const withoutMain = runChecker(['check', main]);
		assert.ok(
			withoutMain.stderr.includes(`${main}:`),
			'without --main the outer bundle is a helper too'
		);
		for (const [rel] of bad) writeBundle(path.join(main, rel), '<key>LSUIElement</key><true/>');
		const passed = runChecker(['check', main, '--main', main]);
		assert.equal(passed.status, 0, passed.stderr);
		assert.equal(runChecker(['check']).status, 64, 'a malformed command is refused');
		assert.equal(
			runChecker(['check', path.join(tmp, 'missing')]).status,
			66,
			'a missing tree is refused'
		);
	} finally {
		fs.rmSync(tmp, { recursive: true, force: true });
	}
});

console.log(`# passed: ${checks}/${checks}`);
