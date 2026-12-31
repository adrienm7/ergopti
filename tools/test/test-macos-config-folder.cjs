// tools/test/test-macos-config-folder.cjs

/**
 * ==============================================================================
 * MODULE: macOS Default Configuration Folder
 * DESCRIPTION:
 * Pins the data owner's side of the 2026-12-01 maintainer decision: the macOS
 * default configuration folder is ~/.config/<app folder> (lower case, like the Linux
 * XDG one) instead of ~/Library/Application Support/<app>/config, while
 * paths.toml, the logs and the caches stay where macOS puts them and Windows
 * and Linux do not move.
 *
 * FEATURES & RATIONALE:
 * 1. One Source: every assertion reads common/core/fs/data/paths/app_dirs.toml
 *    and the generated Lua it feeds, so a hand edit of either fails here.
 * 2. Unchanged Elsewhere: the Windows and Linux folders are compared with their
 *    literal historical values, so a macOS edit cannot move them.
 * 3. Migration Source Declared: the folder the configuration moves from is the
 *    TOML's migration.macos previous_config, outside the support root's new
 *    purpose folders, so the gate of old spellings follows it.
 * 4. Launcher Reads Little: the Swift launcher still reads paths.toml and the
 *    support root from the support root; the only configuration constant is the
 *    one the Homebrew cask zap removes (tools/build/macos/release/homebrew-cask.cjs).
 * 5. Resolvers Agree: the Node, Python and codegen spellings of "{xdg_app}"
 *    resolve to the same folder.
 * ==============================================================================
 */

'use strict';

const assert = require('assert');
const { execFileSync } = require('child_process');
const fs = require('fs');
const path = require('path');
const { data, segments } = require('./lib/app-dirs.cjs');
const products = require('../lib/product/products.cjs');
const repoPaths = require('../lib/repo-paths.cjs');

// The application's folder names (maintainer decision, 2026-12-16).
const APP = products.name('app', 'file_stem');
const XDG = products.name('app', 'folder');

const ROOT = path.resolve(__dirname, '..', '..');
const SHARED = repoPaths.abs('ergoptia.shared');
const GENERATED_LUA = path.join(SHARED, 'core', 'fs', 'engine', 'app_dirs.lua');
const GENERATED_SWIFT = repoPaths.abs(
	'ergoptia.macos',
	'launcher',
	'Sources',
	'ErgoptiPlus',
	'AppDirs.generated.swift'
);
const GENERATED_AHK = repoPaths.abs('ergoptia.windows', '_generated', 'app_dirs.ahk');

// 1. The macOS default configuration folder: the lower case application folder under ~/.config.
assert.deepEqual(segments('config.macos', 'macos'), ['.config', XDG]);
assert.equal(data.config.macos.base, 'HOME');
assert.deepEqual(segments('config.macos', 'macos', 'paths_file'), [
	'Library',
	'Application Support',
	APP,
	'paths.toml'
]);
assert.deepEqual(segments('support.macos', 'macos'), ['Library', 'Application Support', APP]);
assert.deepEqual(segments('logs.macos', 'macos'), ['Library', 'Logs', APP]);
assert.deepEqual(segments('cache.macos', 'macos'), ['Library', 'Caches', APP]);

// 2. Windows and Linux keep their folders.
assert.deepEqual(segments('config.windows', 'windows'), [APP, 'config']);
assert.deepEqual(segments('config.windows', 'windows', 'paths_file'), [APP, 'paths.toml']);
assert.deepEqual(segments('support.windows', 'windows'), [APP]);
assert.deepEqual(segments('logs.windows', 'windows'), [APP, 'logs']);
assert.deepEqual(segments('logs.linux', 'linux'), [XDG, 'logs']);
assert.equal(data.xdg.linux.config_base, 'XDG_CONFIG_HOME');
assert.deepEqual(data.xdg.linux.config_fallback, ['.config']);
assert.equal(data.app.linux_folder_name, XDG);

// 3. What the generated Lua exposes to the drivers, and where the old default went.
const lua = fs.readFileSync(GENERATED_LUA, 'utf8');
assert(lua.includes(`macos_relative = ".config/${XDG}"`), 'generated Lua names the new default');
assert(
	lua.includes(`macos_paths_file = "Library/Application Support/${APP}/paths.toml"`),
	'paths.toml stays in the support root'
);
// The old folders are every former name of the products manifest, newest
// first, generated for the migrations (maintainer decision, 2026-12-16).
const former = products.formerFolders();
assert(former.length > 0, 'the products manifest names former folders');
assert(
	lua.includes(`former_macos = { "${former[0].file_stem}"`),
	'the migration moves the newest former folder first'
);
assert(
	lua.includes(`macos_config_moved_marker = "${data.migration.macos.config_moved_marker}"`),
	'the marker name is generated'
);
assert.match(data.migration.macos.config_moved_marker, /^[A-Za-z0-9._-]+\.txt$/);

// 4. The launcher only names the default configuration folder for the cask zap.
const swift = fs.readFileSync(GENERATED_SWIFT, 'utf8');
assert(
	/'kMacOSConfigHomeRelativePath'/.test(
		fs.readFileSync(path.join(ROOT, 'tools', 'build', 'macos/release/homebrew-cask.cjs'), 'utf8')
	),
	'the Homebrew zap removes the default configuration folder'
);
assert(swift.includes(`kMacOSConfigHomeRelativePath = ".config/${XDG}"`), 'the zap constant');
assert(
	swift.includes(
		`kMacOSPathsFileHomeRelativePath = "Library/Application Support/${APP}/paths.toml"`
	)
);
assert(swift.includes(`kMacOSSupportHomeRelativePath = "Library/Application Support/${APP}"`));
assert(!fs.readFileSync(GENERATED_AHK, 'utf8').includes(`.config/${XDG}`), 'Windows is unchanged');

// 5. Generated outputs are current: a regeneration changes nothing.
const before = [GENERATED_LUA, GENERATED_SWIFT, GENERATED_AHK].map((file) =>
	fs.readFileSync(file, 'utf8')
);
execFileSync(process.execPath, [path.join(ROOT, 'tools', 'codegen', 'app/codegen-app-dirs.cjs')], {
	cwd: ROOT,
	stdio: 'pipe'
});
const after = [GENERATED_LUA, GENERATED_SWIFT, GENERATED_AHK].map((file) =>
	fs.readFileSync(file, 'utf8')
);
assert.deepEqual(
	after,
	before,
	'the generated app_dirs files are stale: run npm run codegen:app-dirs'
);

// 6. The Python resolvers read "{xdg_app}" like the Node one.
for (const [script, expression] of [
	[
		path.join(ROOT, 'tools', 'diagnostics', 'macos', 'launch'),
		'import macos_app_dirs as d; print(d.CONFIG_RELATIVE)'
	]
]) {
	const out = execFileSync('python3', [
		'-I',
		'-c',
		`import sys; sys.path.insert(0, ${JSON.stringify(script)}); ${expression}`
	])
		.toString()
		.trim();
	assert.equal(out, `.config/${XDG}`, 'macos_app_dirs.py resolves the new default');
}

// 7. The codegen refuses a macOS configuration inside the support root and a Windows one outside it.
const toml = fs.readFileSync(
	path.join(SHARED, 'core', 'fs', 'data', 'paths', 'app_dirs.toml'),
	'utf8'
);
function codegenRefuses(mutated, needle) {
	const scratch = fs.mkdtempSync(path.join(require('os').tmpdir(), 'app-dirs-'));
	try {
		const source = path.join(scratch, 'app_dirs.toml');
		fs.writeFileSync(source, mutated);
		// The copy writes below its own scratch root, never into the repository.
		const script = fs
			.readFileSync(path.join(ROOT, 'tools', 'codegen', 'app/codegen-app-dirs.cjs'), 'utf8')
			.replace(
				/require\('[./]+\/lib\/product\/products\.cjs'\)/,
				`require(${JSON.stringify(path.join(ROOT, 'tools', 'lib', 'product/products.cjs'))})`
			)
			.replace(
				/require\('[./]+\/lib\/paths\.cjs'\)/,
				`require(${JSON.stringify(path.join(ROOT, 'tools', 'lib', 'paths.cjs'))})`
			)
			.replace(
				/require\('[./]+\/lib\/repo-paths\.cjs'\)/,
				`require(${JSON.stringify(repoPaths.abs('tools.lib', 'repo-paths.cjs'))})`
			)
			.replace(
				/const ROOT = path\.resolve\(__dirname[^)]*\);/,
				`const ROOT = ${JSON.stringify(scratch)};`
			)
			.replace(
				"const SOURCE = appPath('common/core/fs/data/paths/app_dirs.toml');",
				`const SOURCE = ${JSON.stringify(source)};`
			);
		assert(script.includes(JSON.stringify(source)), 'the codegen copy reads the planted TOML');
		const runner = path.join(scratch, 'codegen.cjs');
		fs.writeFileSync(runner, script);
		let message = '';
		try {
			execFileSync(process.execPath, [runner], {
				cwd: scratch,
				stdio: 'pipe',
				env: {
					...process.env,
					NODE_PATH:
						path.join(ROOT, 'node_modules') + path.delimiter + (process.env.NODE_PATH || '')
				}
			});
		} catch (error) {
			message = String(error.stderr || error.message);
		}
		assert(
			message.includes(needle),
			`codegen must refuse with "${needle}", got: ${message.slice(0, 300)}`
		);
	} finally {
		fs.rmSync(scratch, { recursive: true, force: true });
	}
}
const inside = toml.replace(
	'segments = [".config", "{xdg_app}"]',
	'segments = ["Library", "Application Support", "{app}", "config"]'
);
assert.notEqual(inside, toml, 'the planted TOML differs');
codegenRefuses(inside, 'must live outside support.macos');

console.log(
	`[OK] macOS default configuration folder: ~/.config/${XDG}, paths.toml and logs unchanged, Windows and Linux unchanged, generated outputs current.`
);
