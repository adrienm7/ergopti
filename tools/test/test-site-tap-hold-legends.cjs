// tools/test/test-site-tap-hold-legends.cjs

/**
 * ==============================================================================
 * MODULE: Site Tap-Hold Legends From Their Data
 * DESCRIPTION:
 * The plus variant's tap-hold keys on the site come from the drivers' defaults
 * (_shared/tap_hold/data/defaults.toml), not a hand-kept list (TODO, site
 * keyboards). Runs the site's derivation on the real file and on planted drift.
 *
 * FEATURES & RATIONALE:
 * 1. Every [hs_tap_hold] key of the defaults that changes its key shows its own
 *    tap and hold on the site's board, a Mac's, so a changed default changes the
 *    drawing; the ErgoDox shows the [tap_hold.keys.*] ones.
 * 2. A changed tap action reaches the derived legend: the derivation reads the
 *    file, it does not echo a fixed table.
 * 3. An unplaced key, an unnamed action and an empty table throw.
 * 4. siteKeyboard.js keeps no hand-kept tap-hold table and loads the defaults.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const { pathToFileURL } = require('node:url');
const { parse: parseToml } = require('smol-toml');
const repoPaths = require('../lib/repo-paths.cjs');

const ROOT = repoPaths.REPO_ROOT;
const SITE_LIB = path.join(ROOT, repoPaths.rel('site.lib'));
const DEFAULTS = path.join(
	ROOT,
	repoPaths.rel('ergoptia.shared'),
	'tap_hold',
	'data',
	'defaults.toml'
);

async function main() {
	const { tapHoldKeys } = await import(
		pathToFileURL(path.join(SITE_LIB, 'keyboard', 'tapHoldLegends.js')).href
	);
	const toml = fs.readFileSync(DEFAULTS, 'utf8');
	const derived = tapHoldKeys(toml);

	// 1. Each macOS default that changes a key shows on the site's board, a Mac's.
	const { SITE_GEOMETRY } = await import(
		pathToFileURL(path.join(SITE_LIB, 'keyboard', 'siteGeometry.js')).href
	);
	const changedKeys = Object.values(parseToml(toml).hs_tap_hold).filter(
		(entry) => entry.tap !== 'none' || entry.hold !== 'none'
	);
	const board = derived[SITE_GEOMETRY];
	assert.equal(
		Object.keys(board).length,
		changedKeys.length,
		'every macOS default that changes a key shows on the site board'
	);
	assert.equal(board.MetaLeft.hold, 'layer', 'the left Command hold opens the navigation layer');
	assert.deepEqual(board.AltLeft.hold, ['command', 'shift'], 'a chord keeps its two modifiers');
	// The ErgoDox shows the Windows and Linux defaults.
	assert.equal(derived.ergodox.L_T1.hold, 'layer', 'the ErgoDox shows tap-hold keys too');

	// Every key named is on the geometry drawn: keyviz refuses an unknown one.
	const { getGeometry } = await import('@ergopti/keyviz');
	for (const [type, keys] of Object.entries(derived)) {
		const ids = new Set(getGeometry(type).keys.map((key) => key.id));
		for (const id of Object.keys(keys)) assert.ok(ids.has(id), `${type} has the key ${id}`);
	}

	// 2. A changed default changes the legend.
	const changed = toml.replace(/(\ncaps_lock = \{ tap = )"return"/, '$1"backspace"');
	assert.notEqual(changed, toml, 'the planted change applies to the macOS caps_lock');
	assert.equal(
		tapHoldKeys(changed)[SITE_GEOMETRY].CapsLock.tap,
		'backspace',
		'a macOS default change reaches the site'
	);
	const changedPc = toml.replace(
		/(\[tap_hold\.keys\.tab\]\s*\ntap_action = )"alt_tab_monitor"/,
		'$1"copy"'
	);
	assert.notEqual(changedPc, toml, 'the planted change applies to the Windows and Linux tab');
	assert.equal(tapHoldKeys(changedPc).ergodox.R_T3.tap, 'copy', 'so does a Windows and Linux one');

	// 3. Drift throws.
	assert.throws(
		() => tapHoldKeys(`${toml}\n[tap_hold.keys.unplaced_key]\ntap_action = "enter"\n`),
		/does not place the tap-hold key unplaced_key/
	);
	assert.throws(
		() => tapHoldKeys(changedPc.replace('tap_action = "copy"', 'tap_action = "no_such_action"')),
		/cannot name/
	);
	assert.throws(
		() =>
			tapHoldKeys(changed.replace('caps_lock = { tap = "backspace"', 'caps_lock = { tap = "nap"')),
		/caps_lock has a tap nap/
	);
	assert.throws(() => tapHoldKeys('[hs_tap_hold]\n'), /no \[hs_tap_hold\] table/);

	// 4. No hand-kept table is left in the site customization.
	const site = fs.readFileSync(path.join(SITE_LIB, 'keyboard', 'siteKeyboard.js'), 'utf8');
	assert.ok(!/PLUS_TAP_HOLD/.test(site), 'siteKeyboard.js keeps no hand-kept tap-hold table');
	assert.ok(/tap_hold\/data\/defaults\.toml/.test(site), 'siteKeyboard.js loads the defaults');

	console.log('OK site tap-hold legends come from defaults.toml');
}

main().catch((error) => {
	console.error(error);
	process.exit(1);
});
