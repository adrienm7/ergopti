// tools/test/test-webview-geometry-single-source.cjs

/**
 * ==============================================================================
 * MODULE: Webview Geometry Single-Source Guard
 * DESCRIPTION:
 * Every webview window's geometry (width/height) is defined exactly ONCE, in
 * _shared/ui/apps.manifest.json. All three drivers must open each window at that
 * canonical size (SSoT), so the same editor is never a different size on macOS
 * vs Windows.
 *
 * ROOT CAUSE ENCODED:
 * The manifest existed but was read by no live path, so each size was in reality
 * hardcoded per driver — and 9 of them had already drifted (e.g. the hotstring
 * editor was 960x640 on Windows but 760x640 on macOS). This guard makes drift
 * impossible again by pinning both drivers to the manifest:
 *
 *   macOS  — every UI module resolves geometry through
 *            ui_builder.get_app_geometry("<id>") at open time. The module must
 *            NOT hardcode a numeric size (no `get_centered_frame(<number>` and no
 *            `math.min(<number>, math.floor(...)` clamp). Adding a literal back
 *            fails this test. A window hosted by core/ui/ui/session_window.lua
 *            passes its app id there instead, and that host resolves it.
 *   Windows — migrated hosts consume the manifest owner at open time; the
 *            remaining geometry literals must equal the manifest for that app. The expected strings are
 *            BUILT from the manifest at test time, so if the manifest changes the
 *            Windows literal must follow or this test fails.
 *
 *   Linux  — core/ui/ui/webview_manager.lua reads the manifest generically for
 *            every app id, so the check is that it keeps doing so and hardcodes
 *            no per-app size of its own.
 *
 * The update-check hosts consume WebViewHost.AppGeometry directly. Further
 * Windows migration to the manifest-reading WebViewHost factory
 * (core/ui/engine/webview/utils.ahk) is the intended end state; until then this value gate
 * keeps the hardcoded Windows sizes honest.
 *
 * COVERAGE IS DERIVED FROM THE MANIFEST, NOT FROM A HAND-WRITTEN LIST:
 * The per-driver maps below used to BE the coverage, so an app absent from them
 * was silently unguarded — and four were. That is how the macOS healthcheck came
 * to open at 700x600 while Windows opened the same diagnostic at the manifest's
 * 740x560: exactly the drift this file exists to prevent, in a window nobody had
 * listed. Every app id in the manifest must now be either checked on a driver or
 * named in that driver's EXCLUSIONS with a written reason, and an exclusion for
 * an app that no longer exists fails too, so the list cannot rot.
 * ==============================================================================
 */

'use strict';
const { LOCALE_COUNT } = require('./lib/locale-set.cjs');

const fs = require('fs');
const path = require('path');
const assert = require('node:assert/strict');
const { parse: parseToml } = require('smol-toml');

const ROOT = path.resolve(__dirname, '..', '..');
const SP = 'apps/ergoptia';
const MANIFEST = path.join(ROOT, SP, '_shared/ui/apps.manifest.json');

function readManifest() {
	const json = JSON.parse(fs.readFileSync(MANIFEST, 'utf8'));
	if (!json || typeof json.apps !== 'object') {
		throw new Error('apps.manifest.json has no "apps" object');
	}
	return json.apps;
}

/** Recognizes direct and protected calls without treating comments or strings as code. */
function resolvesMacosGeometry(source, id) {
	const lexemes =
		source.match(
			/--\[(=*)\[[\s\S]*?\]\1\]|--[^\r\n]*|\[(=*)\[[\s\S]*?\]\2\]|"(?:\\[\s\S]|[^"\\])*"|'(?:\\[\s\S]|[^'\\])*'|[A-Za-z_]\w*|[^\s]/g
		) || [];
	const tokens = lexemes.filter((token) => !token.startsWith('--'));
	const shapes = [
		['ui_builder', '.', 'get_app_geometry', '('],
		['pcall', '(', 'ui_builder', '.', 'get_app_geometry', ',']
	];
	return tokens.some((_, index) =>
		shapes.some((shape) => {
			if (!shape.every((token, offset) => tokens[index + offset] === token)) return false;
			const argument = tokens[index + shape.length];
			return (
				(argument === `"${id}"` || argument === `'${id}'`) &&
				tokens[index + shape.length + 1] === ')'
			);
		})
	);
}

// The shared macOS host of the pages driven by a portable session: it resolves the
// geometry of the app id its caller passes.
const MACOS_SESSION_HOST = 'core/ui/ui/session_window.lua';

/** The Lua source without its comments. */
function luaCode(source) {
	return source.replace(/--\[(=*)\[[\s\S]*?\]\1\]|--[^\r\n]*/g, '');
}

/**
 * Whether a macOS window hands its app id to the shared session host.
 * @param {string} source The window module.
 * @param {string} id The manifest app id.
 * @param {(moduleName: string) => string} readShared Reads a shared Lua module.
 * @returns {boolean}
 */
function delegatesToSessionHost(source, id, readShared) {
	const code = luaCode(source);
	const host = /^local (\w+) = require\("core\.ui\.ui\.session_window"\)$/m.exec(code);
	if (!host) return false;
	const call = new RegExp(`= ${host[1]}\\.new\\(\\{\\s*app_id = (\\w+)\\.APP_ID\\b`).exec(code);
	if (!call) return false;
	const session = new RegExp(`^local ${call[1]} = require\\("([\\w.]+)"\\)$`, 'm').exec(code);
	if (!session) return false;
	return new RegExp(`^M\\.APP_ID = "${id}"$`, 'm').test(luaCode(readShared(session[1])));
}

const sessionWindowFixture = [
	'local Session = require("example.session")',
	'local SessionWindow = require("core.ui.ui.session_window")',
	'local window = SessionWindow.new({ app_id = Session.APP_ID, name = "x" })'
].join('\n');
for (const [name, source, shared, expected] of [
	['delegated', sessionWindowFixture, 'M.APP_ID = "prompt_editor"', true],
	['another app id', sessionWindowFixture, 'M.APP_ID = "another_editor"', false],
	['commented app id', sessionWindowFixture, '-- M.APP_ID = "prompt_editor"', false],
	[
		'another host',
		sessionWindowFixture.replace('core.ui.ui.session_window', 'core.ui.ui.other'),
		'M.APP_ID = "prompt_editor"',
		false
	],
	[
		'commented call',
		sessionWindowFixture.replace('local window', '-- local window'),
		'M.APP_ID = "prompt_editor"',
		false
	]
])
	assert.equal(
		delegatesToSessionHost(source, 'prompt_editor', () => shared),
		expected,
		`session window fixture: ${name}`
	);

const geometryFixtures = [
	['direct', 'local geo = ui_builder.get_app_geometry("prompt_editor")', true],
	['protected', 'local ok, geo = pcall(ui_builder.get_app_geometry, "prompt_editor")', true],
	[
		'spaced and single-quoted',
		"local geo = ui_builder . get_app_geometry ( 'prompt_editor' )",
		true
	],
	['wrong direct id', 'local geo = ui_builder.get_app_geometry("another_editor")', false],
	[
		'wrong protected id',
		'local ok, geo = pcall(ui_builder.get_app_geometry, "another_editor")',
		false
	],
	['line comment', '-- ui_builder.get_app_geometry("prompt_editor")', false],
	['long comment', '--[=[ pcall(ui_builder.get_app_geometry, "prompt_editor") ]=]', false],
	['quoted text', 'local documentation = \'ui_builder.get_app_geometry("prompt_editor")\'', false],
	[
		'long string',
		'local documentation = [=[ui_builder.get_app_geometry("prompt_editor")]=]',
		false
	],
	['wrong receiver', 'other_builder.get_app_geometry("prompt_editor")', false],
	['missing call', 'local geo = { width = 640, height = 480 }', false]
];
for (const [name, source, expected] of geometryFixtures) {
	assert.equal(
		resolvesMacosGeometry(source, 'prompt_editor'),
		expected,
		`geometry source fixture: ${name}`
	);
}

/** Extracts one real top-level AHK body while treating quoted data as atomic tokens. */
function ahkBody(source, name) {
	const tokens = (
		source.match(
			/\/\*[\s\S]*?\*\/|;[^\r\n]*|"(?:`[\s\S]|[^"`])*"|'(?:`[\s\S]|[^'`])*'|[A-Za-z_]\w*|:=|[^\s]/g
		) || []
	).filter((token) => !token.startsWith(';') && !token.startsWith('/*'));
	let depth = 0;
	for (let i = 0; i < tokens.length; i += 1) {
		if (
			depth === 0 &&
			tokens[i] === name &&
			tokens[i + 1] === '(' &&
			tokens[i + 2] === ')' &&
			tokens[i + 3] === '{'
		) {
			let end = i + 4;
			let braces = 1;
			while (end < tokens.length && braces > 0) {
				if (tokens[end] === '{') braces += 1;
				if (tokens[end] === '}') braces -= 1;
				end += 1;
			}
			return braces === 0 ? tokens.slice(i + 4, end - 1) : [];
		}
		if (tokens[i] === '{') depth += 1;
		if (tokens[i] === '}') depth -= 1;
	}
	return [];
}

/** Requires the WebView host, the window's only form, to consume the app's canonical dimensions. */
function resolvesUpdateGeometry(source) {
	const contains = (tokens, sequence) =>
		tokens.some((_, i) => sequence.every((value, j) => tokens[i + j] === value));
	const resolve = ['Geo', ':=', 'WebViewHost', '.', 'AppGeometry', '(', '"update_check"', ')'];
	const web = ahkBody(source, '_UpdateCheck_Open');
	return (
		contains(web, resolve) &&
		contains(web, [
			'G',
			'.',
			'Add',
			'(',
			'"Text"',
			',',
			'"x0 y0 w"',
			'.',
			'Geo',
			'.',
			'w',
			'.',
			'" h"',
			'.',
			'Geo',
			'.',
			'h',
			',',
			'""',
			')'
		]) &&
		contains(web, [
			'G',
			'.',
			'Show',
			'(',
			'"w"',
			'.',
			'Geo',
			'.',
			'w',
			'.',
			'" h"',
			'.',
			'Geo',
			'.',
			'h',
			')'
		])
	);
}

const updateGeometryFixture = `
_UpdateCheck_Open() {
 Geo := WebViewHost.AppGeometry("update_check")
 G.Add("Text", "x0 y0 w" . Geo.w . " h" . Geo.h, "")
 G.Show("w" . Geo.w . " h" . Geo.h)
}
`;
assert.equal(
	resolvesUpdateGeometry(updateGeometryFixture),
	true,
	'actual paired geometry consumption'
);
for (const [name, source] of [
	['wrong app', updateGeometryFixture.replaceAll('"update_check"', '"another_app"')],
	['height mirror', updateGeometryFixture.replaceAll('Geo.h', '440')],
	['width mirror', updateGeometryFixture.replaceAll('Geo.w', '480')],
	['missing web owner', updateGeometryFixture.replace('_UpdateCheck_Open()', 'Sibling()')],
	['commented example', `/*${updateGeometryFixture}*/`],
	['quoted example', `Example := '${updateGeometryFixture}'`],
	[
		'call without definition',
		updateGeometryFixture.replace('_UpdateCheck_Open() {', '_UpdateCheck_Open()\nOther() {')
	],
	[
		'foreign height at show',
		updateGeometryFixture.replace(
			'G.Show("w" . Geo.w . " h" . Geo.h)',
			'G.Show("w" . Geo.w . " h" . Other.h)'
		)
	]
])
	assert.equal(resolvesUpdateGeometry(source), false, `update geometry counterexample: ${name}`);

// ── macOS: each module must DEFER to the manifest, never hardcode a size ──────
// id → module file (relative to apps/ergoptia/macos).
const MACOS_MODULES = {
	config_cleanup: 'settings/ui/cleanup.lua',
	emulation_picker: 'layouts/ui/emulation_picker.lua',
	hotstring_palette: 'hotstrings/ui/hotstring_palette.lua',
	action_picker: 'shortcuts/ui/action_picker/init.lua',
	hotstrings_config_window: 'hotstrings/ui/hotstrings_config_window/init.lua',
	prompt_editor: 'ai/ui/prompt_editor/init.lua',
	changelog: 'updater/ui/changelog/init.lua',
	model_browser: 'ai/ui/model_browser/init.lua',
	hotstring_editor: 'hotstrings/ui/hotstring_editor/init.lua',
	personal_info_editor: 'hotstrings/ui/personal_info_editor/init.lua',
	onboarding: 'onboarding/ui/init.lua',
	paths_editor: 'settings/ui/menu/paths.lua',
	layout_manager: 'layouts/ui/layout_manager/init.lua',
	layout_editor_window: 'layouts/ui/layout_manager/init.lua',
	healthcheck: 'diagnostics/ui/healthcheck/core.lua',
	error_dialog: 'diagnostics/ui/error_dialog.lua',
	field_report: 'diagnostics/ui/field_check/field_report_window.lua',
	permission_dialog: 'onboarding/ui/permission_dialog/init.lua',
	download_window: 'updater/ui/download_window/init.lua',
	update_check: 'updater/ui/update_check.lua',
	user_workflows: 'shortcuts/ui/menu/user_workflows.lua',
	keep_awake_library: 'menu/ui/keep_awake_library.lua',
	ergotype: 'layouts/ui/ergotype.lua'
};

// Apps deliberately not value-checked on macOS, each with the reason. A stale
// entry (app gone from the manifest) fails, so this cannot quietly rot.
const MACOS_EXCLUSIONS = {
	token_prompt:
		'no macOS reader since the custom-model dialog left with the model selector page ' +
		'(2026-10-27); the Hugging Face login that shares its title sizes its own frame',
	metrics_apps:
		'sizes itself to the screen (sf.w - 100), by design — the manifest value is honoured only by Linux',
	metrics_typing:
		'sizes itself to the screen (sf.w - 100), by design — the manifest value is honoured only by Linux',
	numeric_prompt:
		'no macOS host — hs.dialog asks for a number natively, so there is no window ' +
		'to size. Linux has no native numeric dialog and needs a webview to ask at all'
};

// ── Windows: geometry literals that must equal the manifest value ────────────
// Each app lists RegExp builders; `m` is the manifest entry. Two host forms:
// literal `w<W> h<H>` (Show/placeholder) and `NAME_WIDTH := <W>` globals. The
// value is always interpolated from the manifest so this cannot pass on drift.
const WINDOWS_APPS = {
	ergotype: {
		file: 'layouts/ui/typing_trainer_window.ahk',
		// The window passes the app id through its constant, read from the
		// generated app ids of apps.manifest.json (_generated/window_titles.ahk).
		checks: () => [
			/TYPING_TRAINER_APP_ID := WindowApp\.ERGOTYPE\b/,
			/WebViewHost\.TryOpen\(\s*TYPING_TRAINER_APP_ID\b/
		]
	},
	field_report: {
		file: 'diagnostics/ui/field_check/field_report.ahk',
		// The WebViewHost base sizes the window from the manifest entry, as for
		// config_cleanup below.
		checks: () => [
			/class FieldReportWindow extends WebViewHost/,
			/Host\.AppId\s*:=\s*"field_report"/,
			/^(?![\s\S]*_Geometry\(\)\s*\{)/
		]
	},
	config_cleanup: {
		file: 'settings/ui/cleanup.ahk',
		checks: () => [
			/class ConfigCleanupWindow extends WebViewHost/,
			/Host\.AppId\s*:=\s*"config_cleanup"/,
			// The base WebViewHost._Geometry reads the manifest and keeps the window
			// inside the work area; the host no longer overrides it.
			/^(?![\s\S]*_Geometry\(\)\s*\{)/
		]
	},
	hotstring_editor: {
		file: 'hotstrings/ui/personal_toml_editor_webview.ahk',
		checks: (m) => [new RegExp(`\\bw${m.width}\\s+h${m.height}\\b`)]
	},
	healthcheck: {
		file: 'diagnostics/ui/healthcheck/core.ahk',
		checks: (m) => [
			new RegExp(`HC_WIDTH\\s*:=\\s*${m.width}\\b`),
			new RegExp(`HC_HEIGHT\\s*:=\\s*${m.height}\\b`)
		]
	},
	error_dialog: {
		file: 'diagnostics/ui/error_dialog.ahk',
		checks: (m) => [
			new RegExp(`ED_WIDTH\\s*:=\\s*${m.width}\\b`),
			new RegExp(`ED_HEIGHT\\s*:=\\s*${m.height}\\b`)
		]
	},
	changelog: {
		file: 'updater/ui/changelog/init.ahk',
		checks: (m) => [new RegExp(`\\bw${m.width}\\s+h${m.height}\\b`)]
	},
	model_browser: {
		file: 'ai/ui/model_browser/init.ahk',
		checks: (m) => [new RegExp(`\\bw${m.width}\\s+h${m.height}\\b`)]
	},
	hotstrings_config_window: {
		file: 'hotstrings/ui/hotstrings_config_window/webview.ahk',
		checks: (m) => [
			new RegExp(`HCWWEB_WIDTH\\s*:=\\s*${m.width}\\b`),
			new RegExp(`HCWWEB_HEIGHT\\s*:=\\s*${m.height}\\b`)
		]
	},
	prompt_editor: {
		file: 'ai/ui/prompt_editor/init.ahk',
		checks: (m) => [
			new RegExp(`PROMPTED_WIDTH\\s*:=\\s*${m.width}\\b`),
			new RegExp(`PROMPTED_HEIGHT\\s*:=\\s*${m.height}\\b`)
		]
	},
	onboarding: {
		file: 'onboarding/ui/webview.ahk',
		// Reads the manifest itself and bounds it by the work area, as the
		// config_cleanup host does: the check is that it reads its own entry.
		checks: () => [
			/ONBOARDING_APP_ID := "onboarding"/,
			/FileRead\(_SharedDir \. "\\ui\\apps\.manifest\.json"/,
			/Apps\[ONBOARDING_APP_ID\]/,
			/Geo := _OnbWeb_Geometry\(\)/
		]
	},
	paths_editor: {
		file: 'settings/ui/paths_editor/init.ahk',
		checks: (m) => [new RegExp(`\\bw${m.width}\\s+h${m.height}\\b`)]
	},
	layout_manager: {
		file: 'layouts/ui/layout_manager/init.ahk',
		checks: (m) => [new RegExp(`\\bw${m.width}\\s+h${m.height}\\b`)]
	},
	personal_info_editor: {
		file: 'hotstrings/ui/personal_info_editor/init.ahk',
		checks: (m) => [new RegExp(`\\bw${m.width}\\s+h${m.height}\\b`)]
	},
	action_picker: {
		file: 'shortcuts/ui/action_picker_webview.ahk',
		checks: (m) => [
			new RegExp(`ACTPICK_WIDTH\\s*:=\\s*${m.width}\\b`),
			new RegExp(`ACTPICK_HEIGHT\\s*:=\\s*${m.height}\\b`)
		]
	},
	emulation_picker: {
		file: 'layouts/ui/emulation_picker.ahk',
		// The WebViewHost base sizes the window from the manifest entry.
		checks: () => [/WebViewHost\.TryOpen\(\s*"emulation_picker"/, /^(?![\s\S]*_Geometry\(\)\s*\{)/]
	},
	hotstring_palette: {
		file: 'hotstrings/ui/hotstring_palette.ahk',
		// The WebViewHost base sizes the window from the manifest entry.
		checks: () => [/WebViewHost\.TryOpen\(\s*"hotstring_palette"/, /^(?![\s\S]*_Geometry\(\)\s*\{)/]
	},
	keep_awake_library: {
		file: 'shortcuts/engine/keep_awake_library_window.ahk',
		// Opened through WebViewHost.TryOpen under its manifest id; the base
		// _Geometry reads the manifest.
		checks: () => [/WebViewHost\.TryOpen\(\s*"keep_awake_library"/]
	},
	user_workflows: {
		file: 'shortcuts/engine/workflows/editor_host.ahk',
		// The WebViewHost base sizes the window from the manifest entry.
		checks: () => [/WebViewHost\.TryOpen\(\s*"user_workflows"/, /^(?![\s\S]*_Geometry\(\)\s*\{)/]
	},
	layout_editor_window: {
		file: 'layouts/ui/layout_manager/editor_window.ahk',
		// The layout editor's own window, opened through WebViewHost.TryOpen under
		// its manifest id.
		checks: () => [/WebViewHost\.TryOpen\(\s*"layout_editor_window"/]
	},
	update_check: {
		file: 'updater/ui/update_check.ahk',
		checks: () => [],
		validate: resolvesUpdateGeometry
	},
	download_window: {
		file: 'ai/engine/ollama/webview.ahk',
		checks: (m) => [
			new RegExp(`_OllamaWV_W\\s*:=\\s*${m.width}\\b`),
			new RegExp(`_OllamaWV_H\\s*:=\\s*${m.height}\\b`)
		]
	}
};

// Same contract as MACOS_EXCLUSIONS: a reason, or a check.
const WINDOWS_EXCLUSIONS = {
	permission_dialog:
		'no Windows host — it walks through a macOS privacy grant (System Settings > ' +
		'Privacy & Security), which Windows does not have',
	metrics_apps:
		'KLWV_Open sizes the dashboard to 70 % of the work area, capped 1300x800 — deliberately adaptive, ignores the manifest',
	metrics_typing:
		'KLWV_Open sizes the dashboard to 70 % of the work area, capped 1300x800 — deliberately adaptive, ignores the manifest',
	token_prompt:
		'no Windows host — the token dialog is a native InputBox, which has no manifest geometry',
	numeric_prompt:
		'no Windows host — InputBox asks for a number natively, same reason as ' +
		'token_prompt above. Linux has no equivalent and needs a webview to ask at all'
};

// The physical shortcut editor window (« Raccourcis physiques ») was removed on the
// maintainer's decision: a shortcut with a letter follows the keyboard layout. No
// menu row, window entry, page or locale string of it may come back by accident.
// The engine that delivers the physical slots a user already saved stays.
const canonicalMenu = require('../lib/menu-source.cjs').readMenuTables(parseToml);
const generatedMenu = JSON.parse(
	fs.readFileSync(path.join(ROOT, SP, '_shared/menu/data/menu_manifest.json'), 'utf8')
);
for (const [name, menu] of [
	['canonical', canonicalMenu],
	['generated', generatedMenu]
]) {
	assert.equal(
		menu.shortcuts_menu.filter((row) => row.id === 'physical_shortcuts_editor').length,
		0,
		`${name}: the physical shortcut editor row is removed`
	);
}
assert.equal(
	Object.hasOwn(readManifest(), 'physical_shortcuts'),
	false,
	'the physical shortcut editor has no window entry in apps.manifest.json'
);
assert.equal(
	fs.existsSync(path.join(ROOT, SP, '_shared/ui/physical_shortcuts')),
	false,
	'the physical shortcut editor page is removed'
);
const localeDirectory = path.join(ROOT, SP, '_shared/core/i18n/data/locales');
const localeFiles = fs.readdirSync(localeDirectory).filter((name) => name.endsWith('.json'));
assert.equal(localeFiles.length, LOCALE_COUNT, 'the removal must cover every shipped locale');
for (const name of localeFiles) {
	const locale = JSON.parse(fs.readFileSync(path.join(localeDirectory, name), 'utf8'));
	assert.deepEqual(
		Object.keys(locale).filter((key) => key.startsWith('physical_shortcuts.')),
		[],
		`${name}: no physical shortcut editor string remains`
	);
}

// ── Linux: the manager must resolve geometry generically, for every app ───────
// Linux is the one driver that already reads the manifest for all 14 ids, so the
// check is that it keeps doing so rather than growing per-app literals.
const LINUX_MANAGER = 'core/ui/ui/webview_manager.lua';

const errors = [];
const apps = readManifest();

// Native consoles share ratios rather than fixed webview dimensions. Linux has
// no native debug console; it deliberately has no opener or geometry consumer.
const consoleGeometry = JSON.parse(fs.readFileSync(MANIFEST, 'utf8')).native_windows?.console;
assert.ok(consoleGeometry, 'the native console geometry must exist');
for (const dimension of ['width_ratio', 'height_ratio']) {
	assert.ok(
		typeof consoleGeometry[dimension] === 'number' &&
			consoleGeometry[dimension] > 0 &&
			consoleGeometry[dimension] <= 1,
		`native console ${dimension} must be a finite screen ratio`
	);
}

/** Removes quoted examples and comments before finding native console references. */
function consoleCode(source, language) {
	if (language === 'lua') {
		return (
			source.match(
				/--\[(=*)\[[\s\S]*?\]\1\]|--[^\r\n]*|\[(=*)\[[\s\S]*?\]\2\]|"(?:\\[\s\S]|[^"\\])*"|'(?:\\[\s\S]|[^'\\])*'|[A-Za-z_]\w*|[^\s]/g
			) || []
		)
			.filter((token) => !token.startsWith('--') && !/^["'\[]/.test(token))
			.join(' ');
	}
	return source.replace(
		/\/\*[\s\S]*?\*\/|;[^\r\n]*|"(?:`[\s\S]|[^"`])*"|'(?:`[\s\S]|[^'`])*'/g,
		' '
	);
}

/** Counts live native API references, including protected calls and aliases. */
function consoleReferences(source, language) {
	const pattern =
		language === 'lua' ? /\bhs\s*\.\s*openConsole\b/g : /\b(?:ListVars|KeyHistory)\b/g;
	return [...consoleCode(source, language).matchAll(pattern)].length;
}

for (const [language, source, count] of [
	['lua', 'hs.openConsole(true)', 1],
	['lua', 'pcall(hs.openConsole, true)', 1],
	['lua', 'local open = hs.openConsole', 1],
	['lua', '-- hs.openConsole(true)\nlocal text = "hs.openConsole(true)"', 0],
	['lua', '--[=[hs.openConsole(true)]=]\nlocal text = [=[hs.openConsole(true)]=]', 0],
	['ahk', 'ListVars()\nKeyHistory()', 2],
	['ahk', 'Open := ListVars', 1],
	['ahk', '; ListVars()\nText := "KeyHistory()"\n/* ListVars() */', 0]
]) {
	assert.equal(
		consoleReferences(source, language),
		count,
		`native console scanner fixture: ${source}`
	);
}

/** Visits production source files, excluding tests and external/generated code. */
function productionSources(directory, extension) {
	return fs.readdirSync(directory, { withFileTypes: true }).flatMap((entry) => {
		if (['tests', 'vendor', '_generated'].includes(entry.name)) return [];
		const absolute = path.join(directory, entry.name);
		if (entry.isDirectory()) return productionSources(absolute, extension);
		return entry.name.endsWith(extension) ? [absolute] : [];
	});
}

for (const [driver, language, owner, expected] of [
	['macos', 'lua', 'diagnostics/ui/console_window.lua', 1],
	['windows', 'ahk', 'diagnostics/adapters/console_window.ahk', 2]
]) {
	const directory = path.join(ROOT, SP, driver);
	const files = productionSources(directory, `.${language}`);
	assert.ok(files.length > 100, `${driver} console guard must scan the production tree`);
	let owned = 0;
	for (const absolute of files) {
		const count = consoleReferences(fs.readFileSync(absolute, 'utf8'), language);
		const relative = path.relative(directory, absolute).replace(/\\/g, '/');
		if (relative === owner) owned += count;
		else if (count)
			errors.push(`${driver}/${relative}: native console access must use the console window owner`);
	}
	assert.equal(owned, expected, `${driver} console owner must exercise the native APIs`);
	const source = fs.readFileSync(
		path.join(directory, 'diagnostics/ui/console_window.' + language),
		'utf8'
	);
	assert.ok(
		source.includes('apps.manifest.json') && source.includes('native_windows'),
		`${driver} console owner must read the shared geometry`
	);
}

// ---- macOS defer checks --------------------------------------------------
const sessionHost = luaCode(
	fs.readFileSync(path.join(ROOT, SP, 'macos', MACOS_SESSION_HOST), 'utf8')
);
if (
	!/\bui_builder\.get_app_geometry\(self\.app_id\)/.test(sessionHost) ||
	/get_centered_frame\(\s*\d/.test(sessionHost)
)
	errors.push(`macos/${MACOS_SESSION_HOST}: must size its window from the caller's app id`);
/** Reads a shared Lua module by its require name. */
const readShared = (name) =>
	fs.readFileSync(path.join(ROOT, SP, '_shared', `${name.split('.').join('/')}.lua`), 'utf8');
for (const [id, rel] of Object.entries(MACOS_MODULES)) {
	if (!apps[id]) {
		errors.push(`manifest is missing app id "${id}" (referenced by macOS ${rel})`);
		continue;
	}
	const abs = path.join(ROOT, SP, 'macos', rel);
	const src = fs.readFileSync(abs, 'utf8');
	if (!resolvesMacosGeometry(src, id) && !delegatesToSessionHost(src, id, readShared)) {
		errors.push(`macos/${rel}: must resolve geometry via ui_builder.get_app_geometry("${id}")`);
	}
	if (/get_centered_frame\(\s*\d/.test(src)) {
		errors.push(
			`macos/${rel}: hardcoded numeric size passed to get_centered_frame — must use geo.width/geo.height`
		);
	}
	if (/math\.min\(\s*\d+\s*,\s*math\.floor/.test(src)) {
		errors.push(
			`macos/${rel}: hardcoded clamp max in math.min(<number>, math.floor(...)) — must use geo.width/geo.height`
		);
	}
}

// ---- Windows value checks ------------------------------------------------
for (const [id, spec] of Object.entries(WINDOWS_APPS)) {
	const m = apps[id];
	if (!m) {
		errors.push(`manifest is missing app id "${id}" (referenced by Windows ${spec.file})`);
		continue;
	}
	const abs = path.join(ROOT, SP, 'windows', spec.file);
	const src = fs.readFileSync(abs, 'utf8');
	if (spec.validate && !spec.validate(src)) {
		errors.push(
			`windows/${spec.file}: both actual update-check hosts must consume canonical app geometry`
		);
	}
	for (const re of spec.checks(m)) {
		if (!re.test(src)) {
			errors.push(
				`windows/${spec.file}: geometry for "${id}" does not match manifest (${m.width}x${m.height}); expected /${re.source}/`
			);
		}
	}
}

// ---- Linux: generic manifest resolution, no per-app literals ---------------
const linuxAbs = path.join(ROOT, SP, 'linux', LINUX_MANAGER);
const linuxSrc = fs.readFileSync(linuxAbs, 'utf8');
if (!/apps\.manifest\.json/.test(linuxSrc)) {
	errors.push(
		`linux/${LINUX_MANAGER}: must resolve window geometry from _shared/ui/apps.manifest.json`
	);
}
if (!/manifest\.apps\[\s*app_name\s*\]/.test(linuxSrc)) {
	errors.push(
		`linux/${LINUX_MANAGER}: geometry lookup must be keyed by the app id (manifest.apps[app_name]), not per-app branches`
	);
}
// A per-app size literal here would be a second source of truth. The generic
// fallback defaults are the one allowed set of numbers, so they are exempted —
// and separately required NOT to coincide with any real app's geometry, since a
// silent fallback that happens to match would be indistinguishable from a hit.
const LINUX_FALLBACK = { width: 800, height: 600, min_width: 400, min_height: 300 };
for (const [id, m] of Object.entries(apps)) {
	for (const dim of ['width', 'height']) {
		if (m[dim] === LINUX_FALLBACK[dim]) continue;
		// (?<![\w_]) so `min_height = 300` is not read as a `height` literal — the
		// fallback's min_height happens to equal paths_editor's height.
		const re = new RegExp(`(?<![\\w_])${dim}\\s*=\\s*${m[dim]}\\b`);
		if (re.test(linuxSrc)) {
			errors.push(
				`linux/${LINUX_MANAGER}: hardcodes ${dim} ${m[dim]} — that is "${id}"'s manifest value, read it from the manifest`
			);
		}
	}
}
for (const [id, m] of Object.entries(apps)) {
	if (m.width === LINUX_FALLBACK.width && m.height === LINUX_FALLBACK.height) {
		errors.push(
			`apps.manifest.json: "${id}" is ${m.width}x${m.height}, identical to the Linux manager's fallback size — ` +
				'a manifest miss would then be invisible. Change the app size or the fallback.'
		);
	}
}

// ---- Coverage completeness: every manifest app, on every driver ------------
// Derived from the manifest so a new app is guarded the day it is added.
const DRIVERS = [
	{ name: 'macOS', covered: MACOS_MODULES, excluded: MACOS_EXCLUSIONS },
	{ name: 'Windows', covered: WINDOWS_APPS, excluded: WINDOWS_EXCLUSIONS },
	{ name: 'Linux', covered: apps, excluded: {} } // generic reader covers every id
];
for (const d of DRIVERS) {
	for (const id of Object.keys(apps)) {
		if (d.covered[id] || d.excluded[id]) continue;
		errors.push(
			`${d.name}: app "${id}" is in apps.manifest.json but neither geometry-checked nor excluded — ` +
				'add a check, or an EXCLUSIONS entry saying why it cannot have one.'
		);
	}
	for (const id of Object.keys(d.excluded)) {
		if (!apps[id]) {
			errors.push(
				`${d.name}: EXCLUSIONS names "${id}", which is not in apps.manifest.json — stale entry, delete it.`
			);
		}
	}
}

// ---- « maximized »: an app the manifest opens maximized does so everywhere -----
// Ergopti Studio opened at its 1180x820 manifest size centred on a 150 % display,
// taller than the screen, so its title bar and its buttons were out of reach.
// The manifest's « maximized » key is read by each host, and the Windows host
// keeps every window inside the work area.
{
	const read = (rel) => fs.readFileSync(path.join(ROOT, SP, rel), 'utf8');
	const maximizedApps = Object.keys(apps).filter((id) => apps[id].maximized === true);
	if (!maximizedApps.includes('layout_editor_window')) {
		errors.push('apps.manifest.json: Ergopti Studio (layout_editor_window) must open maximized.');
	}
	for (const id of Object.keys(apps)) {
		if ('maximized' in apps[id] && typeof apps[id].maximized !== 'boolean') {
			errors.push(`apps.manifest.json: "${id}".maximized must be a boolean.`);
		}
	}
	const windowsHost = read('windows/core/ui/engine/webview/utils.ahk');
	const geometry = (windowsHost.match(/\n\t\t_Geometry\(\) \{[\s\S]*?\n\t\t\}/) || [''])[0];
	if (!/Entry\["maximized"\]/.test(geometry) || !/MonitorGetWorkArea/.test(geometry)) {
		errors.push(
			'Windows: WebViewHost._Geometry must read « maximized » and clamp to the work area.'
		);
	}
	if (!/Geo\.maximized \? " Maximize"/.test(windowsHost)) {
		errors.push('Windows: WebViewHost must show a « maximized » app with the Maximize option.');
	}
	if (
		// The page then takes the keyboard (PCK-16) before the safety flush.
		!/WebView_FitToWindow\(this\.Controller\)\s*\n\s*if this\.CloseRequested\s*\n\s*return false\s*\n\s*; An activated window hands its keyboard to the page \(PCK-16\)\.\s*\n\s*if !Opts\.Get\("NoActivate", false\)\s*\n\s*WebView_TakeFocus\(this\.Controller\)\s*\n\s*if this\.CloseRequested\s*\n\s*return false\s*\n\s*\n\s*; ── Safety flush/.test(
			windowsHost
		)
	) {
		errors.push(
			'Windows: the first fit after navigation must size the controller to the window, not the placeholder.'
		);
	}
	const linuxHost = read('linux/core/ui/ui/webview_manager.lua');
	if (
		!/maximized\s*=\s*app\.maximized == true/.test(linuxHost) ||
		!/window:maximize\(\)/.test(linuxHost)
	) {
		errors.push('Linux: webview_manager must read « maximized » and maximize the GTK window.');
	}
	const macBuilder = read('macos/core/ui/ui/builder.lua');
	if (
		!/maximized\s*=\s*entry\.maximized == true/.test(macBuilder) ||
		!/function M\.get_app_frame/.test(macBuilder)
	) {
		errors.push('macOS: ui_builder must read « maximized » and offer get_app_frame.');
	}
	if (
		!/frame = ui_builder\.get_app_frame\(geo\)/.test(
			read('macos/layouts/ui/layout_manager/init.lua')
		)
	) {
		errors.push('macOS: the Studio window must open at ui_builder.get_app_frame(geo).');
	}
}

if (errors.length > 0) {
	console.error(
		'\x1b[31m[ERROR] Webview geometry is not single-sourced from apps.manifest.json:\x1b[0m'
	);
	for (const e of errors) console.error('    ' + e);
	process.exit(1);
}

const excluded = Object.keys(MACOS_EXCLUSIONS).length + Object.keys(WINDOWS_EXCLUSIONS).length;
const total = Object.keys(MACOS_MODULES).length + Object.keys(WINDOWS_APPS).length;
console.log(
	`\x1b[32m[OK] Webview geometry single-sourced — ${Object.keys(apps).length} manifest apps, all accounted for on three drivers: ` +
		`${Object.keys(MACOS_MODULES).length} macOS modules defer to get_app_geometry, ` +
		`${Object.keys(WINDOWS_APPS).length} Windows hosts match the manifest, ` +
		`Linux resolves every id generically (${total} value checks, ${excluded} documented exclusions).\x1b[0m`
);
