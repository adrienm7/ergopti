// tools/test/test-mutation-metrics-table-media.cjs

/**
 * ==============================================================================
 * MODULE: Typing Metrics Media Key List
 * DESCRIPTION:
 * The list under the table counts the media keys pressed, and for those held,
 * their taps, holds and durations, over the dates and applications chosen. A
 * record the daily manifest cannot vouch for hides its key instead of showing a
 * wrong figure.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const vm = require('node:vm');
const { shared } = require('../lib/paths.cjs');
const { loadTablePage } = require('./support/metrics-table-mutation-page.cjs');

const PLAY = 'media.play_pause';
const NEXT = 'media.next_track';
const DAY = '2026-10-13';
const MAX_LONGEST_MS = 9223372036854;

const page = loadTablePage();
const { context, run, node } = page;
const container = node('media_keys_container');
container.hidden = false;

run(`app_state.app_selection_mode = APP_SELECTION_MODE.SUBSET;
	app_state.selected_apps = new Set(['Editor', 'Notes', '_sys', '_system']);`);

/** Draws the list for a manifest and a date range, and returns its markup. */
function draw(manifest, { start = '', end = '' } = {}) {
	context.metrics_manifest = manifest;
	node('date_start').value = start;
	node('date_end').value = end;
	run('render_media_keys()');
	return container.innerHTML;
}

const plain = (html) =>
	html
		.replace(/<br>/g, ' | ')
		.replace(/<[^>]+>/g, '')
		.replace(/\s+/g, ' ');

/** The list as read: each key's identity and its line. */
const lines = () =>
	[...container.innerHTML.matchAll(/<li data-media-id="([^"]*)">(.*?)<\/li>/g)].map((item) => [
		item[1],
		plain(item[2])
	]);

const editor = (app) => ({ [DAY]: { Editor: app } });
const hold = (more = {}) => ({ s: 900, n: 3, m: 500, tap: 2, hold: 1, ...more });
const pressed = (count) => ({ media_keys: { [PLAY]: count } });
const held = (record) => ({ media_hold: { [PLAY]: record } });

// One key pressed and held: every figure, written as the interface writes it.
draw(editor({ media_keys: { [PLAY]: 1234 }, ...held(hold({ s: 53500, m: 30000 })) }));
assert.equal(container.hidden, false);
assert.ok(container.innerHTML.startsWith('<h3>Média</h3><ul><li '), container.innerHTML);
assert.ok(container.innerHTML.endsWith('</li></ul>'));
assert.deepEqual(lines(), [
	[
		PLAY,
		'⏯ Lecture/Pause | 1 234 touches tapées · tap : 2 · maintien : 1 · Durée : ' +
			'Total 53 500 ms · Durée moy. : 17 833,3 ms · Plus longue (durée) : 30 000 ms'
	]
]);

// Several keys follow one another with nothing between them.
draw(editor({ media_keys: { [PLAY]: 1, [NEXT]: 2 } }));
assert.ok(container.innerHTML.includes('</li><li data-media-id="media.next_track">'));
assert.deepEqual(lines(), [
	[PLAY, '⏯ Lecture/Pause | 1 touches tapées'],
	[NEXT, '⏭ Piste suivante | 2 touches tapées']
]);

// Nothing to show: the section is hidden and emptied.
for (const manifest of [editor(pressed(0)), {}, null, [], 'none']) {
	draw(editor(pressed(5)));
	assert.equal(draw(manifest), '', JSON.stringify(manifest));
	assert.equal(container.hidden, true);
}
// A held key counted only by its holds is shown too.
draw(editor(held(hold())));
assert.equal(container.hidden, false);
assert.match(lines()[0][1], /^⏯ Lecture\/Pause \| 0 touches tapées · tap : 2 · maintien : 1 /);

// One hold alone is enough to list the key, and a press too short to measure lasts nothing.
draw(editor(held(hold({ s: 0, n: 1, m: 0, tap: 1, hold: 0 }))));
assert.deepEqual(lines(), [
	[
		PLAY,
		'⏯ Lecture/Pause | 0 touches tapées · tap : 1 · maintien : 0 · Durée : ' +
			'Total 0 ms · Durée moy. : 0 ms · Plus longue (durée) : 0 ms'
	]
]);

/** The count shown for the play key, or null when the key is not listed. */
function shownCount(manifest, range) {
	draw(manifest, range);
	const line = lines().find(([id]) => id === PLAY);
	return line ? line[1].split(' | ')[1].split(' touches')[0] : null;
}

// Days and applications add up.
assert.equal(
	shownCount({
		'2026-10-12': { Editor: pressed(1) },
		[DAY]: { Editor: pressed(2), Notes: pressed(4), Other: pressed(8) }
	}),
	'7'
);

// The first and last chosen days count; the days outside do not.
const week = Object.fromEntries(
	['11', '12', '13', '14', '15'].map((day, i) => [`2026-10-${day}`, { Editor: pressed(10 ** i) }])
);
assert.equal(shownCount(week, { start: '2026-10-12', end: '2026-10-14' }), '1 110');
assert.equal(shownCount(week, { start: '2026-10-14' }), '11 000');
assert.equal(shownCount(week, { end: '2026-10-12' }), '11');

// Only a day written as a date is read, and only a day that holds applications.
for (const date of ['x2026-10-13', '2026-10-13x', 'today'])
	assert.equal(shownCount({ [date]: { Editor: pressed(3) } }), null, date);
assert.equal(shownCount({ [DAY]: null }), null);
assert.equal(shownCount({ [DAY]: Object.assign([], { Editor: pressed(3) }) }), null);
assert.equal(shownCount({ [DAY]: { Editor: null, Notes: pressed(2) } }), '2');
assert.equal(shownCount(editor(Object.assign([], pressed(3)))), null);
assert.equal(shownCount(editor({ media_keys: Object.assign([], { [PLAY]: 3 }) })), null);
assert.equal(shownCount(editor({ media_keys: null })), null);

// The system's own counters are never an application, even when selected.
assert.equal(shownCount({ [DAY]: { _sys: pressed(3), _system: pressed(4) } }), null);

// A count that is not a whole number of presses hides its key, and it stays hidden.
for (const count of [-1, 1.5, '3', NaN, Number.MAX_SAFE_INTEGER + 1]) {
	draw({ [DAY]: { Editor: pressed(count), Notes: { media_keys: { [PLAY]: 2, [NEXT]: 1 } } } });
	assert.deepEqual(
		lines().map(([id]) => id),
		[NEXT],
		String(count)
	);
}
assert.equal(
	shownCount({ [DAY]: { Editor: pressed(Number.MAX_SAFE_INTEGER), Notes: pressed(1) } }),
	null,
	'a sum too large to be exact'
);
assert.notEqual(shownCount(editor(pressed(Number.MAX_SAFE_INTEGER))), null);

/** Whether the play key is listed with this hold record. */
const holdShown = (record) => shownCount(editor({ ...pressed(1), ...held(record) })) !== null;

for (const [accepted, why] of [
	[hold(), 'a plain record'],
	[hold({ n: 1, tap: 1, hold: 0 }), 'a single press'],
	[hold({ s: 0, m: 0 }), 'presses too short to measure'],
	[hold({ s: 500 }), 'a total equal to its longest'],
	[hold({ tap: 0, hold: 3 }), 'holds only'],
	[hold({ s: MAX_LONGEST_MS, m: MAX_LONGEST_MS }), 'the longest duration recorded']
])
	assert.ok(holdShown(accepted), why);

const without = (field) => {
	const record = hold();
	delete record[field];
	return record;
};
for (const [refused, why] of [
	[null, 'no record'],
	[Object.assign([], hold()), 'a list'],
	[without('s'), 'no total'],
	[without('n'), 'no count'],
	[without('m'), 'no longest'],
	[without('tap'), 'no taps'],
	[without('hold'), 'no holds'],
	[hold({ extra: 1 }), 'an unknown figure'],
	[hold({ s: 900.5 }), 'a fraction of a total'],
	[hold({ n: 0, tap: 0, hold: 0 }), 'no press'],
	[hold({ n: 3.5, tap: 2.5 }), 'a fraction of a press'],
	[hold({ m: -1 }), 'a negative longest'],
	[hold({ s: MAX_LONGEST_MS + 1, m: MAX_LONGEST_MS + 1 }), 'an impossible longest'],
	[hold({ tap: -1, hold: 4 }), 'negative taps'],
	[hold({ tap: 4, hold: -1 }), 'negative holds'],
	[hold({ tap: 1 }), 'taps and holds short of the count'],
	[hold({ s: 499 }), 'a longest above the total']
])
	assert.ok(!holdShown(refused), why);

// A record inherited rather than written is not read.
assert.equal(
	shownCount(editor({ ...pressed(1), media_hold: Object.create({ [PLAY]: null }) })),
	'1'
);
assert.equal(shownCount(editor({ ...pressed(1), media_hold: null })), '1');

// Holds add up across applications; the longest is the longest of them.
const two = (first, second) => ({ [DAY]: { Editor: held(first), Notes: held(second) } });
for (const [first, second] of [
	[hold({ s: 700, m: 600 }), hold({ s: 200, n: 5, m: 100, tap: 1, hold: 4 })],
	[hold({ s: 200, n: 5, m: 100, tap: 1, hold: 4 }), hold({ s: 700, m: 600 })]
]) {
	draw(two(first, second));
	assert.equal(
		lines()[0][1],
		'⏯ Lecture/Pause | 0 touches tapées · tap : 3 · maintien : 5 · Durée : ' +
			'Total 900 ms · Durée moy. : 112,5 ms · Plus longue (durée) : 600 ms'
	);
}

// Sums too large to be exact hide the key.
const huge = Number.MAX_SAFE_INTEGER;
for (const [first, why] of [
	[hold({ s: huge }), 'total'],
	[hold({ n: huge, tap: huge, hold: 0 }), 'presses and taps'],
	[hold({ n: huge, tap: 0, hold: huge }), 'presses and holds']
]) {
	draw(two(first, hold()));
	assert.deepEqual(lines(), [], why);
}

// A negative figure is refused even when a valid record would absorb it.
draw(two(hold(), hold({ tap: -1, hold: 4 })));
assert.deepEqual(lines(), [], 'negative taps after a valid record');
draw(two(hold(), hold({ tap: 4, hold: -1 })));
assert.deepEqual(lines(), [], 'negative holds after a valid record');

// Translated words are text on the page, never markup, and keep their signs.
const strings = context._i18n_strings;
context._i18n_strings = {
	...strings,
	'sg_actions.sg_order.header.grp_media': '<Media>',
	'sg_actions.track_play': '<Play>',
	'ui_typing.unit_keyspressed': '<keys>',
	'onboarding.checklist.tap_hold': '<{1}|{2}>',
	'common.label_value': '{1}<=>{2}',
	'ui_apps.col_duration': '<D$&>',
	'ui_typing.lbl_total': '<T>',
	'ui_typing.key_tip_avg_dur': '<A>',
	'ui_typing.lbl_longest_time': '<L$&>'
};
const markup = draw(editor({ ...pressed(2), ...held(hold()) }));
assert.equal(
	markup,
	'<h3>&lt;Media&gt;</h3><ul><li data-media-id="media.play_pause"><strong>&lt;Play&gt;</strong><br>' +
		'2 &lt;keys&gt; · &lt;2|1&gt; · &lt;D$&amp;&gt;&lt;=&gt;&lt;T&gt; 900 ms · &lt;A&gt; 300 ms · ' +
		'&lt;L$&amp;&gt;&lt;=&gt;500 ms</li></ul>'
);
context._i18n_strings = strings;

// A page without the list draws nothing and does not fail.
const byId = context.document.getElementById;
context.document.getElementById = (id) =>
	id === 'media_keys_container' ? null : byId.call(context.document, id);
assert.doesNotThrow(() => draw(editor(pressed(1))));
context.document.getElementById = byId;

// Without the generated catalogue of media keys, the section stays hidden.
const section = { innerHTML: 'stale', hidden: false };
const bare = vm.createContext({
	window: {},
	document: {
		getElementById: (id) => (id === 'media_keys_container' ? section : null),
		addEventListener() {}
	}
});
const table = shared('ui/metrics_typing/table.js');
vm.runInContext(fs.readFileSync(table, 'utf8'), bare);
vm.runInContext('render_media_keys()', bare);
assert.deepEqual(section, { innerHTML: '', hidden: true });

// Drawing the dashboard lists the media keys with the heatmap.
context.metrics_manifest = editor(pressed(2));
node('date_start').value = '';
node('date_end').value = '';
container.innerHTML = '';
page.show('c');
assert.deepEqual(
	lines().map(([id]) => id),
	[PLAY]
);

console.log('OK typing metrics media key list');
