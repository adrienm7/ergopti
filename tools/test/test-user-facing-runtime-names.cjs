// tools/test/test-user-facing-runtime-names.cjs

/**
 * ==============================================================================
 * MODULE: User-Facing Runtime Names Gate
 * DESCRIPTION:
 * Refuses a user-facing text that names the runtime a driver is built on,
 * AutoHotkey or Hammerspoon, outside a reasoned allowlist: every value of the
 * locale catalogues and every literal of the shared menu data. The
 * user sees the application's own name on every OS.
 *
 * WHY:
 * Menus, dialogs and reasons said « Hammerspoon console », « relaunch
 * Hammerspoon » or « in front of AutoHotkey », and a notification header read
 * « AutoHotkey 64-bit » (maintainer request, 2026-12-21: « tout mettre sous la
 * forme <app> »). A text keeps a runtime name only where the user needs it
 * to act: a third-party AutoHotkey program, or a System Settings entry that
 * can read « Hammerspoon ».
 *
 * FEATURES & RATIONALE:
 * 1. Every locale, not only English: a translation can name the runtime when
 *    its English does not.
 * 2. An allowlisted key must still name a runtime in English, so a stale
 *    entry fails and the list only shrinks.
 * 3. The menu data's literals are read without comments and without i18n keys
 *    (a reason_key spells « autohotkey » in lower case as an identifier).
 * 4. A self-check runs the scanner on a planted catalogue, so the gate can fail.
 * 5. The macOS launcher's failure dialog shows a fail() text as is when no
 *    localized one is given: those texts and the fatal report's fallback titles
 *    and diagnostics name neither the runtime nor the former product.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');

const paths = require('#paths');
const products = require('../lib/product/products.cjs');

const LOCALES = paths.abs('i18n.package', 'locales');
const MENU_TOML = paths.abs('ergoptia.shared', 'menu', 'data', 'menu.toml');
const RUNTIME_NAMES = /autohotkey|hammerspoon/i;
// The launcher's executable target, the one holding main.swift, whatever its folder is called.
const LAUNCHER_TARGETS = paths.abs('ergoptia.shared', '..', 'macos', 'launcher', 'Sources');
const EXECUTABLE_TARGETS = fs
	.readdirSync(LAUNCHER_TARGETS)
	.filter((name) => fs.existsSync(path.join(LAUNCHER_TARGETS, name, 'main.swift')));
assert.equal(EXECUTABLE_TARGETS.length, 1, 'the launcher has one executable Swift target');
const [LAUNCHER_TARGET] = EXECUTABLE_TARGETS;
const LAUNCHER_MAIN = path.join(LAUNCHER_TARGETS, LAUNCHER_TARGET, 'main.swift');
const LAUNCHER_FATAL_REPORT = path.join(
	LAUNCHER_TARGETS,
	LAUNCHER_TARGET,
	'EmbeddedFatalReport.swift'
);
// The launcher's texts also must not name a former name of the application
// (the current one comes from products.json through Identifiers.App.displayName).
const FORMER_APP_NAMES = products
	.spellings()
	.filter((entry) => entry.kind === 'app.display' || entry.kind === 'app.file_stem')
	.map((entry) => entry.literal)
	.filter(
		(literal) =>
			literal !== products.name('app', 'display') && literal !== products.name('app', 'file_stem')
	);
assert.ok(FORMER_APP_NAMES.length > 0, 'the application has former names');
const LAUNCHER_NAMES = new RegExp(
	[
		'hammerspoon',
		...FORMER_APP_NAMES.map((name) => name.replace(/[.*+?^${}()|[\]\\]/g, '\\$&'))
	].join('|'),
	'i'
);

// Keys whose text must name a runtime, with the reason the user needs the name.
const ALLOWED = Object.freeze({
	'input_probe.hook_rehook_no':
		'names another AutoHotkey program the user runs, whose keyboard hook makes SendInput fall back',
	'shortcuts.screen_recording_required':
		'names the System Settings › Screen Recording entry the user must turn on; the embedded engine can be listed as « Hammerspoon »',
	'shortcuts.screen_recording_reset':
		'names the System Settings › Screen Recording entry the user must turn on; the embedded engine can be listed as « Hammerspoon »',
	'permission_dialog.accessibility.step_toggle':
		'names the System Settings › Accessibility entry the user must leave on; the embedded engine can be listed as « Hammerspoon »'
});

/**
 * The keys of a catalogue whose value names a runtime.
 * @param {Record<string, unknown>} catalogue
 * @returns {string[]}
 */
function namingKeys(catalogue) {
	return Object.keys(catalogue).filter(
		(key) => typeof catalogue[key] === 'string' && RUNTIME_NAMES.test(catalogue[key])
	);
}

/**
 * The menu data's string literals that name a runtime, comments and i18n keys left out.
 * @param {string} text The TOML source.
 * @returns {string[]} "line N: literal" entries.
 */
function namingMenuLiterals(text) {
	const found = [];
	text.split('\n').forEach((line, index) => {
		if (/^\s*#/.test(line)) return;
		for (const [, literal] of line.matchAll(/"((?:[^"\\]|\\.)*)"/g)) {
			if (/^[a-z0-9_.]+$/.test(literal)) continue;
			if (RUNTIME_NAMES.test(literal)) found.push(`line ${index + 1}: ${literal}`);
		}
	});
	return found;
}

/**
 * The string literals of Swift source, comments left out.
 * @param {string} text The Swift source.
 * @returns {string[]}
 */
function swiftLiterals(text) {
	const code = text
		.split('\n')
		.filter((line) => !/^\s*\/\//.test(line))
		.join('\n');
	return [...code.matchAll(/"((?:[^"\\\n]|\\.)*)"/g)].map((match) => match[1]);
}
/**
 * The literals a launcher failure dialog can show: each fail( call's arguments,
 * and the remap guardian sentence appended to a stopped runtime's text.
 * @param {string} text main.swift.
 * @returns {string[]} The naming literals.
 */
function launcherFailureLiterals(text) {
	const found = [];
	const spans = [];
	for (const match of text.matchAll(/\bfail\(/g)) {
		let depth = 0;
		let end = match.index + match[0].length - 1;
		for (; end < text.length; end++) {
			if (text[end] === '(') depth++;
			else if (text[end] === ')' && --depth === 0) break;
		}
		spans.push(text.slice(match.index, end + 1));
	}
	const guardian = /func remapGuardianExitDiagnostic[\s\S]*?\n\t\}\n/.exec(text);
	assert.ok(guardian, 'main.swift still words the remap guardian state of a stopped runtime');
	spans.push(guardian[0]);
	assert.ok(spans.length > 5, `the launcher's fail() calls are read (${spans.length})`);
	for (const span of spans)
		for (const literal of swiftLiterals(span))
			if (LAUNCHER_NAMES.test(literal)) found.push(literal);
	return found;
}
// 1. The scanner can fail.
assert.deepEqual(
	launcherFailureLiterals(
		'fail("Embedded Hammerspoon died.")\nfail("a")\nfail("b")\nfail("c")\nfail("d")\n' +
			`func remapGuardianExitDiagnostic() {\n\t\treturn "${FORMER_APP_NAMES[0]} rules"\n\t}\n`
	),
	['Embedded Hammerspoon died.', `${FORMER_APP_NAMES[0]} rules`]
);
assert.deepEqual(namingKeys({ a: 'Relaunch Hammerspoon.', b: 'Relaunch {@app}.', c: 3 }), ['a']);
assert.deepEqual(
	namingMenuLiterals(
		'# AutoHotkey menus\nreason_key = "platform_reason.autohotkey_x"\nlabel = "AutoHotkey"\n'
	),
	['line 3: AutoHotkey']
);

// 2. Every locale names a runtime only in an allowed key.
const files = fs.readdirSync(LOCALES).filter((name) => name.endsWith('.json'));
assert.ok(files.length >= 21, `the locale catalogues are read (${files.length})`);
const problems = [];
for (const file of files.sort()) {
	const catalogue = JSON.parse(fs.readFileSync(path.join(LOCALES, file), 'utf8'));
	for (const key of namingKeys(catalogue))
		if (!Object.hasOwn(ALLOWED, key))
			problems.push(`${file} ${key}: ${JSON.stringify(catalogue[key]).slice(0, 160)}`);
}
const english = JSON.parse(fs.readFileSync(path.join(LOCALES, 'en.json'), 'utf8'));
for (const key of Object.keys(ALLOWED))
	if (!(typeof english[key] === 'string' && RUNTIME_NAMES.test(english[key])))
		problems.push(`allowlist entry ${key} no longer names a runtime in en.json: remove it`);

// 3. The menu data's literals.
for (const literal of namingMenuLiterals(fs.readFileSync(MENU_TOML, 'utf8')))
	problems.push(`menu.toml ${literal}`);
// 4. The macOS launcher's failure dialog: every fail() text it shows when no
// localized one is given, and the fallback titles of a fatal report.
for (const literal of launcherFailureLiterals(fs.readFileSync(LAUNCHER_MAIN, 'utf8')))
	problems.push(`launcher main.swift ${literal}`);
for (const literal of swiftLiterals(fs.readFileSync(LAUNCHER_FATAL_REPORT, 'utf8')))
	if (LAUNCHER_NAMES.test(literal)) problems.push(`launcher EmbeddedFatalReport.swift: ${literal}`);

assert.equal(
	problems.length,
	0,
	'A user-facing text names AutoHotkey or Hammerspoon: write {@app} (or the OS name for a ' +
		'driver comparison), or add the key to ALLOWED with the reason the user needs the name.\n' +
		problems.join('\n')
);
console.log(
	`[OK] user-facing runtime names: ${files.length} catalogues and the menu data name AutoHotkey or Hammerspoon only in ${Object.keys(ALLOWED).length} reasoned keys.`
);
