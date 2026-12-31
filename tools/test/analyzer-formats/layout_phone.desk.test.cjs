// tools/test/analyzer-formats/layout_phone.desk.test.cjs

/**
 * ==============================================================================
 * MODULE: The Desk Of The Lab's Phone Page
 * DESCRIPTION:
 * Reads a sample of every format of the Lab as the phone page does, changes a
 * layout as its editor does, and holds what the page sends to the phone
 * applications to the recorded cases Java and Swift replay
 * (layout_page_vectors.json).
 *
 * USAGE:
 *     node tools/test/analyzer-formats/layout_phone.desk.test.cjs --record
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const repoPaths = require('#paths');
const { desk, samples } = require('../lib/layout-phone.cjs');

const VECTORS = repoPaths.abs(
	'packages',
	'features/touch-keyboard/tests/android/unit/layout_page_vectors.json'
);
const { LAYOUT_PHONE: Desk, LAYOUT_FORMATS: Formats, PHONE_LAYOUT: Phone } = desk();
const plain = (value) => JSON.parse(JSON.stringify(value));
/** Samples whose whole layout is recorded: one of each format, small ones. */
const RECORDED = [
	'ergol.json',
	'kalamine-qwerty-prog.toml',
	'kla-european.azerty.json',
	'libdof.aptmak.dof',
	'mod-dh.colemak_dh_ansi_us.klc',
	'xkeyboard-config.epo.xkb_symbols',
	'ergopti.keylayout'
];

const typed = (state, code, level) => plain(Desk.cell(state, code, level));
const read = async (text, name) => (await Desk.read({ text, name }))[0];

/** Every sample gives a layout, or the refusal the Lab words. */
async function everyFormat() {
	const formats = new Set();
	const recorded = {};
	for (const sample of samples()) {
		if (sample.name === 'libdof.buggy.dof') {
			await assert.rejects(Desk.read(sample), { code: 'format_unsupported_board' });
			continue;
		}
		const [one] = await Desk.read(sample);
		formats.add(one.format);
		for (const loss of one.losses) assert.ok(Formats.lossMessage(loss).key, sample.name);
		const layout = Desk.phone(one.state);
		assert.deepEqual(
			plain(Desk.phone(Desk.open(layout))),
			plain(layout),
			`${sample.name} opens again as it was`
		);
		assert.equal(Desk.count(one.state), Object.keys(layout.rows).length);
		if (RECORDED.includes(sample.name))
			recorded[sample.name] = {
				format: one.format,
				losses: one.losses,
				keys: Desk.count(one.state),
				layout: { ...layout, language: 'fr' }
			};
	}
	assert.deepEqual([...formats].sort(), [
		'dof',
		'kalamine_json',
		'kalamine_toml',
		'keylayout',
		'kla',
		'klc',
		'xkb'
	]);
	const text = `${JSON.stringify({ version: 1, adds: recorded }, null, '\t')}\n`;
	if (process.argv.includes('--record')) fs.writeFileSync(VECTORS, text);
	assert.deepEqual(
		JSON.parse(fs.readFileSync(VECTORS, 'utf8')),
		JSON.parse(text),
		'run this file with --record, then the suites of the two phones'
	);
}

/** A pasted text, a link, a source of the Lab and a layout of the phones are read too. */
async function otherWays() {
	const rows = await read('qwertyuiop\nasdfghjkl;\nzxcvbnm,./');
	assert.equal(rows.format, 'rows');
	assert.deepEqual(typed(rows.state, 'KeyQ', 0), { text: 'q' });

	const { text } = Desk.file(rows.state, 'toml');
	const source = await read(text);
	assert.equal(source.format, 'ergopti');
	assert.deepEqual(plain(Desk.phone(source.state)), plain(Desk.phone(rows.state)));
	await assert.rejects(read('format = "ergopti-layout"\nversion = 1'), { code: 'format_invalid' });

	const kalamine = Desk.file(rows.state, 'kalamine');
	assert.deepEqual(plain(kalamine.losses), []);
	assert.deepEqual(
		typed(
			(await Desk.read({ name: 'x.toml', bytes: new TextEncoder().encode(kalamine.text) }))[0]
				.state,
			'KeyP',
			1
		),
		{ text: 'P' }
	);

	const own = await read(JSON.stringify(Desk.phone(rows.state)));
	assert.equal(own.format, 'phone');
	assert.deepEqual(plain(Desk.phone(own.state)), plain(Desk.phone(rows.state)));

	const library = (state, name) => ({ ...Phone.to(Desk.phone(state)), name });
	const link = await Formats.toLink([library(rows.state, 'One'), library(rows.state, 'Two')]);
	const linked = await Desk.read({ text: `https://ergopti.fr/comparer/#x=1&${link}` });
	assert.deepEqual(plain(linked.map(({ name }) => name)), ['One', 'Two']);
	assert.deepEqual(plain(Desk.phone(linked[1].state).rows), plain(Desk.phone(rows.state).rows));

	await assert.rejects(read('a text'), { code: 'format_unrecognised' });
	await assert.rejects(read('{"keys": '), { code: 'format_syntax' });
	const kbe = Buffer.from('\0\0KbdEdit export file'.concat('\0'.repeat(10)), 'latin1');
	await assert.rejects(Desk.read({ name: 'x.kbe', bytes: new Uint8Array(kbe) }), {
		code: 'format_kbe_encrypted'
	});
}

/** What a phone cannot keep of a source is said: its own levels, its magic keys. */
async function lost() {
	const source = (await read('qwertyuiop\nasdfghjkl;\nzxcvbnm,./')).state.doc;
	const doc = plain(source);
	doc.layers.find(({ id }) => id === 'base').keys.KeyA = { repeat: 1 };
	doc.layers.find(({ id }) => id === 'shift').keys.KeyB = { action: 'undo' };
	doc.layers.push(
		{ id: 'command', required: ['meta'], optional: [], keys: { KeyA: { text: 'q' } } },
		{ id: 'greek', required: ['meta', 'shift'], optional: [], keys: { KeyA: { text: 'α' } } },
		{ id: 'empty', required: ['meta', 'alt'], optional: [], keys: {} }
	);
	assert.deepEqual(plain(Formats.textLevelLosses(doc)), [
		{ what: 'rule', detail: 'KeyA' },
		{ what: 'special', detail: 'KeyB' },
		{ what: 'layer', detail: 'greek' }
	]);
	assert.deepEqual(plain(Formats.textLevelLosses({})), []);
}

/** The editor: each change gives a new state and the name of its step. */
async function edits() {
	const { state: first } = await read('qwertyuiop\nasdfghjkl;\nzxcvbnm,./');
	const one = Desk.setCell(first, 'KeyQ', 2, { text: 'e\u0301' });
	assert.deepEqual(typed(one.state, 'KeyQ', 2), { text: 'é' });
	assert.deepEqual(plain(one.label), { key: 'edit_history.step.change_key', values: { key: 'Q' } });
	assert.equal(typed(first, 'KeyQ', 2), null);

	const held = Desk.setHeld(one.state, 'KeyQ', ' é   ê ');
	assert.deepEqual(plain(held.state.held), { KeyQ: 'é ê' });
	const swapped = Desk.swap(held.state, 'KeyQ', 'KeyA');
	assert.deepEqual(
		[
			typed(swapped.state, 'KeyA', 0),
			typed(swapped.state, 'KeyA', 1),
			typed(swapped.state, 'KeyA', 2)
		],
		[{ text: 'q' }, { text: 'Q' }, { text: 'é' }]
	);
	assert.deepEqual(typed(swapped.state, 'KeyQ', 0), { text: 'a' });
	assert.deepEqual(plain(swapped.state.held), { KeyA: 'é ê' });
	assert.deepEqual(plain(swapped.label.values), { keys: 'Q ↔ A' });
	assert.deepEqual(plain(Desk.setHeld(swapped.state, 'KeyA', null).state.held), {});

	const cleared = Desk.setCell(first, 'KeyQ', 0, null).state;
	assert.equal(typed(cleared, 'KeyQ', 0), null);
	assert.equal(Desk.named(cleared, 'KeyQ'), 'KeyQ');
	assert.equal(Desk.rename(first, 'À moi').state.doc.layout.name, 'À moi');
	assert.equal(Desk.phone(Desk.speak(first, 'fr').state).language, 'fr');
	// A key pressed by a thumb is drawn below, with the space bar, which is always there.
	const thumb = Desk.setCell(first, 'KanaMode', 0, { text: '★' }).state;
	assert.deepEqual(plain(Desk.board(thumb).below), ['Space', 'KanaMode']);
	const { left, right } = Desk.board(first);
	for (const row of [...left, ...right])
		assert.ok(row.length <= 7, 'seven keys of 44 px at most side by side');
}

/** Dead keys: made from an accent, changed rule by rule, and taken away with what leads to them. */
async function deadKeys() {
	const { state: first } = await read('qwertyuiop\nasdfghjkl;\nzxcvbnm,./');
	const accent = Desk.accents(first).find((entry) => entry.accent === 'circumflex');
	assert.match(accent.name, /^\^ /);
	const added = Desk.addDead(first, 'circumflex');
	assert.equal(added.id, 'circumflex');
	assert.equal(Desk.addDead(added.state, 'circumflex').id, 'circumflex_2');
	let { state } = Desk.setCell(added.state, 'BracketLeft', 0, { dead: added.id });
	assert.equal(Desk.phone(state).rows.BracketLeft[0], `${Phone.DEAD}circumflex`);
	assert.equal(Desk.phone(state).dead.circumflex.e, 'ê');
	assert.equal(Desk.phone(state).dead.circumflex[' '], '^');
	({ state } = Desk.setRule(state, added.id, 'x', '×'));
	({ state } = Desk.setAlone(state, added.id, 'ˆ'));
	assert.deepEqual(
		[Desk.phone(state).dead.circumflex.x, Desk.phone(state).dead.circumflex[' ']],
		['×', 'ˆ']
	);
	({ state } = Desk.setRule(state, added.id, 'x', ''));
	({ state } = Desk.removeRule(state, added.id, { input: 'e' }));
	assert.equal(Desk.phone(state).dead.circumflex.x, undefined);
	assert.equal(Desk.phone(state).dead.circumflex.e, undefined);
	const gone = Desk.removeDead(state, added.id).state;
	assert.deepEqual(
		[plain(Desk.phone(gone).dead), Desk.phone(gone).rows.BracketLeft],
		[{}, undefined]
	);
}

module.exports = async () => {
	await everyFormat();
	await Promise.all([otherWays(), lost(), edits(), deadKeys()]);
};

if (require.main === module) module.exports();
