// tools/test/test-native-menu-rows.cjs

/**
 * ==============================================================================
 * MODULE: Native Menu Rows Ratchet
 * DESCRIPTION:
 * The maintainer's rule of 2026-09-30: every tray menu is built from the
 * shared menu manifest by each driver's manifest renderer; driver code keeps
 * only the command handlers and the dynamic providers the manifest names.
 * Defining rows in driver code is the practice that let the Gestures submenu
 * put its restore and clear in a different place on each driver.
 *
 * This inventories every site where driver code still creates a menu row
 * itself, per driver, and fails when a driver's count rises above the
 * checked-in baseline (native-menu-rows-baseline.json). The baseline lists
 * each site as file:line, so the migration can drive it to zero; lower it
 * with `--update-baseline` in the commit that moves rows to the manifest.
 * Never raise it: a new row belongs in the manifest.
 *
 * WHAT COUNTS AS A NATIVE SITE (one source line each, comments skipped):
 *   Windows, every production .ahk but the renderer, its dispatcher and the
 *   tray adapter:
 *     register   RegisterMenuItem(...)            a clickable row it adds
 *     add        .Add(...) in a menu or tray file  a row, separator or submenu
 *                (Gui controls and list views elsewhere use the same name)
 *     append     MenuRenderer_Append*(...)        a declared row it places
 *     static     Map("label", t("key") ...)       a row labelled by a fixed key
 *     separator  Map("separator", true)           a separator it inserts
 *   macOS and Linux, every menu .lua (ui/menu/ and its feature-first homes):
 *     static     label/title = i18n...("key")     a row labelled by a fixed key
 *     separator  title = "-" / separator = true   a separator it inserts
 *     native     { title = <computed>, fn|menu }  a renderer-shaped row it builds
 * A provider row whose label is computed (one per slot, model or file) is the
 * dynamic data the manifest's `list` rows exist for, and is not counted.
 * ==============================================================================
 */

'use strict';

const fs = require('fs');
const path = require('path');
const assert = require('node:assert/strict');
const crypto = require('node:crypto');
const products = require('../lib/product/products.cjs');
const { escapeRegExp } = require('../lib/text/text-escape.cjs');

const repoPaths = require('../lib/repo-paths.cjs');
const { appPath } = require('../lib/paths.cjs');
const ROOT = repoPaths.REPO_ROOT;
const APP_REL = repoPaths.rel('ergoptia', 'src');
const SP = repoPaths.abs('ergoptia', 'src');
const BASELINE_PATH = path.join(__dirname, 'native-menu-rows-baseline.json');
const UPDATE = process.argv.includes('--update-baseline');

// The renderer and the adapters it draws through are where rows are meant to
// be created; everything else is driver code.
const WINDOWS_RENDERER = new Set([
	'windows/menu/engine/manifest_menu.ahk',
	'windows/menu/engine/dispatcher.ahk',
	'windows/tray/adapters/menu.ahk',
	'windows/menu/ui/builder/engine.ahk',
	'windows/menu/ui/builder/rebuild.ahk'
]);

// Gui.Add's first argument is a control type; Menu.Add's is a label.
const GUI_CONTROL =
	/\.Add\(\s*"(?:Text|Button|Edit|Checkbox|CheckBox|Radio|DropDownList|DDL|ComboBox|ListBox|ListView|TreeView|Link|Hotkey|DateTime|MonthCal|Slider|Progress|GroupBox|Tab|Tab2|Tab3|StatusBar|ActiveX|Custom|Picture|Pic|UpDown)"/;

const I18N_CALL = String.raw`(?:i18n_safe|i18n_mod\s*[.:]\s*\w+|[Ii]18n\s*[.:]\s*\w+)\(\s*"`;

const RULES = {
	'.ahk': [
		{ kind: 'register', re: /\bRegisterMenuItem\(/ },
		{ kind: 'append', re: /\bMenuRenderer_Append\w*\(/ },
		{ kind: 'static', re: /\bMap\(\s*"label"\s*,\s*t\(\s*"/ },
		{ kind: 'separator', re: /\bMap\(\s*"separator"\s*,\s*true\b/ },
		{
			kind: 'add',
			re: /\.Add\(/,
			unless: GUI_CONTROL,
			// The Windows menu sources: ui/menu/ before the structure moves, each
			// feature's ui/menu/ or ui/menu_<x> and the menu feature's ui/ after.
			files: /(?:^windows\/(?:\w+\/)*ui\/menu[/_]|^windows\/menu\/ui\/|tray)/
		}
	],
	'.lua': [
		{
			kind: 'static',
			re: new RegExp(String.raw`\b(?:label|title)\s*=\s*(?:"[^"]*"\s*\.\.\s*)?${I18N_CALL}`),
			unless: /^\s*local\s/
		},
		{ kind: 'separator', re: /\btitle\s*=\s*"-"|\bseparator\s*=\s*true\b/ },
		{
			kind: 'native',
			re: /\btitle\s*=(?=.*\b(?:fn|menu)\s*=)/,
			unless: /^\s*local\s/
		}
	]
};

// ==================================================
// ==================================================
// ======= 1/ The inventory =========================
// ==================================================
// ==================================================

/**
 * Every file under a directory with one extension, tests and generated code excluded.
 * @param {string} dir Absolute directory.
 * @param {string} ext '.ahk' or '.lua'.
 * @returns {string[]} Absolute paths, sorted.
 */
function sourceFiles(dir, ext) {
	const files = [];
	if (!fs.existsSync(dir)) return files;
	(function walk(current) {
		for (const entry of fs.readdirSync(current, { withFileTypes: true })) {
			const full = path.join(current, entry.name);
			if (entry.isDirectory()) {
				if (!['tests', 'test', 'vendor', 'node_modules', '_generated'].includes(entry.name))
					walk(full);
			} else if (full.endsWith(ext)) {
				files.push(full);
			}
		}
	})(dir);
	return files.sort();
}

// A driver's menu sources, by their path inside the driver: ui/menu/ before
// the structure moves, then each feature's ui/menu/ or ui/menu_<x> and the
// menu feature's own ui/ tree after them. A scan rooted at one ui/menu folder
// would silently lose every section a structure step moves out of it.
const MENU_SOURCE = /(?:^|\/)ui\/menu[/_]|^menu\/ui\//;

/**
 * The menu source files of one driver, wherever its feature folders keep them.
 * @param {string} root The driver's folder.
 * @param {string} ext '.ahk' or '.lua'.
 * @returns {string[]} Absolute paths, sorted.
 */
function menuSourceFiles(root, ext) {
	return sourceFiles(root, ext).filter((file) =>
		MENU_SOURCE.test(path.relative(root, file).split(path.sep).join('/'))
	);
}

/**
 * The native sites of one source text.
 * @param {string} rel Path shown in the inventory.
 * @param {string} text File content.
 * @param {string} ext '.ahk' or '.lua'.
 * @returns {string[]} "file:line kind" entries.
 */
function sitesOf(rel, text, ext) {
	const comment = ext === '.ahk' ? /^\s*;/ : /^\s*--/;
	const sites = [];
	text.split('\n').forEach((line, index) => {
		if (comment.test(line)) return;
		for (const rule of RULES[ext]) {
			if (rule.files && !rule.files.test(rel)) continue;
			if (rule.re.test(line) && !(rule.unless && rule.unless.test(line))) {
				sites.push(`${rel}:${index + 1} ${rule.kind}`);
				return;
			}
		}
	});
	return sites;
}

/** One recorded orphan removal, never a count-based coverage exception.
 * Historical fixtures with the path present retain the original coverage rule.
 * Absence is admitted only after the actual remaining declaration/owner inputs
 * are read, before either normal or update mode may touch the debt ledger.
 */
function admittedSourceRetirements(driver, traversed) {
	if (driver === 'windows') return admittedWindowsRetirements();
	const retired = 'macos/ui/menu/menu_llm/live_mode_panel.lua';
	// 69d9506d24ff8d287eb10831033d9f46a36a89f4 removed original blob
	// 78f8a92e37639bcd2eecc8abc3900bc7ff3aab18 and its orphan declarations.
	if (driver !== 'macos' || traversed.has(retired)) return new Set();
	// An incomplete remaining view receives no retirement exception. The
	// unchanged coverage assertions below retain their original refusal path.
	const remaining = LEGACY.drivers.macos.sourceFiles.filter(
		(rel) => !CURRENT_SOURCE_RETIREMENTS.macos.includes(rel)
	);
	if (traversed.size < remaining.length || remaining.some((rel) => !traversed.has(rel)))
		return new Set();
	const symbols = new Set([
		'live_mode_panel',
		'ui.menu.menu_llm.live_mode_panel',
		'LiveModePanel',
		'llm_live_mode',
		'llm_live_controls',
		'llm_live_mode_off',
		'llm_live_is_off',
		'llm_live_off_ready',
		'llm_live_off_boundary',
		'LLM_Menu_BuildLiveModeMenu',
		'_LLM_Menu_LiveModeRows',
		'_LLM_Menu_MakeLiveModeHandler'
	]);
	// The menu declarations live in the tray-menu source, beside the compiled file.
	const compiled = appPath('common/menu/_generated/menu_manifest.json');
	const toml = require('../lib/menu/menu-source.cjs').readMenuSource();
	assert.ok(toml.trim(), 'retired live-menu admission requires nonempty source declarations');
	const manifest = JSON.parse(fs.readFileSync(compiled, 'utf8'));
	assert.ok(
		manifest &&
			!Array.isArray(manifest) &&
			typeof manifest === 'object' &&
			Array.isArray(manifest.top_level) &&
			manifest.top_level.length &&
			Array.isArray(manifest.llm_menu) &&
			manifest.llm_menu.length,
		'retired live-menu admission requires actual nonempty compiled declarations'
	);
	const activeToml = toml.replace(/^\s*#.*$/gm, '');
	assert.match(
		activeToml,
		/^\s*\[\[?menu(?:\.|\])/m,
		'retired live-menu admission requires executable menu declaration source'
	);
	for (const symbol of symbols)
		assert.ok(
			!new RegExp('\\b' + escapeRegExp(symbol) + '\\b').test(activeToml),
			`retired live-menu declaration reappeared: ${symbol}`
		);
	const checkManifest = (value) => {
		if (typeof value === 'string')
			assert.ok(!symbols.has(value), `retired live-menu compiled owner reappeared: ${value}`);
		else if (value && typeof value === 'object')
			for (const [key, child] of Object.entries(value)) {
				assert.ok(!symbols.has(key), `retired live-menu compiled declaration reappeared: ${key}`);
				checkManifest(child);
			}
	};
	checkManifest(manifest);
	const { scriptTokens } = require('../lib/drivers/script-source.cjs');
	// AHK identifiers preserve their language's case-insensitive identity.
	const windowsIdentifiers = new Set([...symbols].map((symbol) => symbol.toLowerCase()));
	for (const [platform, ext] of [
		['macos', '.lua'],
		['windows', '.ahk'],
		['linux', '.lua']
	]) {
		const driverRoot = appPath(platform);
		assert.ok(
			fs.existsSync(driverRoot) && fs.statSync(driverRoot).isDirectory(),
			`retired live-menu admission requires actual menu owner root: ${platform}`
		);
		for (const file of menuSourceFiles(driverRoot, ext))
			for (const token of scriptTokens(fs.readFileSync(file, 'utf8'), ext))
				assert.ok(
					!symbols.has(token.value) &&
						!(
							platform === 'windows' &&
							token.kind === 'identifier' &&
							windowsIdentifiers.has(token.value.toLowerCase())
						) &&
						!(token.kind === 'string' && /(?:^|[./])live_mode_panel$/.test(token.value)),
					`retired live-menu executable owner reappeared: ${path.relative(SP, file)}: ${token.value}`
				);
	}
	return new Set([
		retired,
		...admittedSelectorRetirement(),
		...admittedRemapSwitchRetirement(manifest),
		...admittedMagicKeySourceMenuRetirement()
	]);
}

/**
 * The magic key source menu (magic_key_source_menu.lua) retired when Ctrl+★
 * became an ordinary slot of the real ★ key. Its retirement is admitted only
 * while no macOS source names the module again.
 * @returns {Set<string>} The admitted retired source.
 */
function admittedMagicKeySourceMenuRetirement() {
	const retired = 'macos/hotstrings/ui/menu/magic_key_source_menu.lua';
	const { scriptTokens } = require('../lib/drivers/script-source.cjs');
	for (const file of sourceFiles(appPath('macos'), '.lua'))
		for (const token of scriptTokens(fs.readFileSync(file, 'utf8'), '.lua'))
			assert.ok(
				!(token.kind === 'string' && /(?:^|[./])magic_key_source_menu$/.test(token.value)),
				`retired magic key source menu is required again: ${path.relative(SP, file)}`
			);
	return new Set([retired]);
}

/**
 * The two Karabiner Configuration rows (remap_switch.lua) retired when
 * the app's own runtime became the default. Their retirement is admitted only
 * while no macOS UI source names the module and no compiled row carries their ids.
 * @param {object} manifest The compiled menu manifest.
 * @returns {Set<string>} The admitted retired source.
 */
function admittedRemapSwitchRetirement(manifest) {
	const retired = 'macos/ui/menu/remap_switch.lua';
	const ids = new Set(['karabiner_integration', 'remove_from_karabiner']);
	const { scriptTokens } = require('../lib/drivers/script-source.cjs');
	for (const file of sourceFiles(appPath('macos/ui'), '.lua'))
		for (const token of scriptTokens(fs.readFileSync(file, 'utf8'), '.lua'))
			assert.ok(
				!(token.kind === 'string' && /(?:^|[./])remap_switch$/.test(token.value)),
				`retired Karabiner switch rows are required again: ${path.relative(SP, file)}`
			);
	const rows = (value) => {
		if (Array.isArray(value)) return value.flatMap(rows);
		if (!value || typeof value !== 'object') return [];
		return [value, ...Object.values(value).flatMap(rows)];
	};
	for (const row of rows(manifest))
		assert.ok(!ids.has(row.id), `retired Karabiner switch row is declared again: ${row.id}`);
	return new Set([retired]);
}

/**
 * The tray model list (models_selector.lua) retired when the model selector
 * page took the choice over on 2026-10-27. Its retirement is admitted only
 * while no macOS menu source names the module again.
 * @returns {Set<string>}
 */
/**
 * Admits the Windows retired files (the chord switches and the navigation layer
 * editor host) only while nothing includes them.
 * @returns {Set<string>} The admitted retired sources.
 */
function admittedWindowsRetirements() {
	const retirements = [
		{
			rel: 'windows/shortcuts/engine/ctrl.ahk',
			include: /^\s*#Include\b.*shortcuts[\\/]ctrl\.ahk/im,
			what: 'retired chord switch file'
		},
		{
			rel: 'windows/ui/layer_editor/init.ahk',
			include: /^\s*#Include\b.*layer_editor[\\/]init\.ahk/im,
			what: 'retired navigation layer editor host'
		}
	];
	for (const file of sourceFiles(appPath('windows'), '.ahk')) {
		const text = fs.readFileSync(file, 'utf8');
		for (const { include, what } of retirements)
			assert.ok(!include.test(text), `${what} is included again: ${path.relative(SP, file)}`);
	}
	return new Set(retirements.map(({ rel }) => rel));
}

function admittedSelectorRetirement() {
	const retired = 'macos/ui/menu/menu_llm/models_selector.lua';
	const { scriptTokens } = require('../lib/drivers/script-source.cjs');
	for (const file of sourceFiles(appPath('macos/ui'), '.lua'))
		for (const token of scriptTokens(fs.readFileSync(file, 'utf8'), '.lua'))
			assert.ok(
				token.value !== 'ModelsSelector' &&
					!(token.kind === 'string' && /(?:^|[./])models_selector$/.test(token.value)),
				`retired model list owner reappeared: ${path.relative(SP, file)}: ${token.value}`
			);
	return new Set([retired]);
}

/**
 * The inventory of one driver.
 * @param {string} driver 'windows', 'macos' or 'linux'.
 * @returns {string[]} Its native sites.
 */
function inventory(driver) {
	const roots = [appPath(driver)];
	const ext = driver === 'windows' ? '.ahk' : '.lua';
	const sites = [];
	const traversed = new Set();
	for (const root of roots) {
		assert.ok(
			fs.existsSync(root) && fs.statSync(root).isDirectory(),
			`${driver}: mandatory source root must exist: ${root}`
		);
		const files = driver === 'windows' ? sourceFiles(root, ext) : menuSourceFiles(root, ext);
		for (const file of files) {
			const rel = path.relative(SP, file).split(path.sep).join('/');
			if (WINDOWS_RENDERER.has(rel)) continue;
			const text = fs.readFileSync(file, 'utf8');
			// File coverage is independent of how many handwritten rows remain.
			// Full-line comments and block comments alone are not source evidence.
			const code =
				ext === '.ahk'
					? text.replace(/\/\*[\s\S]*?\*\//g, '')
					: text.replace(/--\[(=*)\[[\s\S]*?\]\1\]/g, '');
			const comment = ext === '.ahk' ? /^\s*;/ : /^\s*--/;
			assert.ok(
				code.split('\n').some((line) => line.trim() && !comment.test(line)),
				`${driver}: production source must be nonempty: ${rel}`
			);
			traversed.add(rel);
			sites.push(...sitesOf(rel, text, ext));
		}
	}
	const retired = CURRENT_SOURCE_RETIREMENTS[driver] || [];
	for (const rel of retired) {
		assert.ok(
			LEGACY.drivers[driver].sourceFiles.includes(rel),
			'retirement must name an exact historical source'
		);
		assert.ok(
			!fs.existsSync(appPath(rel)),
			`${driver}: retired production source must remain absent: ${rel}`
		);
	}
	const required = LEGACY.drivers[driver].sourceFiles
		.filter((rel) => !retired.includes(rel))
		.map(currentSourcePath);
	assert.ok(
		traversed.size >= required.length,
		`${driver}: source coverage ${traversed.size}/${required.length} is incomplete`
	);
	for (const rel of required)
		assert.ok(
			traversed.has(rel),
			`${driver}: mandatory production source was not traversed: ${rel}`
		);
	// Read declaration retirement only after exact remaining path coverage passed.
	const admitted = admittedSourceRetirements(driver, traversed);
	for (const rel of retired)
		assert.ok(admitted.has(rel), `${driver}: current source retirement was not admitted: ${rel}`);
	SOURCE_COUNTS[driver] = traversed.size;
	return sites;
}

// The rules on the shapes they must tell apart.
{
	const lua = (text) => sitesOf('f.lua', text, '.lua').map((s) => s.split(' ')[1]);
	const ahk = (text) => sitesOf('windows/ui/menu/f.ahk', text, '.ahk').map((s) => s.split(' ')[1]);
	assert.deepEqual(lua('rows[#rows + 1] = { label = i18n.get("menu.x"), action = go }'), [
		'static'
	]);
	assert.deepEqual(lua('{ title = "✕ " .. i18n.get("menu.global.quit"), fn = quit }'), ['static']);
	assert.deepEqual(lua('sub[#sub + 1] = { label = i18n_safe("common.restore_recommended") }'), [
		'static'
	]);
	assert.deepEqual(lua('rows[#rows + 1] = { label = slot .. " : " .. name, action = pick }'), []);
	assert.deepEqual(lua('items[#items + 1] = { title = "-" }'), ['separator']);
	assert.deepEqual(lua('sub[#sub + 1] = { separator = true }'), ['separator']);
	assert.deepEqual(lua('table.insert(items, { title = name, fn = choose })'), ['native']);
	assert.deepEqual(lua('{ title = "⇧ Shift", mods = { "shift" } },'), []);
	assert.deepEqual(lua('local title = i18n.get("menu.x")'), []);
	assert.deepEqual(lua('-- { label = i18n.get("menu.x") }'), []);
	assert.deepEqual(ahk('RegisterMenuItem(M, Label, Fn)'), ['register']);
	assert.deepEqual(ahk('M.Add()'), ['add']);
	assert.deepEqual(ahk('M.Add(t("menu.x"), Sub)'), ['add']);
	assert.deepEqual(ahk('G.Add("Text", "w300", t("x"))'), []);
	assert.deepEqual(sitesOf('windows/ai/ui/model_browser/init.ahk', 'lv.Add(, name)', '.ahk'), []);
	assert.deepEqual(ahk('Rows.Push(Map("label", t("menu.x"), "action", Fn))'), ['static']);
	assert.deepEqual(ahk('Rows.Push(Map("label", Name, "action", Fn))'), []);
	assert.deepEqual(ahk('Rows.Push(Map("separator", true))'), ['separator']);
	assert.deepEqual(ahk('MenuRenderer_AppendCommand(H, "llm_menu", Id, C)'), ['append']);
	assert.deepEqual(ahk('; RegisterMenuItem(M, Label, Fn)'), []);
}

// ==================================================
// ==================================================
// ======= 2/ The ratchet ===========================
// ==================================================
// ==================================================

const DRIVERS = ['windows', 'macos', 'linux'];
// A scan that stops matching would pass with nothing counted. Keep the original
// minimum against the immutable pre-migration oracle, not the migration debt.
const FLOORS = { windows: 20, macos: 20, linux: 20 };
const LEGACY_PATH = path.join(__dirname, 'fixtures', 'native-menu-census-legacy.json');
const LEGACY_SHA256 = '850d00cc8728b26381d1ac6246ea17f3e1794aabe929bc29d6f3ec7370925c5a';
const legacyBytes = fs.readFileSync(LEGACY_PATH);
assert.equal(
	crypto.createHash('sha256').update(legacyBytes).digest('hex'),
	LEGACY_SHA256,
	'the independent b06 legacy oracle must remain unchanged'
);
const LEGACY = JSON.parse(legacyBytes.toString('utf8'));

// Explicit current retirement keeps every historical excerpt and floor intact.
// Any other absent source, or resurrection of this removed provider, refuses.
const CURRENT_SOURCE_RETIREMENTS = Object.freeze({
	// models_selector.lua retired with the tray model list (model selector page, 2026-10-27).
	// remap_switch.lua retired with the two Karabiner Configuration rows (owned runtime default).
	// magic_key_source_menu.lua retired when Ctrl+★ became an ordinary slot of the ★ key.
	macos: Object.freeze([
		'macos/hotstrings/ui/menu/magic_key_source_menu.lua',
		'macos/ui/menu/menu_llm/live_mode_panel.lua',
		'macos/ui/menu/menu_llm/models_selector.lua',
		'macos/ui/menu/remap_switch.lua'
	]),
	// ctrl.ahk retired when schema v19 turned the chord switches into keyboard slots.
	// layer_editor/init.ahk retired once Ergopti Studio edited the navigation layer.
	windows: Object.freeze(['windows/shortcuts/engine/ctrl.ahk', 'windows/ui/layer_editor/init.ahk'])
});

// The frozen oracle keeps the pre-rename spellings; the current tree uses the new ones.
// The Linux tray root took the macOS name once its sections moved to menu_*.lua.
const CURRENT_SOURCE_RENAMES = Object.freeze([
	Object.freeze({ from: /keylogger/g, to: 'keystats' }),
	// The structure plan follows the oracle's other paths; this one only reads
	// as a moved file once keylogger above is renamed.
	Object.freeze({
		from: /^windows\/modules\/llm\/prediction_keystats\.ahk$/,
		to: 'windows/ai/engine/prediction/keystats.ahk'
	}),
	Object.freeze({
		from: /^linux\/ui\/menu\/menu_builder\.lua$/,
		to: 'linux/menu/ui/builder/builder.lua'
	}),
	// The magic key redesign turned the editor into the ★ slot's owner.
	Object.freeze({
		from: /^windows\/shortcuts\/engine\/magic_editor\.ahk$/,
		to: 'windows/keyboard/engine/star_slot.ahk'
	}),
	// The v1.2.0 rename gave the Windows entry script the app's new file stem.
	...products.manifest.products.app.former.map((former) =>
		Object.freeze({
			from: new RegExp(`^windows/${former.file_stem}\\.ahk$`),
			to: `windows/${products.name('app', 'file_stem')}.ahk`
		})
	)
]);

// The structure plan's committed move map follows each oracle path a folder
// move took, once the move has landed (its target exists, its source not).
const STRUCTURE_MOVES = new Map(
	fs
		.readFileSync(repoPaths.abs('docs', 'design', 'structure-plan', 'move-map.tsv'), 'utf8')
		.split('\n')
		.slice(1)
		.filter(Boolean)
		.map((line) =>
			line
				.split('\t')
				.slice(0, 2)
				.map((f) => repoPaths.currentPath(f))
		)
		.filter(([, target]) => target.startsWith(`${APP_REL}/`))
		.map(([old, target]) => [old.slice(APP_REL.length + 1), target.slice(APP_REL.length + 1)])
);

/**
 * The current path of an oracle source: its spelling renames, then a landed structure move.
 * @param {string} rel Oracle path relative to {ergoptia}.
 * @returns {string}
 */
function currentSourcePath(rel) {
	const renamed = CURRENT_SOURCE_RENAMES.reduce(
		(name, rename) => name.replace(rename.from, rename.to),
		rel
	);
	const moved = STRUCTURE_MOVES.get(renamed);
	return moved && !fs.existsSync(appPath(renamed)) && fs.existsSync(appPath(moved))
		? moved
		: renamed;
}

const SOURCE_COUNTS = {};
const errors = [];
for (const driver of DRIVERS) {
	const observed = [];
	const ext = driver === 'windows' ? '.ahk' : '.lua';
	for (const excerpt of LEGACY.drivers[driver].excerpts) {
		const lines = Array(excerpt.lines.at(-1).line).fill('');
		for (const entry of excerpt.lines) lines[entry.line - 1] = entry.source;
		observed.push(...sitesOf(excerpt.path, lines.join('\n'), ext));
	}
	const count = observed.length;
	if (count < FLOORS[driver])
		errors.push(
			`${driver}: counted ${count} site(s), floor ${FLOORS[driver]} — the scan is broken.`
		);
	assert.deepEqual(
		observed,
		LEGACY.baseline[driver].sites,
		`${driver}: every recorded b06 legacy site must retain its original classification`
	);
}

const current = {};
// Cross-driver retirement inspection cannot replace a missing original root's refusal.
for (const driver of DRIVERS) {
	const sourceRoot = appPath(driver);
	assert.ok(
		fs.existsSync(sourceRoot) && fs.statSync(sourceRoot).isDirectory(),
		`${driver}: mandatory source root must exist: ${sourceRoot}`
	);
}
for (const driver of DRIVERS) current[driver] = inventory(driver);

// Read and validate the debt ledger in both modes, before any write. Updating
// a malformed ledger or raising a count would silently bypass the ratchet.
const baseline = JSON.parse(fs.readFileSync(BASELINE_PATH, 'utf8'));
const summary = [];
for (const driver of DRIVERS) {
	const recorded = baseline[driver];
	const count = current[driver].length;
	if (!recorded || !Array.isArray(recorded.sites) || recorded.sites.length !== recorded.count) {
		errors.push(`${driver}: the baseline must record a count and one site per counted row.`);
		continue;
	}
	const sitePattern = new RegExp(
		`^${driver}/[^:]+:\\d+ (?:register|append|static|separator|add|native)$`
	);
	if (
		!Number.isSafeInteger(recorded.count) ||
		recorded.count < 0 ||
		recorded.count > LEGACY.baseline[driver].count ||
		new Set(recorded.sites).size !== recorded.sites.length ||
		!recorded.sites.every((site) => typeof site === 'string' && sitePattern.test(site))
	) {
		errors.push(
			`${driver}: the baseline must contain a valid non-increasing count and unique native sites.`
		);
		continue;
	}
	if (count > recorded.count) {
		const known = new Set(recorded.sites.map((site) => site.replace(/:\d+ /, ' ')));
		const added = current[driver].filter((site) => !known.has(site.replace(/:\d+ /, ' ')));
		errors.push(
			`${driver}: ${count} native menu row site(s), baseline ${recorded.count}. ` +
				'Declare the new rows in the shared manifest instead' +
				(added.length > 0 ? `; new in: ${added.slice(0, 12).join(', ')}` : '.')
		);
	}
	summary.push(`${driver} ${count}/${recorded.count}`);
}

if (errors.length > 0) {
	console.error('\x1b[31m[FAIL] Menu rows must be declared in the shared manifest:\x1b[0m');
	for (const error of errors) console.error(`  - ${error}`);
	process.exit(1);
}

if (UPDATE) {
	const out = {
		_comment:
			repoPaths.expand(
				'Native menu rows still built in driver code ({tools.test}/test-native-menu-rows.cjs). '
			) + 'Lower with --update-baseline as rows move to the shared manifest; never raise.'
	};
	for (const driver of DRIVERS)
		out[driver] = { count: current[driver].length, sites: current[driver] };
	fs.writeFileSync(BASELINE_PATH, JSON.stringify(out, null, '\t') + '\n');
	console.log(`test-native-menu-rows: baseline written to ${path.relative(ROOT, BASELINE_PATH)}`);
	process.exit(0);
}

const lowered = DRIVERS.filter((driver) => current[driver].length < baseline[driver].count);
console.log(
	`\x1b[32m[OK] native menu row sites within the baseline (${summary.join(', ')}).\x1b[0m` +
		(lowered.length > 0
			? ` ${lowered.join(', ')} dropped: lock it in with --update-baseline.`
			: '') +
		` Source coverage: ${DRIVERS.map((driver) => `${driver} ${SOURCE_COUNTS[driver]}`).join(', ')}.`
);
