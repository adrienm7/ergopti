// tools/test/test-action-catalogue-copilot.cjs

/**
 * ==============================================================================
 * MODULE: Copilot Action (catalogue, reasons, keystroke)
 * DESCRIPTION:
 * Pins the « Copilot » action of the shared action catalogue: offered on
 * Windows under the system heading, greyed on macOS and Linux with a reason
 * in every locale, and pressing the Copilot key's own chord.
 *
 * ROOT CAUSE ENCODED:
 * The maintainer asked (2026-12-21) for an action that opens Copilot the way
 * the Copilot key does, so a gesture, a shortcut or a tap-hold can do it. The
 * key's firmware sends LWin, LShift and F23 (docs/memory/windows-ahk.md
 * project-copilot-key-is-a-firmware-chord); Windows opens what its Copilot
 * key setting names. macOS and Linux have no Copilot.
 *
 * FEATURES & RATIONALE:
 * 1. Offer: Windows lists the action under the system heading; macOS and Linux
 *    do not, and name the Windows-only reason, translated in every locale.
 * 2. Label: every locale names the action and keeps the brand « Copilot ».
 * 3. Keystroke: the generated Windows emit table presses F23 under Win and
 *    Shift, and the Copilot key's native tap replays that same action instead
 *    of spelling the chord a second time.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');

const repoPaths = require('../lib/repo-paths.cjs');
const products = require('../lib/products.cjs');

// The driver tree's path id is named after the application.
const SP = repoPaths.abs(products.name('app', 'slug'));
const LOCALES = repoPaths.abs('i18n.package', 'locales');
const Generator = require('../codegen/codegen-action-catalogue.cjs');

const ID = 'copilot';
const LABEL_KEY = `sg_actions.${ID}`;
const REASON_KEY = 'platform_reason.action_copilot_is_windows';
const SYSTEM_HEADING = 'sg_actions.sg_order.header.system';

let failures = 0;

/**
 * Runs one named check and records its failure.
 * @param {string} name Check name.
 * @param {Function} fn Body that throws on failure.
 */
function check(name, fn) {
	try {
		fn();
		console.log(`  ok   ${name}`);
	} catch (error) {
		failures++;
		console.error(`  FAIL ${name}\n       ${error.message}`);
	}
}

const read = (...parts) => fs.readFileSync(path.join(...parts), 'utf8');
const registry = Generator.parseRegistry(
	read(SP, '_shared', 'shortcuts', 'data', 'actions', 'actions.toml')
);
const models = Object.fromEntries(
	['ahk', 'hs', 'linux'].map((d) => [d, Generator.buildModel(registry, d)])
);
const locales = Object.fromEntries(
	fs
		.readdirSync(LOCALES)
		.filter((f) => f.endsWith('.json'))
		.map((f) => [f.replace(/\.json$/, ''), JSON.parse(read(LOCALES, f))])
);

console.log('\n=== Copilot action ===');

check('Windows lists the action under the system heading', () => {
	const model = models.ahk;
	assert.ok(model.actions[ID], 'the Windows catalogue has the Copilot action');
	assert.equal(model.actions[ID].labelKey, LABEL_KEY);
	let heading = null;
	let found = null;
	for (const item of model.sgItems) {
		if (item.kind === 'heading') heading = item.key;
		if (item.kind === 'action' && item.id === ID) found = heading;
	}
	assert.equal(found, SYSTEM_HEADING, 'the action sits under the system heading');
});

check('macOS and Linux leave it out and name the Windows-only reason', () => {
	for (const driver of ['hs', 'linux']) {
		assert.equal(models[driver].actions[ID], undefined, `${driver} has no Copilot`);
		assert.equal(registry.sg_actions[ID][`reason_${driver}`], REASON_KEY, `${driver} reason`);
	}
});

check('every locale labels the action and explains the reason, keeping « Copilot »', () => {
	assert.equal(Object.keys(locales).length, 21, 'all 21 locales are read');
	for (const [code, strings] of Object.entries(locales)) {
		for (const key of [LABEL_KEY, REASON_KEY]) {
			assert.ok(
				typeof strings[key] === 'string' && strings[key].trim() !== '',
				`${key} in ${code}.json`
			);
			assert.ok(strings[key].includes('Copilot'), `${key} in ${code}.json names Copilot`);
		}
		assert.ok(strings[REASON_KEY].includes('F23'), `${REASON_KEY} in ${code}.json names the chord`);
	}
});

check('Windows presses F23 under Win and Shift, the Copilot key chord', () => {
	const source = read(SP, 'windows', '_generated', 'gesture_emit_actions.ahk');
	assert.ok(
		source.includes(`"${ID}", { Key: "F23", Mods: ["Win", "Shift"] }`),
		'the generated emit row presses Win+Shift+F23'
	);
});

check('the Copilot key replays this action instead of spelling the chord again', () => {
	const source = read(SP, 'windows', 'keyboard', 'engine', 'keys', 'copilot_chord.ahk');
	const body = source.match(/^CopilotReplayChord\([^)]*\) \{[\s\S]*?^\}/m);
	assert.ok(body, 'copilot_chord.ahk defines CopilotReplayChord');
	assert.ok(body[0].includes('GestureEmitActionsData()'), 'the replay reads the catalogue row');
	assert.ok(body[0].includes(`Rows["${ID}"]`), 'the replay uses the Copilot action');
	assert.ok(!/F23/.test(body[0]), 'the replay spells no chord of its own');
});

if (failures) {
	console.error(`\n[FAIL] ${failures} Copilot action check(s) failed.`);
	process.exit(1);
}
console.log(
	'\n[OK] The Copilot action is offered on Windows, explained elsewhere and presses the key.'
);
