// tools/test/test-recommended-settings-agree.cjs

/**
 * ==============================================================================
 * MODULE: Recommended Settings Agree With Each Other
 * DESCRIPTION:
 * No recommended setting may hide another one. A key struck while another is
 * held can be asked for by a pair (tap or hold of the second key), a script
 * chord, a fixed Karabiner rule or the navigation layer; the drivers run the
 * first of them and the other never runs, without a word. This check lists, per
 * OS, everything the recommended settings bind on « first key held, second key
 * struck » and refuses two different answers.
 *
 * WHY IT EXISTS:
 * The recommended layer made CapsLock a Backspace while the recommended pair
 * « layer key then CapsLock » started CapsWord: the pair always won, so the
 * Backspace never ran on any OS (found 2026-12-23).
 *
 * WHAT IS READ:
 * The navigation layer (layers.recommended.toml), the key that holds it and the
 * pairs of Windows and Linux (the feature manifest and [tap_hold.keys]), the
 * pairs of macOS ([hs_tap_hold], [hs_combos]), the script chords, and the
 * CapsWord rule macOS deploys before every other (capsword.json).
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const TOML = require('smol-toml');
const { appPath } = require('../lib/paths.cjs');
const {
	REGISTRY_PATH,
	RECOMMENDED_PATH,
	loadContext,
	loadLayers,
	formatResolution
} = require('../lib/keymap-layers.cjs');

const NONE = 'none';
const NAV = 'nav';
const PAIR_SEPARATOR = '_then_';
const FAMILY = { windows: 'ahk', linux: 'linux', macos: 'hs' };
// The physical key of each modifier-row id; every other id is its W3C code in snake case.
const MODIFIER_CODES = {
	left_shift: 'ShiftLeft',
	right_shift: 'ShiftRight',
	left_ctrl: 'ControlLeft',
	right_ctrl: 'ControlRight',
	left_alt: 'AltLeft',
	alt_gr: 'AltRight',
	win: 'MetaLeft'
};

/**
 * Contradictions waiting for a change that is not this check's: each names who
 * hides whom. An entry that no longer happens must be removed.
 *
 * macos MetaRight > CapsLock: the fixed CapsWord rule of capsword.json answers
 * before the pair that deletes the next word; it is to follow the pairs' own
 * settings (maintainer, 2026-12-23).
 */
const KNOWN = new Set(['macos MetaRight > CapsLock: capsword_rule / pair opt_delete_fwd']);

const read = (...parts) => fs.readFileSync(appPath(...parts), 'utf8');

const registry = JSON.parse(fs.readFileSync(REGISTRY_PATH, 'utf8')).keys;
const codeOfKarabiner = new Map(
	Object.entries(registry)
		.filter(([, key]) => key.karabiner && key.karabiner.key_code)
		.map(([code, key]) => [key.karabiner.key_code, code])
);

/** The W3C code of a tap-hold key id of Windows or Linux. */
function codeOf(id) {
	const code =
		MODIFIER_CODES[id] || id.replace(/(?:^|_)([a-z])/g, (_, letter) => letter.toUpperCase());
	assert.ok(registry[code], `tap-hold key « ${id} » names no physical key`);
	return code;
}

/** The W3C code of a Karabiner key code. */
function codeOfHs(keyCode) {
	const code = codeOfKarabiner.get(keyCode);
	// Fn is a key of Apple keyboards only: the registry has no position for it.
	assert.ok(code || keyCode === 'fn', `Karabiner key « ${keyCode} » names no physical key`);
	return code || keyCode;
}

/**
 * Two answers to one second key.
 * @param {{first: string, second: string, by: string}[]} claims - In the order the driver asks them.
 * @returns {string[]} « first > second: winner / hidden ».
 */
function contradictions(claims) {
	const winners = new Map();
	const found = [];
	for (const { first, second, by } of claims) {
		const place = `${first} > ${second}`;
		const winner = winners.get(place);
		if (winner === undefined) winners.set(place, by);
		else found.push(`${place}: ${winner} / ${by}`);
	}
	return found;
}

/** The navigation layer's claims: every key it binds, under the key that holds it. */
function layerClaims(os, holder) {
	const context = loadContext();
	const { errors, layers } = loadLayers(fs.readFileSync(RECOMMENDED_PATH, 'utf8'), os, context);
	assert.deepEqual(errors, [], `layers.recommended.toml on ${os}`);
	const bound = Object.entries(layers[NAV]);
	assert.ok(bound.length > 40, `the recommended layer binds ${bound.length} keys on ${os}`);
	return bound.map(([second, resolution]) => ({
		first: holder,
		second,
		by: `layer ${formatResolution(resolution)}`
	}));
}

const manifest = TOML.parse(read('_shared', 'settings', 'data', 'features', 'manifest.toml'));
const defaults = TOML.parse(read('_shared', 'tap_hold', 'data', 'defaults.toml'));

/** Every feature row of the manifest whose id matches, wherever its section nests. */
function rowsNamed(pattern, node = manifest.features) {
	if (!node || typeof node !== 'object') return [];
	const own = typeof node.id === 'string' && pattern.test(node.id) ? [node] : [];
	return own.concat(Object.values(node).flatMap((child) => rowsNamed(pattern, child)));
}

/** What the recommended settings of Windows or Linux bind under a held key. */
function pcClaims(os) {
	const pairs = rowsNamed(/_then_/)
		.filter((row) => row.platforms.includes(FAMILY[os]) && row.recommended !== NONE)
		.map((row) => {
			const [first, second] = row.id.split(PAIR_SEPARATOR);
			return { first: codeOf(first), second: codeOf(second), by: `pair ${row.recommended}` };
		});
	const holders = Object.entries(defaults.tap_hold.keys).filter(
		([, key]) => key.hold_layer === NAV
	);
	assert.ok(pairs.length >= 3 && holders.length === 1, 'the pairs and the layer key are read');
	return [...pairs, ...scriptClaims(os, 'AltRight'), ...layerClaims(os, codeOf(holders[0][0]))];
}

/** The script chords, under the key that types AltGr. */
function scriptClaims(os, altGr) {
	const rows = rowsNamed(/^script_altgr_/).filter(
		(row) => row.platforms.includes(FAMILY[os]) && row.recommended !== NONE
	);
	assert.ok(rows.length >= 4, `${rows.length} script chords read on ${os}`);
	return rows.map((row) => ({
		first: altGr,
		second: codeOf(row.id.replace('script_altgr_', '')),
		by: `script ${row.recommended}`
	}));
}

/** What the recommended settings of macOS bind under a held key, in the deployed order. */
function macClaims() {
	const holds = Object.entries(defaults.hs_tap_hold);
	const holding = (hold) => {
		const keys = holds.filter(([, key]) => key.hold === hold).map(([id]) => codeOfHs(id));
		assert.equal(keys.length, 1, `one macOS key holds « ${hold} »`);
		return keys[0];
	};
	const layerKey = holding('layer');
	const altGr = holding('altgr');
	// CapsWord's own activations: under the layer, and under the AltGr key.
	const capsword = JSON.parse(read('macos', 'keyboard', 'data', 'capsword.json'))
		.manipulators.filter((rule) =>
			rule.to.some(({ set_variable: set }) => set && set.name === 'capsword' && set.value === 1)
		)
		.flatMap((rule) => {
			const second = codeOfHs(rule.from.key_code);
			const inLayer = (rule.conditions || []).some(
				(entry) => entry.name === 'layer_active' && entry.type === 'variable_if'
			);
			const underAltGr = ((rule.from.modifiers || {}).mandatory || []).includes('right_option');
			assert.ok(inLayer || underAltGr, `unread CapsWord activation: ${rule.description}`);
			return [{ first: inLayer ? layerKey : altGr, second, by: 'capsword_rule' }];
		});
	const combos = JSON.parse(read('macos', 'keyboard', 'data', 'mod_combos.json'));
	const pairs = combos.flatMap((combo) => {
		const slots = defaults.hs_combos[combo.id];
		if (combo.menu_hidden || !slots) return [];
		const [first, second] = combo.from.simultaneous.map((key) => codeOfHs(key.key_code));
		return [slots.tap, slots.hold]
			.filter((action) => action !== NONE)
			.map((action) => ({ first, second, by: `pair ${action}` }));
	});
	assert.ok(capsword.length === 2 && pairs.length >= 3, 'the macOS rules and pairs are read');
	// The pair that starts CapsWord and the fixed rule that does agree.
	const agreeing = pairs.filter(
		(pair) =>
			!(
				pair.by === 'pair capsword' &&
				capsword.some((rule) => rule.first === pair.first && rule.second === pair.second)
			)
	);
	return [
		...capsword,
		...agreeing,
		...scriptClaims('macos', altGr),
		...layerClaims('macos', layerKey)
	];
}

// The check sees the contradiction it was written for.
assert.deepEqual(
	contradictions([
		{ first: 'AltLeft', second: 'CapsLock', by: 'pair caps_word' },
		{ first: 'AltLeft', second: 'KeyS', by: 'layer arrow' },
		{ first: 'AltLeft', second: 'CapsLock', by: 'layer backspace' }
	]),
	['AltLeft > CapsLock: pair caps_word / layer backspace']
);

const found = [
	...['windows', 'linux'].flatMap((os) =>
		contradictions(pcClaims(os)).map((text) => `${os} ${text}`)
	),
	...contradictions(macClaims()).map((text) => `macos ${text}`)
];
assert.deepEqual(
	found.filter((text) => !KNOWN.has(text)),
	[],
	'recommended settings hide one another (winner / hidden)'
);
assert.deepEqual(
	[...KNOWN].filter((text) => !found.includes(text)),
	[],
	'these contradictions are solved: remove them from KNOWN'
);
console.log(`recommended settings agree: ok (${KNOWN.size} known contradiction left)`);
