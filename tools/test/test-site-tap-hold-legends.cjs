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
 * 1. Every [tap_hold.keys.*] key of the defaults shows its own tap and hold on
 *    the ISO board, so a changed default changes the drawing.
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

	// 1. Each default key has a legend pair on ISO, as many as the file declares.
	const defaults = parseToml(toml).tap_hold.keys;
	assert.equal(
		Object.keys(derived.iso).length,
		Object.keys(defaults).length,
		'every tap-hold default key shows on the ISO board'
	);
	assert.equal(derived.iso.AltLeft.hold, 'layer', 'the left Alt hold opens the navigation layer');
	assert.ok(Object.keys(derived.ergodox).length > 0, 'the ErgoDox shows tap-hold keys too');

	// 2. A changed default changes the legend.
	const changed = toml.replace(
		/(\[tap_hold\.keys\.caps_lock\]\s*\ntap_action = )"enter"/,
		'$1"backspace"'
	);
	assert.notEqual(changed, toml, 'the planted change applies to the caps_lock table');
	assert.equal(
		tapHoldKeys(changed).iso.CapsLock.tap,
		'backspace',
		'a default change reaches the site'
	);

	// 3. Drift throws.
	assert.throws(
		() => tapHoldKeys(`${toml}\n[tap_hold.keys.unplaced_key]\ntap_action = "enter"\n`),
		/does not place the tap-hold key unplaced_key/
	);
	assert.throws(
		() => tapHoldKeys(changed.replace('tap_action = "backspace"', 'tap_action = "no_such_action"')),
		/cannot name/
	);
	assert.throws(() => tapHoldKeys('[tap_hold]\n'), /no \[tap_hold\.keys/);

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
