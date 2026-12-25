// tools/test/test-tap-dance-fields-single-source.cjs

/**
 * ==============================================================================
 * MODULE: One Maximum And One Spelling For A Tap Dance
 * DESCRIPTION:
 * How many taps a tap dance counts, and the names of its fields in
 * tap_hold.toml, are declared once: [tap_dance] of the shared file spec
 * (max_tap_count, tap_field, hold_field). The maximum was first typed in ten
 * places (the machine, its AutoHotkey port, both loaders, both menus, the menu
 * source, the locales and two tests), so raising it meant finding them all.
 *
 * WHAT IS CHECKED:
 * 1. No other production file spells a field of a count or a word for one
 *    (double, triple…), and no line of the tap-dance code holds a whole number
 *    near the maximum. The shipped defaults may name a slot they set.
 * 2. The menu and the messages take the number as a placeholder.
 * 3. The JSON Schema block is the one its generator writes.
 * 4. The corpus has the size both replays pin, and every key the AutoHotkey
 *    hotkeys bind has its native key name.
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const path = require('node:path');
const { execFileSync } = require('node:child_process');
const { REPO_ROOT, shared, sharedRel } = require('../lib/paths.cjs');
const { SPEC_FILE, load } = require('../lib/features/tap-dance-fields.cjs');
const { generate } = require('../codegen/actions/codegen-tap-dance-schema.cjs');
const { abs, expand } = require('#paths');

const errors = [];
const read = (file) => fs.readFileSync(file, 'utf8').replace(/^\uFEFF/, '');
const fields = load();
const windows = (rel) => path.join(abs('ergoptia.windows'), rel);

/** Files that may spell a slot: the spec's own schema output and the shipped values. */
const MAY_NAME_A_SLOT = new Set([
	sharedRel('settings/data/config_schema/tap_hold.schema.json'),
	sharedRel('tap_hold/data/defaults.toml')
]);
const COMMENT = { '.lua': /--.*$/, '.ahk': /(^|\s);.*$/, '.toml': /#.*$/ };
const FIELD_OF_A_COUNT = new RegExp(
	`\\b(?:${[...fields.taps.values(), ...fields.holds.values()]
		.map((field) => field.replace(/\d+$/, ''))
		.filter((prefix, index, all) => all.indexOf(prefix) === index)
		.join('|')})\\d+\\b`
);
const WORD_FOR_A_COUNT = /\b(?:double|triple|quadruple|quintuple)_tap\b/i;
const NEAR_THE_MAXIMUM = new RegExp(
	`(?<![\\w.{])(?:${[fields.max - 1, fields.max, fields.max + 1].join('|')})(?![\\w.])`
);

/** Whether a line of code belongs to the tap dance. */
const isDanceFile = (file) => /tap_dance/.test(path.basename(file));
const mentionsDance = (line) => /dance/i.test(line);

const SCANNED_ROOTS = [
	abs('ergoptia.shared'),
	abs('ergoptia.windows'),
	abs('ergoptia.macos'),
	abs('ergoptia.linux')
];
const tracked = execFileSync(
	'git',
	['ls-files', '--cached', '--others', '--exclude-standard', '--', ...SCANNED_ROOTS],
	{ cwd: REPO_ROOT, encoding: 'utf8', maxBuffer: 1 << 28 }
)
	.split('\n')
	.filter((file) => /\.(lua|ahk|toml)$/.test(file) && !/(^|\/)(tests|_generated)\//.test(file));
let scanned = 0;
for (const file of tracked) {
	const full = path.join(REPO_ROOT, file);
	if (full === SPEC_FILE || MAY_NAME_A_SLOT.has(file) || !fs.existsSync(full)) continue;
	const text = read(full);
	if (!/dance|tap_action|hold_after/i.test(text)) continue;
	scanned += 1;
	text.split('\n').forEach((raw, index) => {
		const code = raw.replace(COMMENT[path.extname(file)], '');
		const where = `${file}:${index + 1}`;
		const field = code.match(FIELD_OF_A_COUNT);
		if (field) errors.push(`${where} spells the slot "${field[0]}": derive it.`);
		if (WORD_FOR_A_COUNT.test(code)) errors.push(`${where} names a number of taps: ${code.trim()}`);
		if ((isDanceFile(file) || mentionsDance(code)) && NEAR_THE_MAXIMUM.test(code))
			errors.push(`${where} holds a number near the maximum of taps: ${code.trim()}`);
	});
}
if (scanned < 8) errors.push(`only ${scanned} files mention the tap dance: the scan is broken.`);

const locales = fs.readdirSync(shared('core/i18n/data/locales')).filter((f) => f.endsWith('.json'));
for (const name of locales) {
	const strings = JSON.parse(read(shared(`core/i18n/data/locales/${name}`)));
	for (const key of ['menu.tapholds.key_dance_tap', 'menu.tapholds.key_dance_hold']) {
		if ((String(strings[key]).match(/%s/g) || []).length !== 2)
			errors.push(`${name}: ${key} needs %s for the number of taps and %s for the slot.`);
	}
	const refusal = String(strings['notify.tap_dance_too_many_taps']);
	if (
		!['{1}', '{2}', '{3}'].every((slot) => refusal.includes(slot)) ||
		/\d/.test(refusal.replace(/\{\d\}/g, ''))
	)
		errors.push(`${name}: notify.tap_dance_too_many_taps takes the maximum as {3}, never a digit.`);
}

const { current, next } = generate();
if (current !== next)
	errors.push('tap_hold.schema.json is stale: run npm run codegen:tap-dance-schema.');

const cases = JSON.parse(read(shared('tests/corpus/tap_dance/vectors.json'))).cases.length;
const luaCount = Number(
	(read(shared('tests/lua/keyboard/tap_dance_contract.lua')).match(/M\.CASE_COUNT = (\d+)/) ||
		[])[1]
);
const ahkCount = Number(
	(read(windows('tests/meta/keyboard/tap_hold/test_corpus_tap_dance.ahk')).match(
		/_CTD_CASE_COUNT := (\d+)/
	) || [])[1]
);
if (luaCount !== cases || ahkCount !== cases)
	errors.push(
		`tap_dance/vectors.json has ${cases} cases; the Lua contract pins ${luaCount}, the AHK replay ${ahkCount}.`
	);

const bound = [
	...read(windows('keyboard/adapters/tap_dance_keys.ahk')).matchAll(
		/TapDanceKeyDown\("([a-z_]+)"\)/g
	)
].map((match) => match[1]);
const named = read(windows('tap_hold/engine/tap_dance.ahk')).match(
	/static Names := Map\(([\s\S]*?)\)\n/
);
for (const key of bound) {
	if (!named || !named[1].includes(`"${key}"`))
		errors.push(`tap_dance.ahk has no native key name for "${key}".`);
}
if (bound.length === 0) errors.push('tap_dance_keys.ahk binds no key.');

if (errors.length > 0) {
	console.error('\x1b[31m[FAIL] the tap dance is not declared once:\x1b[0m');
	for (const e of errors) console.error('    - ' + e);
	process.exit(1);
}
console.log(
	`\x1b[32m[OK] tap dance: up to ${fields.max} taps, declared once (${scanned} files scanned), ` +
		`${cases} corpus cases pinned on both replays, ${bound.length} AutoHotkey keys bound.\x1b[0m`
);
