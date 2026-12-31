// tools/test/analyzer-formats/layout_text_levels.read.test.cjs

/**
 * ==============================================================================
 * MODULE: Text Levels Behavior
 * DESCRIPTION:
 * The four levels of text read from any Ergopti source, and what of the source
 * they leave out, as the phone page of the Lab says it.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const {
	DATA,
	formats,
	textLevels,
	sourceDocument,
	plain,
	layer
} = require('./layout_formats.writers_fixtures.cjs');

const F = formats();
const Levels = textLevels(F);
const same = (actual, expected, what) => assert.deepStrictEqual(plain(actual), expected, what);

/** The rows and dead keys of a layout, each dead key named by its place in the list. */
function placed({ rows, dead = {} }) {
	const names = Object.keys(dead);
	const place = (cell) =>
		cell !== null && typeof cell === 'object' ? { dead: names.indexOf(cell.dead) } : cell;
	const filled = Object.entries(rows).filter(([, row]) => row.some((cell) => cell !== null));
	return {
		rows: Object.fromEntries(filled.map(([code, row]) => [code, row.map(place)])),
		dead: Object.values(dead).map((rules) =>
			Object.fromEntries(
				Object.entries(rules).map(([typed, made]) => [
					typed.startsWith('dead:') ? `dead:${names.indexOf(typed.slice(5))}` : typed,
					place(made)
				])
			)
		)
	};
}

/** The four text levels: a level left empty stays empty, and a dead key keeps its table. */
function reading() {
	const layout = Levels.fromTextLevels(sourceDocument());
	same(Object.keys(layout), ['id', 'name', 'rows', 'dead', 'command']);
	same([layout.id, layout.name], ['src', 'Source']);
	// The keys that hold a level of the source's own keep what they type alone.
	same(layout.rows, {
		KeyA: ['a', null, null, null],
		KeyB: [{ dead: 'acute' }, null, null, null],
		CapsLock: ['ignored', null, null, null],
		AltRight: ['ignored', null, null, null]
	});
	same(layout.dead, {
		acute: { a: 'á', 'dead:acute': '¨', b: { dead: 'other' }, ' ': '´' },
		other: {}
	});
	same(layout.command, { KeyA: 'q', KeyB: 'z' });

	// AltGr by either name, Caps Lock optional, a second combination, a level that serves two.
	const named = Levels.fromTextLevels({
		layout: { id: 'n' },
		layers: [
			layer('base', [], { KeyA: { text: 'a' } }, { optional: ['caps_lock'] }),
			layer('s', ['shift'], { KeyA: { text: 'A' } }, { optional: ['caps_lock'] }),
			layer(
				'g',
				['mod3'],
				{ KeyA: { text: 'g' }, KeyB: { text: '' } },
				{ alternatives: [{ required: ['alt_right'], optional: ['shift'] }] }
			)
		]
	});
	same([named.name, named.rows], ['n', { KeyA: ['a', 'A', 'g', 'g'] }]);
	same(Levels.fromTextLevels({ layout: { id: 'e' } }).rows, {});

	// What toSource writes comes back whole, a key no Mac has included. A source
	// names its dead keys by identifiers, so each is followed by its place.
	for (const sent of DATA.layouts.filter((one) => !one.levels)) {
		const back = Levels.fromTextLevels(F.toSource(sent));
		same(placed(back), placed(sent), sent.id);
	}
}

/** What a phone cannot keep of a source is said: its own levels, its magic keys. */
function losses() {
	const doc = {
		layers: [
			layer('base', [], { KeyA: { repeat: 1 }, KeyC: { text: 'c' } }),
			layer('shift', ['shift'], { KeyB: { action: 'undo' }, KeyC: { key: 'Tab' } }),
			layer('command', ['meta'], { KeyA: { text: 'q' } }),
			layer('greek', ['meta', 'shift'], { KeyA: { text: 'α' } }),
			layer('empty', ['meta', 'alt'], {})
		]
	};
	same(Levels.textLevelLosses(doc), [
		{ what: 'rule', detail: 'KeyA' },
		{ what: 'special', detail: 'KeyB' },
		{ what: 'special', detail: 'KeyC' },
		{ what: 'layer', detail: 'greek' }
	]);
	same(Levels.textLevelLosses({}), []);
}

module.exports = async () => {
	reading();
	losses();
};
