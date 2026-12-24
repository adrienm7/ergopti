// tools/test/lib/editor-mutation-sourceio-keylayouts.cjs

/**
 * ==============================================================================
 * MODULE: Layout Editor Source I/O Import Fixtures
 * DESCRIPTION:
 * The .keylayout files the import checks of test-editor-mutation-sourceio-*.cjs
 * read, small enough to say by hand what each key and each dead key must do in
 * the converted source.
 * ==============================================================================
 */

'use strict';

const { loadEditorPackage } = require('./layout-editor-package.cjs');
const { clone } = require('./editor-mutation-sourceio.cjs');

const { IO } = loadEditorPackage();

// The macOS key codes the fixtures use (Events.h, kVK_ANSI_*; 10 is kVK_ISO_Section).
const MAC = { A: 0, S: 1, X: 7, SECTION: 10, B: 11, E: 14 };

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

module.exports = {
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
};
