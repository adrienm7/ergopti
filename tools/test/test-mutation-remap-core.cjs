// tools/test/test-mutation-remap-core.cjs

/**
 * ==============================================================================
 * MODULE: Remap Import Judge and Report Check
 * DESCRIPTION:
 * What the app says it can do with one imported remap, the TOML it proposes,
 * how a file that is a remap or a snippet export is told apart and how the
 * Lisp configurations are split.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { Remap, catalog, plain, same, page, source } = require('./support/mutation-import-plan.cjs');

const judged = (item, rules = catalog) => Remap.judge({ where: '', ...item }, rules);

/** A rules catalogue with one list cut down. */
const without = (field, value) => ({
	...catalog,
	[field]: new Set([...catalog[field]].filter((entry) => entry !== value))
});

// ====================================
// ======= 1/ The judge ===============
// ====================================

{
	// Each key a tap can send is written with its action id.
	const actions = {
		escape: 'escape',
		enter: 'enter',
		tab: 'tab',
		backspace: 'backspace',
		delete: 'delete',
		space: 'space',
		caps_lock: 'caps_lock',
		home: 'home',
		end: 'end',
		page_up: 'page_up',
		page_down: 'page_down',
		up: 'arrow_up',
		down: 'arrow_down',
		left: 'arrow_left',
		right: 'arrow_right'
	};
	for (const [tap, action] of Object.entries(actions)) {
		const item = judged({ key: 'fn', tap, kind: 'remap' });
		assert.equal(item.maps, true, tap);
		same(item.setting, { tap_action: action, hold_modifier: '' }, tap);
	}
	same(judged({ key: 'tab', tap: 'tab', kind: 'remap' }).setting, {
		tap_action: '',
		hold_modifier: ''
	});
	for (const tap of ['none', 'one_shot_shift'])
		assert.equal(judged({ key: 'fn', tap, kind: 'remap' }).setting.tap_action, tap);
	const unknown = judged({ key: 'fn', tap: 'f13', kind: 'remap' });
	same([unknown.maps, unknown.reason, unknown.setting], [false, 'tap_not_an_action', null]);
	assert.equal(
		judged({ key: 'fn', tap: 'up', kind: 'remap' }, without('actions', 'arrow_up')).reason,
		'tap_not_an_action'
	);
}
{
	// A key remapped to a modifier holds it and taps nothing.
	const modifiers = {
		left_ctrl: 'ctrl',
		right_ctrl: 'ctrl',
		left_shift: 'shift',
		right_shift: 'shift',
		left_alt: 'alt',
		alt_gr: 'alt_gr',
		win: 'win',
		right_win: 'win'
	};
	for (const [tap, modifier] of Object.entries(modifiers))
		same(judged({ key: 'fn', tap, kind: 'remap' }).setting, {
			tap_action: 'none',
			hold_modifier: modifier
		});
	const lost = judged({ key: 'fn', tap: 'win', kind: 'remap' }, without('modifiers', 'win'));
	same([lost.maps, lost.reason], [false, 'hold_not_available']);
}
{
	// The kinds that never map, and the reason a reader gives itself.
	for (const [kind, reason] of [
		['shortcut', 'shortcut'],
		['combo', 'combo'],
		['macro', 'macro'],
		['other', 'unreadable']
	])
		assert.equal(judged({ key: 'fn', kind }).reason, reason);
	assert.equal(judged({ key: 'fn', kind: 'tap_hold', reason: 'mouse' }).reason, 'mouse');
	assert.equal(judged({ key: 'fn', kind: 'combo', reason: 'app_specific' }).reason, 'app_specific');
}
{
	// A tap-hold without a tap keeps the key's own tap; the layers it may hold.
	same(judged({ key: 'fn', hold: { layer: 'nav' }, kind: 'tap_hold' }).setting, {
		hold_layer: 'nav'
	});
	same(judged({ key: 'fn', tap: null, hold: { modifiers: ['alt'] }, kind: 'tap_hold' }).setting, {
		hold_modifier: 'alt'
	});
	for (const hold of [{ modifiers: [] }, {}])
		assert.equal(judged({ key: 'fn', hold, kind: 'tap_hold' }).reason, 'hold_not_available');
}
{
	// The catalogue is refused when a list is missing or empty.
	const data = { keys: ['a'], actions: ['b'], layers: ['c'], modifiers: ['d'] };
	for (const field of Object.keys(data))
		for (const broken of [[], undefined, 'a'])
			assert.throws(
				() => Remap.catalogue({ ...data, [field]: broken }),
				new RegExp(`catalogue has no ${field}`),
				`${field} ${broken}`
			);
	assert.equal(Remap.catalogue(data).keys.has('a'), true);
}

// ====================================
// ======= 2/ Reports =================
// ====================================

{
	const qmk = source({ 'keymap.c': 'keymaps[][1] = { [0] = LAYOUT(KC_A) };' });
	const entryOf = () => ({});
	const report = (score) => plain(Remap.reports(qmk, [{ id: 'csv', score }], entryOf));
	same(report(0.94), { hotstrings: null, remaps: 'qmk' });
	same(report(0.95), { hotstrings: 'csv', remaps: null }, 'a tie imports the snippets');
	same(report(0.96), { hotstrings: 'csv', remaps: null });
	same(plain(Remap.reports(qmk, [{ id: 'csv', score: 1 }], () => ({ same_file_as: 'csv' }))), {
		hotstrings: 'csv',
		remaps: 'qmk'
	});
	same(plain(Remap.reports(qmk, [], entryOf)), { hotstrings: null, remaps: 'qmk' });
	same(plain(Remap.reports(source({ 'a.txt': 'x' }), [], entryOf)), {
		hotstrings: null,
		remaps: null
	});
}
{
	// The TOML of what maps, the last mapping of a key winning.
	const items = [
		judged({ key: 'fn', tap: 'up', kind: 'remap' }),
		judged({ key: 'fn', tap: 'down', kind: 'remap' }),
		judged({ key: 'tab', tap: 'left_shift', kind: 'remap' }),
		judged({ key: 'fn', kind: 'macro' })
	];
	assert.equal(
		Remap.fragment(items),
		'[tap_hold.keys.fn]\ntap_action = "arrow_down"\nhold_modifier = ""\n\n' +
			'[tap_hold.keys.tab]\ntap_action = "none"\nhold_modifier = "shift"\n'
	);
	assert.equal(Remap.fragment([items[3]]), '');
}

// ====================================
// ======= 3/ Recognizing =============
// ====================================

{
	const fresh = page((script) => !script.startsWith('remap_import/adapters/'));
	const api = fresh.run('REMAP_IMPORT');
	const reader = (id, score) => ({
		id,
		detect: () => {
			if (score < 0) throw new Error('broken detector');
			return score;
		},
		parse: (read, ctx) => ctx.add({ key: 'fn', tap: 'up', kind: ctx.KIND.REMAP, where: id })
	});
	const good = reader('good', 0.5);
	for (const broken of [null, { ...good, id: 1 }, { ...good, detect: 1 }, { ...good, parse: 1 }])
		assert.throws(() => api.registerFormat(broken), /needs id, detect\(\) and parse\(\)/);
	for (const format of [good, reader('best', 0.9), reader('none', 0), reader('broken', -1)])
		api.registerFormat(format);
	assert.throws(() => api.registerFormat(reader('good', 1)), /good is registered twice/);
	const read = source({ 'a.cfg': 'x' });
	same(
		api.detect(read).map((candidate) => [candidate.id, candidate.score]),
		[
			['best', 0.9],
			['good', 0.5]
		]
	);
	assert.equal(api.parse(read, catalog).format, 'best');
	assert.equal(api.parse(read, catalog, 'good').items[0].where, 'good');
	assert.throws(() => api.parse(read, catalog, 'nosuch'), /unknown format nosuch/);
	assert.equal(api.formats.length, 4);
	const empty = page((script) => !script.startsWith('remap_import/adapters/')).run('REMAP_IMPORT');
	same(empty.parse(read, catalog), { format: null, source: 'a.cfg', items: [] });
}

// ====================================
// ======= 4/ Lisp configurations =====
// ====================================

{
	same(Remap.parseSexp('a (b "c d \\" )" (e)) f'), ['a', ['b', '"c d \\" )"', ['e']], 'f']);
	same(Remap.parseSexp(';; (no\n#| (no\n) |# (yes) ;; end'), [['yes']]);
	same(Remap.parseSexp('(a b'), [['a', 'b']], 'an unclosed list ends with the file');
	assert.equal(Remap.parseSexp('(a b')[0].length, 2);
	assert.equal(Remap.parseSexp('a').length, 1);
}

console.log('remap import judge and reports: OK');
