// tools/test/test-editor-mutation-sourceio-startfill.cjs

/**
 * ==============================================================================
 * MODULE: Layout Editor Source I/O Tests, Starting Points and Layer Filling
 * DESCRIPTION:
 * Checks how {editor}/src/common/layout_editor/source_io.js starts a new source
 * from another layout and fills a layer from one level of another layout, with
 * the list of what each loses.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const vm = require('node:vm');
const { loadEditorPackage } = require('./lib/layout-editor-package.cjs');
const { test, runChecks, refuses, clone } = require('./lib/editor-mutation-sourceio.cjs');
const {
	MAC,
	keylayout,
	CHAINED,
	CHAINED_LAYERS,
	CHAINED_DEAD_KEYS,
	AMBIGUOUS,
	PLAIN,
	preserved,
	fillSource,
	reference,
	layer
} = require('./lib/editor-mutation-sourceio-keylayouts.cjs');

const { IO, LayoutComposer, COMPOSER } = loadEditorPackage();
const Compiler = vm.runInThisContext('LayoutSourceCompiler');

// ==================================
// ======= 1/ Starting points =======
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
// ======= 2/ Layer filling =======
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

runChecks('starting points and layer filling');
