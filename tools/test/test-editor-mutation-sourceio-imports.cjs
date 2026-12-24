// tools/test/test-editor-mutation-sourceio-imports.cjs

/**
 * ==============================================================================
 * MODULE: Layout Editor Source I/O Tests, Imports and Starting Points
 * DESCRIPTION:
 * Checks how packages/layout/editor (src/common/layout_editor/source_io.js)
 * turns another layout into an editable source: the exact and the approximate
 * conversion of a .keylayout, a new source started from another layout, and a
 * layer filled from one level of another layout.
 *
 * FEATURES & RATIONALE:
 * 1. The .keylayout files are written here, small enough to say by hand what
 *    each key and each dead key must do in the converted source.
 * 2. Every conversion's list of losses is checked: it is what the page tells
 *    the user before they lose anything.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const vm = require('node:vm');
const { loadEditorPackage } = require('./lib/layout-editor-package.cjs');

const { IO, LayoutComposer, COMPOSER } = loadEditorPackage();
const Compiler = vm.runInThisContext('LayoutSourceCompiler');

// The macOS key codes the fixtures use (Events.h, kVK_ANSI_*; 10 is kVK_ISO_Section).
const MAC = { A: 0, S: 1, X: 7, SECTION: 10, B: 11, E: 14 };

let checks = 0;

/** Runs one named check. */
function test(name, run) {
	try {
		run();
	} catch (error) {
		console.error(`[FAIL] ${name}`);
		throw error;
	}
	checks++;
}

const clone = (value) => JSON.parse(JSON.stringify(value));

/** Asserts a refusal of the module, by its class, code, path and message. */
function refuses(run, code, path) {
	assert.throws(run, (error) => {
		assert.ok(error instanceof IO.SourceIOError, String(error.stack));
		assert.equal(error.code, code);
		assert.equal(error.path, path);
		assert.equal(error.message, `${code}: ${path}`);
		return true;
	});
}

// ===========================
// ======= 1/ Fixtures =======
// ===========================

const attributes = (fields) =>
	Object.entries(fields)
		.map(([name, value]) => ` ${name}="${value}"`)
		.join('');

/**
 * A .keylayout from its parts.
 * @param {{levels: [string, object][], actions?: object, terminators?: object}} parts
 *   levels: each keyMap's modifier selector and its keys (macOS code -> a text,
 *   or {action}); actions: id -> state -> {output, next}; terminators: state -> text.
 */
function keylayout({ levels, actions = {}, terminators = {} }) {
	return [
		'<?xml version="1.1" encoding="UTF-8"?>',
		'<keyboard group="126" id="-5" name="Fixture" maxout="2">',
		'<layouts><layout first="0" last="0" mapSet="m" modifiers="mods"/></layouts>',
		'<modifierMap id="mods" defaultIndex="0">',
		...levels.map(
			([keys], index) =>
				`<keyMapSelect mapIndex="${index}"><modifier keys="${keys}"/></keyMapSelect>`
		),
		'</modifierMap>',
		'<keyMapSet id="m">',
		...levels.map(
			([, keys], index) =>
				`<keyMap index="${index}">` +
				Object.entries(keys)
					.map(([code, value]) =>
						typeof value === 'string'
							? `<key code="${code}" output="${value}"/>`
							: `<key code="${code}" action="${value.action}"/>`
					)
					.join('') +
				'</keyMap>'
		),
		'</keyMapSet>',
		'<actions>',
		...Object.entries(actions).map(
			([id, whens]) =>
				`<action id="${id}">` +
				Object.entries(whens)
					.map(([state, when]) => `<when${attributes({ state, ...when })}/>`)
					.join('') +
				'</action>'
		),
		'</actions>',
		'<terminators>',
		...Object.entries(terminators).map(
			([state, output]) => `<when${attributes({ state, output })}/>`
		),
		'</terminators>',
		'</keyboard>',
		''
	].join('\n');
}

// A circumflex on B and S: x turns it into a second circumflex, which x turns
// back. Two actions enter it, which the exact importer refuses. AltGr+B is a
// dead key that composes with nothing, whose state no identifier can spell.
const CHAINED = {
	levels: [
		[
			'',
			{
				[MAC.A]: 'a',
				[MAC.S]: { action: 'dead_circ_bis' },
				[MAC.X]: { action: 'x' },
				[MAC.SECTION]: '@',
				[MAC.B]: { action: 'dead_circ' },
				[MAC.E]: { action: 'e' }
			}
		],
		['anyShift', { [MAC.A]: 'A' }],
		['anyOption', { [MAC.A]: 'æ', [MAC.B]: { action: 'dead_one' } }],
		['anyShift anyOption', { [MAC.A]: 'Æ' }],
		['command', { [MAC.A]: 'q' }]
	],
	actions: {
		dead_circ: { none: { next: 'circ' } },
		dead_circ_bis: { none: { next: 'circ' } },
		dead_one: { none: { next: '1' } },
		e: { none: { output: 'e' }, circ: { output: 'ê' }, twice: { output: 'ễ' } },
		x: { none: { output: 'x' }, circ: { next: 'twice' }, twice: { next: 'circ' } }
	},
	terminators: { circ: '^' }
};

/** What CHAINED is, projected on the five character levels. */
const CHAINED_LAYERS = [
	{
		id: 'base',
		required: [],
		optional: [],
		keys: {
			Backquote: { text: '@' },
			KeyA: { text: 'a' },
			KeyS: { dead_key: 'dead_circ_1' },
			KeyX: { text: 'x' },
			KeyB: { dead_key: 'dead_circ_1' },
			KeyE: { text: 'e' }
		}
	},
	{ id: 'shift', required: ['shift'], optional: [], keys: { KeyA: { text: 'A' } } },
	{
		id: 'altgr',
		required: ['alt'],
		optional: [],
		keys: { KeyA: { text: 'æ' }, KeyB: { dead_key: 'dead_s_1_2' } }
	},
	{ id: 'shift_altgr', required: ['shift', 'alt'], optional: [], keys: { KeyA: { text: 'Æ' } } },
	{ id: 'command', required: ['meta'], optional: [], keys: { KeyA: { text: 'q' } } }
];
const CHAINED_DEAD_KEYS = [
	{
		id: 'dead_circ_1',
		name: 'circ',
		terminator: '^',
		rules: [
			{ input: 'e', text: 'ê' },
			{ input: 'x', next: 'dead_twice_3' }
		]
	},
	{ id: 'dead_s_1_2', name: '1', terminator: '', rules: [] },
	{
		id: 'dead_twice_3',
		name: 'twice',
		terminator: '',
		rules: [
			{ input: 'e', text: 'ễ' },
			{ input: 'x', next: 'dead_circ_1' }
		]
	}
];

/** CHAINED with a second « e » that composes otherwise, which no source can say. */
const AMBIGUOUS = {
	...CHAINED,
	actions: { ...CHAINED.actions, e_bis: { none: { output: 'e' }, circ: { output: 'E' } } }
};

const PLAIN = {
	levels: [
		['', { [MAC.A]: 'a', [MAC.SECTION]: '@' }],
		['anyShift', { [MAC.A]: 'A' }]
	]
};

const preserved = (parts, convention = 'iso') =>
	IO.importKeylayout(keylayout(parts), 'fixture', convention);

/** One fill source of a .keylayout, as a host supplies it. */
function fillSource(id, parts, convention = 'iso') {
	const sources = IO.fillSources([{ id, name: `My ${id}`, convention, text: keylayout(parts) }]);
	return sources.find((entry) => entry.id === id);
}
const reference = (id) => IO.fillSources([]).find((entry) => entry.id === id);

const layer = (doc, id) => clone(doc.layers.find((entry) => entry.id === id));

// ==============================
// ======= 2/ Conversions =======
// ==============================

test('a converted import types what its .keylayout typed', () => {
	const { doc, lost } = IO.convertImport(preserved(PLAIN));
	assert.deepEqual(lost, ['keylayout_original_xml']);
	assert.equal(IO.isPreserved(doc), false);
	assert.equal(doc.layout.id, 'fixture');
	assert.deepEqual(layer(doc, 'base').keys, { KeyA: { text: 'a' }, Backquote: { text: '@' } });
	assert.deepEqual(layer(doc, 'shift').keys, { KeyA: { text: 'A' } });
	// Code 10 is the key left of 1 on an ISO keyboard, and left of Z in ANSI numbering.
	const ansi = IO.convertImport(preserved(PLAIN, 'ansi')).doc;
	assert.deepEqual(layer(ansi, 'base').keys, {
		KeyA: { text: 'a' },
		IntlBackslash: { text: '@' }
	});
});

test('only a preserved import converts, and an inexact one is refused', () => {
	const doc = IO.create('demo', 'Demo');
	refuses(() => IO.convertImport(doc), 'source_not_imported', 'imported_keylayout');
	refuses(() => IO.approximateImport(doc), 'source_not_imported', 'imported_keylayout');
	assert.throws(() => IO.convertImport(preserved(CHAINED)), {
		name: 'SourceError',
		code: 'source_import_dead_key_conflict'
	});
});

test('an approximate conversion keeps five levels and every dead key they reach', () => {
	const { doc, lost } = IO.approximateImport(preserved(CHAINED));
	assert.deepEqual(clone(doc), {
		format: 'ergopti-layout',
		version: 1,
		layout: { id: 'fixture', name: 'Fixture' },
		physical: { base: 'iso' },
		layers: CHAINED_LAYERS,
		dead_keys: CHAINED_DEAD_KEYS
	});
	assert.deepEqual(lost, ['keylayout_original_xml', 'keylayout_sided_modifiers']);
	assert.deepEqual(clone(IO.check(doc)), { ok: true });
});

test('dead keys that chain into each other convert once each', () => {
	const parts = {
		levels: [['', { [MAC.B]: { action: 'dead_one' }, [MAC.S]: { action: 'dead_two' } }]],
		actions: {
			dead_one: { none: { next: 'one' } },
			dead_two: { none: { next: 'two' } },
			x: { none: { output: 'x' }, one: { next: 'two' }, two: { next: 'two' } }
		},
		terminators: { one: '1', two: '2' }
	};
	const { doc } = IO.approximateImport(preserved(parts));
	const { KeyB, KeyS } = layer(doc, 'base').keys;
	assert.deepEqual(
		new Map(doc.dead_keys.map((entry) => [entry.id, clone(entry.rules)])),
		new Map([
			[KeyS.dead_key, [{ input: 'x', next: KeyS.dead_key }]],
			[KeyB.dead_key, [{ input: 'x', next: KeyS.dead_key }]]
		])
	);
});

test('a conversion shares nothing with the one before it', () => {
	const first = IO.approximateImport(preserved(CHAINED)).doc;
	for (const entry of first.layers) entry.required.push('control');
	assert.deepEqual(clone(IO.approximateImport(preserved(CHAINED)).doc.layers), CHAINED_LAYERS);
});

test('an approximate conversion lists what this file loses', () => {
	const losses = (parts, convention) => IO.approximateImport(preserved(parts, convention)).lost;
	const always = ['keylayout_original_xml', 'keylayout_sided_modifiers'];
	assert.deepEqual(losses(PLAIN, 'ansi'), [...always, 'keylayout_ansi_projected_iso']);
	assert.deepEqual(losses(AMBIGUOUS, 'iso'), [...always, 'keylayout_ambiguous_compositions']);
	assert.deepEqual(losses(AMBIGUOUS, 'ansi'), [
		...always,
		'keylayout_ansi_projected_iso',
		'keylayout_ambiguous_compositions'
	]);
	const ansi = IO.approximateImport(preserved(PLAIN, 'ansi')).doc;
	assert.deepEqual(clone(ansi.physical), { base: 'iso' });
	assert.deepEqual(layer(ansi, 'base').keys.IntlBackslash, { text: '@' });
	assert.ok(!('dead_keys' in ansi), 'no dead key, no record of them');
});

test('an approximate conversion keeps the records added to the import', () => {
	const doc = preserved(PLAIN);
	const records = {
		modifiers: [{ id: 'nav', mode: 'held', keys: ['F13'] }],
		keys: { KeyA: { name: 'A' } },
		remap: { KeyB: 'KeyC' },
		shortcuts: [
			{ key: 'KeyA', modifiers: ['control'], send_key: 'KeyB', send_modifiers: ['control'] }
		],
		windows: { flags: ['altgr'] },
		exports: { linux: { name: 'fixture' } }
	};
	Object.assign(doc, clone(records));
	doc.layout.author = 'Someone';
	const converted = IO.approximateImport(doc).doc;
	for (const [field, record] of Object.entries(records))
		assert.deepEqual(clone(converted[field]), record, field);
	assert.deepEqual(clone(converted.layout), {
		id: 'fixture',
		name: 'Fixture',
		author: 'Someone'
	});
	converted.modifiers[0].keys.push('F14');
	converted.layout.name = 'Changed';
	assert.deepEqual(clone(doc.modifiers), records.modifiers, 'the import itself is not changed');
	assert.equal(doc.layout.name, 'Fixture');
});

test('only the dead-key states a key reaches come along, whatever their names', () => {
	const parts = {
		levels: [['', { [MAC.E]: { action: 'e' } }]],
		actions: {
			e: { none: { output: 'e' }, undefined: { next: 'lost' } },
			dead_lost: { none: { next: 'undefined' } }
		},
		terminators: { undefined: 'u', lost: 'l' }
	};
	const { doc } = IO.approximateImport(preserved(parts));
	assert.deepEqual(layer(doc, 'base').keys, { KeyE: { text: 'e' } });
	assert.ok(!('dead_keys' in doc));
	parts.levels[0][1][MAC.B] = { action: 'dead_one' };
	parts.actions.dead_one = { none: { next: 'one' } };
	const reached = IO.approximateImport(preserved(parts)).doc.dead_keys;
	assert.deepEqual(
		reached.map((entry) => entry.name),
		['one']
	);
});

// ==================================
// ======= 3/ Starting points =======
// ==================================

test('a layout starts from a built-in reference by its levels', () => {
	const { doc, lost } = IO.startFrom(reference('qwerty'), 'mine', 'Mine');
	assert.deepEqual(lost, []);
	assert.deepEqual(clone(doc.layout), { id: 'mine', name: 'Mine' });
	assert.deepEqual(
		doc.layers.map((entry) => entry.id),
		['base', 'shift', 'altgr', 'shift_altgr', 'command']
	);
	assert.deepEqual(layer(doc, 'base').keys.KeyQ, { text: 'q' });
	assert.deepEqual(layer(doc, 'shift').keys.Digit1, { text: '!' });
	assert.deepEqual(layer(doc, 'altgr').keys, {});
	assert.deepEqual(layer(doc, 'command').keys.KeyQ, { text: 'q' });
	assert.ok(!('dead_keys' in doc));

	const azerty = IO.startFrom(reference('azerty'), 'mine', 'Mine').doc;
	const dead = layer(azerty, 'base').keys.BracketLeft.dead_key;
	const circumflex = azerty.dead_keys.find((entry) => entry.id === dead);
	assert.equal(circumflex.terminator, '^');
	assert.deepEqual(clone(circumflex.rules.find((rule) => rule.input === 'e')), {
		input: 'e',
		text: 'ê'
	});
	assert.equal(azerty.dead_keys.length, 4, 'circumflex, diaeresis, tilde and grave');
});

test('a layout starts from a .keylayout exactly when it converts', () => {
	const { doc, lost } = IO.startFrom(fillSource('plain', PLAIN, 'ansi'), 'mine', 'Mine');
	assert.deepEqual(lost, []);
	assert.deepEqual(clone(doc.layout), { id: 'mine', name: 'Mine' });
	// The exact conversion has the file's own levels, not the five projected ones.
	assert.deepEqual(
		doc.layers.map((entry) => entry.id),
		['base', 'shift']
	);
	assert.deepEqual(layer(doc, 'base').keys.IntlBackslash, { text: '@' });
});

test('a layout starts approximately from a .keylayout the exact importer refuses', () => {
	const { doc, lost } = IO.startFrom(fillSource('chained', CHAINED), 'mine', 'Mine');
	assert.deepEqual(clone(doc), {
		format: 'ergopti-layout',
		version: 1,
		layout: { id: 'mine', name: 'Mine' },
		physical: { base: 'iso' },
		layers: CHAINED_LAYERS,
		dead_keys: CHAINED_DEAD_KEYS
	});
	assert.deepEqual(lost, ['keylayout_sided_modifiers']);
	assert.deepEqual(IO.startFrom(fillSource('both', AMBIGUOUS, 'ansi'), 'mine', 'Mine').lost, [
		'keylayout_sided_modifiers',
		'keylayout_ansi_projected_iso',
		'keylayout_ambiguous_compositions'
	]);
	const { parsed } = fillSource('chained', CHAINED);
	delete parsed.ambiguous;
	assert.deepEqual(IO.startFrom({ id: 'bare', name: 'Bare', parsed }, 'mine', 'Mine').lost, []);
});

test('a failure of the exact importer that is no refusal is not hidden', () => {
	const error = new RangeError('internal');
	const real = Compiler.importStructured;
	Compiler.importStructured = () => {
		throw error;
	};
	try {
		assert.throws(
			() => IO.startFrom(fillSource('plain', PLAIN), 'mine', 'Mine'),
			(thrown) => thrown === error
		);
	} finally {
		Compiler.importStructured = real;
	}
});

test('a layout starts from another module’s source document', () => {
	const model = IO.create('library', 'Library');
	model.layout.author = 'Someone';
	model.layers[0].keys = { KeyA: { text: 'a' } };
	const before = clone(model);
	const { doc, lost } = IO.startFromDocument(model, 'mine', 'Mine');
	assert.deepEqual(clone(doc), {
		...before,
		layout: { id: 'mine', name: 'Mine', author: 'Someone' }
	});
	assert.deepEqual(lost, []);
	assert.deepEqual(clone(model), before, 'the given document is not changed');
	assert.throws(() => IO.startFromDocument({ ...model, version: 2 }, 'mine', 'Mine'), {
		code: 'source_version'
	});
});

// ================================
// ======= 4/ Layer filling =======
// ================================

test('the fill sources are the references, then every readable supplied layout', () => {
	for (const none of [undefined, null, []])
		assert.deepEqual(
			IO.fillSources(none).map(({ id, name }) => [id, name]),
			[
				['qwerty', 'QWERTY (US)'],
				['azerty', 'AZERTY (FR)']
			]
		);
	assert.equal(reference('azerty').parsed.cells.KeyQ.base.text, 'a');
	const text = keylayout(PLAIN);
	const sources = IO.fillSources([
		{ id: 'broken', name: 'Broken', convention: 'iso', text: '<keyboard name="x"/>' },
		{ id: 'odd', name: 'Odd', convention: 'jis', text },
		{ id: 'plain', name: 'Plain', convention: 'ansi', text }
	]);
	assert.deepEqual(
		sources.map((entry) => entry.id),
		['qwerty', 'azerty', 'plain'],
		'an unreadable layout is left out'
	);
	const { parsed, ...plain } = sources[2];
	assert.deepEqual(plain, { id: 'plain', name: 'Plain', convention: 'ansi', text });
	assert.deepEqual(parsed, LayoutComposer.parseSource('plain', text, 'ansi', COMPOSER));
	assert.throws(() => IO.fillSources([null]), TypeError, 'a broken host is not a broken layout');
});

test('filling a layer replaces its keys with one level of another layout', () => {
	const doc = IO.create('demo', 'Demo');
	doc.layers[0].keys = { F13: { text: 'x' } };
	doc.layers.push({
		id: 'shift',
		required: ['shift'],
		optional: [],
		keys: { KeyA: { text: 'Z' } }
	});
	const before = clone(doc);
	const next = IO.fillLayer(doc, fillSource('plain', PLAIN), 'shift', 'base');
	assert.deepEqual(clone(next), {
		...before,
		layers: [
			{ id: 'base', required: [], optional: [], keys: { KeyA: { text: 'A' } } },
			before.layers[1]
		]
	});
	assert.deepEqual(clone(doc), before, 'the given document is not changed');
	doc.dead_keys = [];
	assert.ok(!('dead_keys' in IO.fillLayer(doc, reference('qwerty'), 'base', 'base')));
});

test('a filled level brings its dead keys, once however often it is filled', () => {
	const doc = IO.create('demo', 'Demo');
	doc.layers.push({ id: 'shift', required: ['shift'], optional: [], keys: {} });
	doc.dead_keys = [{ id: 'mine', terminator: '~', rules: [] }];
	const terminators = (source) => source.dead_keys.map((entry) => entry.terminator);
	const azerty = reference('azerty');
	const once = IO.fillLayer(doc, azerty, 'base', 'base');
	assert.deepEqual(terminators(once), ['~', '^']);
	assert.equal(layer(once, 'base').keys.BracketLeft.dead_key, once.dead_keys[1].id);
	assert.deepEqual(clone(IO.fillLayer(once, azerty, 'base', 'base')), clone(once));

	// Each level and each layout keeps its own dead keys, same state name or not.
	const both = IO.fillLayer(once, azerty, 'shift', 'shift');
	assert.deepEqual(terminators(both), ['~', '^', '¨']);
	assert.equal(layer(both, 'shift').keys.BracketLeft.dead_key, both.dead_keys[2].id);
	const other = (id) =>
		fillSource(id, {
			levels: [
				['', { [MAC.B]: { action: 'dead' } }],
				['anyShift', { [MAC.S]: { action: 'dead' } }]
			],
			actions: { dead: { none: { next: 'circumflex' } } },
			terminators: { circumflex: id }
		});
	let mixed = both;
	for (const id of ['5x', 'other', 'azerty_base'])
		for (const level of ['base', 'shift']) mixed = IO.fillLayer(mixed, other(id), level, level);
	assert.deepEqual(terminators(mixed), [
		'~',
		'^',
		'¨',
		'5x',
		'5x',
		'other',
		'other',
		'azerty_base',
		'azerty_base'
	]);
	assert.equal(new Set(mixed.dead_keys.map((entry) => entry.id)).size, mixed.dead_keys.length);
});

test('a layer that cannot be filled is refused', () => {
	refuses(
		() => IO.fillLayer(preserved(PLAIN), reference('qwerty'), 'base', 'base'),
		'source_preserved',
		'imported_keylayout'
	);
	const doc = IO.create('demo', 'Demo');
	refuses(
		() => IO.fillLayer(doc, reference('qwerty'), 'base', 'altgr'),
		'layer_unknown',
		'layers.altgr'
	);
	delete doc.layers;
	for (const id of ['base', undefined])
		refuses(
			() => IO.fillLayer(doc, reference('qwerty'), 'base', id),
			'layer_unknown',
			`layers.${id}`
		);
});

console.log(`[OK] layout editor source I/O, imports and starting points: ${checks} checks`);
