// tools/test/test-lib-key-names.cjs

/**
 * ==============================================================================
 * MODULE: Key Names Rule Test
 * DESCRIPTION:
 * Resolves every spelling of the key table on every platform, and reads the
 * modifiers a sticky action holds.
 *
 * ROOT CAUSE ENCODED:
 * The generators name a key through this rule. A platform's own name lost here
 * writes Alt on a Mac menu whose key says Option.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const keys = require('../lib/layouts/key-names.cjs');

const { TABLE } = keys;
const ids = Object.keys(TABLE.keys);
const aliases = Object.entries(TABLE.aliases);
assert.ok(ids.length > 0 && aliases.length > 0);
for (const id of ids) {
	assert.equal(keys.canonical(id), id);
	assert.equal(keys.canonical(id.toUpperCase()), id, 'the case does not matter');
}
for (const [alias, id] of aliases) assert.equal(keys.canonical(alias), id, alias);
for (const spelling of ['no such key', '', null, undefined, 5, 'toString', '__proto__', [ids[0]]])
	assert.equal(keys.canonical(spelling), null, String(spelling));

let own = 0;
for (const [id, entry] of Object.entries(TABLE.keys))
	for (const [platform, os] of [
		['windows', 'windows'],
		['macos', 'macos'],
		['linux', 'linux'],
		['ahk', 'windows'],
		['hs', 'macos']
	]) {
		const special = entry.platforms?.[os];
		if (special) own++;
		assert.equal(keys.i18n(id, platform), special ?? entry.i18n, `${id} on ${platform}`);
	}
assert.ok(own > 0, 'some key has a name of its own on one platform');
assert.notEqual(keys.i18n('cmd', 'windows'), undefined);
assert.throws(() => keys.i18n(ids[0], 'web'), /unknown platform web/);
assert.throws(() => keys.i18n('no such key', 'linux'), /unknown key no such key/);

const raw = keys.rawSpellings();
for (const spelling of [...ids, ...aliases.map(([alias]) => alias)]) assert.ok(raw.has(spelling));
for (const side of ['L', 'R'])
	for (const name of ['Ctrl', 'Shift', 'Alt', 'Win', 'Cmd', 'Option'])
		assert.ok(raw.has(side + name), side + name);
assert.equal(
	[...raw].filter((name) => /^[LR][A-Z][a-z]+$/.test(name)).length,
	12,
	'no other abbreviation is refused'
);

for (const [action, held] of [
	['sticky_cmd', ['cmd']],
	['sticky_ctrl_shift', ['ctrl', 'shift']],
	['sticky_option_altgr', ['alt', 'alt_gr']],
	['sticky_hyper', null],
	['sticky_', null],
	['copy', null],
	['my_sticky_cmd', null]
])
	assert.deepEqual(keys.stickyModifiers(action), held, action);
for (const [action, token] of [
	['sticky_fn', 'fn'],
	['sticky_cmd_hyper', 'hyper'],
	['sticky_toString', 'toString']
])
	assert.throws(() => keys.stickyModifiers(action), new RegExp(`${action} names ${token}$`));
for (const id of ['cmd', 'ctrl', 'alt', 'shift', 'alt_gr'])
	assert.equal(keys.canonical(id), id, 'a sticky action holds keys the table names');
console.log('[OK] key names: every spelling has one key, and each platform its name.');
