// tools/test/test-user-facing-runtime-names.cjs

/**
 * ==============================================================================
 * MODULE: User-Facing Runtime Names Gate
 * DESCRIPTION:
 * Refuses a user-facing text that names the runtime a driver is built on,
 * AutoHotkey or Hammerspoon, outside a reasoned allowlist: every value of the
 * locale catalogues and every literal of the shared menu data. The
 * application is Ergoptia to the user on every OS.
 *
 * WHY:
 * Menus, dialogs and reasons said « Hammerspoon console », « relaunch
 * Hammerspoon » or « in front of AutoHotkey », and a notification header read
 * « AutoHotkey 64-bit » (maintainer request, 2026-12-21: « tout mettre sous la
 * forme Ergoptia »). A text keeps a runtime name only where the user needs it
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
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');

const paths = require('#paths');

const LOCALES = paths.abs('i18n.package', 'locales');
const MENU_TOML = paths.abs('ergoptia.shared', 'menu', 'data', 'menu.toml');
const RUNTIME_NAMES = /autohotkey|hammerspoon/i;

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

// 1. The scanner can fail.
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
