// tools/test/menu-declaration-cases.cjs

/**
 * ==============================================================================
 * MODULE: Cases Of The Menu Declarations
 * DESCRIPTION:
 * How the checks of the [menu.*] rules judge a planted row: the row is accepted,
 * then refused with each field changed, in the same words; and the titles a
 * planted menu may name.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const rules = require('../lib/menu/menu-row-availability.cjs');

const PLATFORMS = ['ahk', 'hs', 'linux'];
const ABSENT = Symbol('absent');

/** A row with some fields changed; ABSENT takes a field away. */
const changed = (row, changes) =>
	Object.fromEntries(
		Object.entries({ ...row, ...changes }).filter(([, value]) => value !== ABSENT)
	);

/**
 * Accepts a row, then refuses it with each change, in the same words.
 * @param {(row: object) => void} judge Runs the rule.
 * @param {object} row An accepted row.
 * @param {string} message The refusal.
 * @param {object[]} changes The fields that break the rule, one case each.
 */
function holds(judge, row, message, changes) {
	judge(row);
	for (const change of changes)
		assert.throws(
			() => judge(changed(row, change)),
			{ message },
			JSON.stringify([message, change])
		);
}
/** One change per value of one field. */
const each = (field, ...values) => values.map((value) => ({ [field]: value }));
const NO_NAME = [ABSENT, '', 3];
const BAD_PLATFORMS = [[], 'ahk', ['ahk', 'ahk'], ['ahk', 'ios'], {}];
const RESTRICTED = { platforms: ['hs'], unavailable: 'hide' };
const AT = 'menu.m row "x"';

const TITLES = {
	k: 'Name',
	one: 'Name %s',
	alone: '%s',
	two: '%s of %s, 100 %%',
	escaped: '100 %%s',
	stray: '%s at 5 %',
	numbered: 'Name {1}, {1} 5 %',
	braces: 'Name {1} {2}',
	control: 'Name {1}\n',
	broken: 'Name {1}\ud800',
	empty: ''
};
/** Judges child templates; the title of an unknown key throws, as the reader does. */
const templates = (menu) =>
	rules.validateChildTemplates(menu, (key) => {
		if (!Object.hasOwn(TITLES, key)) throw new Error(`no ${key}`);
		return TITLES[key];
	});
const template = (row) => templates({ title: 'x', n: [{ type: 'command', id: 'y' }], m: [row] });
const CONTROLS = ['a%s%s\n', '\x00%s%s', '%s%s\x1f', '%s\x7f%s', '%s%s\ud800'];

module.exports = {
	ABSENT,
	AT,
	BAD_PLATFORMS,
	CONTROLS,
	NO_NAME,
	PLATFORMS,
	RESTRICTED,
	changed,
	each,
	holds,
	template,
	templates
};
