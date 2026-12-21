// tools/test/test-tap-dance-fields-single-source.cjs

/**
 * ==============================================================================
 * MODULE: One Spelling For The Tap-Dance Fields
 * DESCRIPTION:
 * A tap dance is written in tap_hold.toml as six fields of a key
 * (double_tap_action … hold_after_triple_tap), carried between the three OS.
 * Their names are declared once, in _shared/tap_hold/data/shared_file.toml
 * [tap_dance]: the Lua drivers read them there, and the AutoHotkey loader,
 * which cannot read that file at its include position, spells them in
 * TapDanceTapFields and TapDanceHoldFields.
 *
 * WHAT IS CHECKED:
 * The AutoHotkey lists equal the shared ones, in order; the Linux engine
 * spells none of them; the cross-driver corpus has the size both replays pin;
 * every key the AutoHotkey hotkeys bind has its native key name.
 * ==============================================================================
 */

'use strict';

const fs = require('fs');
const path = require('path');

const ROOT = path.resolve(__dirname, '..', '..');
const SP = path.join(ROOT, 'apps', 'ergoptia');
const SHARED_FILE = path.join(SP, '_shared', 'tap_hold', 'data', 'shared_file.toml');
const AHK_LOADER = path.join(SP, 'windows', 'tap_hold', 'engine', 'loader.ahk');
const AHK_DANCE = path.join(SP, 'windows', 'tap_hold', 'engine', 'tap_dance.ahk');
const AHK_KEYS = path.join(SP, 'windows', 'tap_hold', 'engine', 'tap_dance_keys.ahk');
const AHK_CORPUS = path.join(SP, 'windows', 'tests', 'meta', 'corpus', 'test_corpus_tap_dance.ahk');
const LUA_CONTRACT = path.join(SP, '_shared', 'tests', 'lua', 'keyboard', 'tap_dance_contract.lua');
const LINUX_ENGINE = path.join(SP, 'linux', 'tap_hold', 'engine', 'engine.lua');
const VECTORS = path.join(SP, '_shared', 'tests', 'corpus', 'tap_dance', 'vectors.json');

const errors = [];
const read = (file) => fs.readFileSync(file, 'utf8').replace(/^\uFEFF/, '');

/** The string list of a `name = [ ... ]` line. */
function list(text, pattern, where) {
	const found = text.match(pattern);
	if (!found) {
		errors.push(`${where} declares no such list (${pattern}).`);
		return [];
	}
	return [...found[1].matchAll(/"([a-z_]+)"/g)].map((match) => match[1]);
}

const shared = read(SHARED_FILE);
const section = shared.slice(shared.indexOf('[tap_dance]'));
const sharedTaps = list(section, /^tap_fields\s*=\s*\[([^\]]*)\]/m, 'shared_file.toml [tap_dance]');
const sharedHolds = list(
	section,
	/^hold_fields\s*=\s*\[([^\]]*)\]/m,
	'shared_file.toml [tap_dance]'
);
if (sharedTaps.length !== 3 || sharedHolds.length !== 3) {
	errors.push('shared_file.toml [tap_dance] must name the fields of counts 2, 3 and 4.');
}

const loader = read(AHK_LOADER);
const ahkTaps = list(loader, /^TapDanceTapFields\(\)\s*=>\s*\[([^\]]*)\]/m, 'loader.ahk');
const ahkHolds = list(loader, /^TapDanceHoldFields\(\)\s*=>\s*\[([^\]]*)\]/m, 'loader.ahk');
if (JSON.stringify(ahkTaps) !== JSON.stringify(sharedTaps)) {
	errors.push(
		`loader.ahk TapDanceTapFields ${JSON.stringify(ahkTaps)} is not ${JSON.stringify(sharedTaps)}.`
	);
}
if (JSON.stringify(ahkHolds) !== JSON.stringify(sharedHolds)) {
	errors.push(
		`loader.ahk TapDanceHoldFields ${JSON.stringify(ahkHolds)} is not ${JSON.stringify(sharedHolds)}.`
	);
}

const engine = read(LINUX_ENGINE)
	.split('\n')
	.map((line) => line.replace(/--.*$/, ''))
	.join('\n');
for (const field of [...sharedTaps, ...sharedHolds]) {
	if (engine.includes(`"${field}"`))
		errors.push(`linux engine.lua spells the field "${field}" itself.`);
}

const cases = JSON.parse(read(VECTORS)).cases.length;
const luaCount = Number((read(LUA_CONTRACT).match(/M\.CASE_COUNT = (\d+)/) || [])[1]);
const ahkCount = Number((read(AHK_CORPUS).match(/_CTD_CASE_COUNT := (\d+)/) || [])[1]);
if (luaCount !== cases || ahkCount !== cases) {
	errors.push(
		`tap_dance/vectors.json has ${cases} cases; the Lua contract pins ${luaCount}, the AHK replay ${ahkCount}.`
	);
}

const bound = [...read(AHK_KEYS).matchAll(/TapDanceKeyDown\("([a-z_]+)"\)/g)].map(
	(match) => match[1]
);
const named = read(AHK_DANCE).match(/static Names := Map\(([\s\S]*?)\)\n/);
for (const key of bound) {
	if (!named || !named[1].includes(`"${key}"`))
		errors.push(`tap_dance.ahk has no native key name for "${key}".`);
}
if (bound.length === 0) errors.push('tap_dance_keys.ahk binds no key.');

if (errors.length > 0) {
	console.error('\x1b[31m[FAIL] the tap-dance fields are not one spelling:\x1b[0m');
	for (const e of errors) console.error('    - ' + e);
	process.exit(1);
}
console.log(
	`\x1b[32m[OK] tap dance: ${sharedTaps.length + sharedHolds.length} fields spelled once, ` +
		`${cases} corpus cases pinned on both replays, ${bound.length} AutoHotkey keys bound.\x1b[0m`
);
