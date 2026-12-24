// tools/test/test-editor-mutation-composer-build.cjs

/**
 * ==============================================================================
 * MODULE: Layout Composer Build Behaviour Tests
 * DESCRIPTION:
 * Holds the writing half of composer_model.js to
 * packages/layout/editor/docs/layout-composer.md and layout-option-emulation.md:
 * the validation problems, the number-row options, the composition of layers,
 * dead keys and shortcuts, the .keylayout file and the declaration edits.
 *
 * FEATURES & RATIONALE:
 * 1. Small hand-written sources and key tables, so an expected layout can be
 *    checked against the documented rules by eye.
 * 2. The package source runs, never the app mount: a mutation run changes the
 *    package file.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { runScript, scriptPath } = require('./lib/layout-editor-package.cjs');

runScript(scriptPath('src/common/layout_composer/composer_model.js'));
const Composer = globalThis.LayoutComposer;

const clone = (value) => JSON.parse(JSON.stringify(value));
const text = (value) => ({ text: value });
const dead = (action) => ({ dead: { action } });

// ====================================
// ======= 1/ Published contract =======
// ====================================

assert.equal(Composer.SCHEMA_VERSION, 1);
assert.equal(Composer.COMPOSED_ID, 'composed');
assert.deepEqual(Composer.LAYER_IDS, ['base', 'shift', 'altgr', 'shift_altgr']);
assert.deepEqual(Composer.SOURCE_LAYERS, ['base', 'shift', 'altgr', 'shift_altgr', 'command']);
assert.equal(Composer.CAPS_LAYER, 'caps');
assert.deepEqual(Composer.SHORTCUT_MODIFIERS, ['meta', 'ctrl', 'alt']);
assert.deepEqual(Composer.OVERRIDE_TARGETS, [
	'base',
	'shift',
	'altgr',
	'shift_altgr',
	'caps',
	'meta',
	'ctrl',
	'alt'
]);
assert.deepEqual(Composer.CONVENTIONS, ['iso', 'ansi']);
assert.deepEqual(Composer.ROW_ORDERS, ['native', 'digits', 'symbols']);

const DIGITS = ['1', '2', '3', '4', '5', '6', '7', '8', '9', '0'];
const DIGIT_CODES = DIGITS.map((digit) => `Digit${digit}`);
const EDGE_CODES = ['Backquote', 'Minus', 'Equal'];
assert.deepEqual(Composer.ROW_DIGIT_CODES, DIGIT_CODES);
assert.deepEqual(Composer.ROW_EDGE_CODES, EDGE_CODES);

// =============================
// ======= 2/ Validation =======
// =============================

for (const value of ['a', ' ', '12345678', '\u{1F600}'.repeat(8)])
	assert.equal(Composer.isLegalOutput(value), true, JSON.stringify(value));
for (const value of ['', '123456789', '\u{1F600}'.repeat(9), 'a\u0001', '\u0085', null, 5, ['a']])
	assert.equal(Composer.isLegalOutput(value), false, JSON.stringify(value));

const SMALL_TABLE = {
	keys: [
		{ code: 'KeyA', mac: 0 },
		{ code: 'KeyB', mac: 11 }
	]
};
const SMALL_SOURCES = {
	one: { cells: {} },
	two: { cells: {} }
};
const VALID = {
	schema_version: 1,
	name: 'Valid',
	keycode_convention: 'iso',
	layers: { base: { source: 'one' } }
};

/** Checks the whole problem list of the valid declaration with some fields replaced. */
function finds(changes, problems) {
	const declaration = { ...clone(VALID), ...changes };
	assert.deepEqual(
		Composer.validate(declaration, SMALL_SOURCES, SMALL_TABLE),
		{
			ok: problems.length === 0,
			problems: problems.map(([code, path, detail = '']) => ({ code, path, detail }))
		},
		JSON.stringify(changes)
	);
}

for (const value of [null, undefined, [], 'x', 3])
	assert.deepEqual(Composer.validate(value, SMALL_SOURCES, SMALL_TABLE), {
		ok: false,
		problems: [{ code: 'declaration_invalid', path: '', detail: '' }]
	});

finds({}, []);
finds({ keycode_convention: 'ansi' }, []);
finds({ schema_version: 2 }, [['schema_version', 'schema_version', '2']]);
finds({ schema_version: undefined }, [['schema_version', 'schema_version', 'undefined']]);
finds({ keycode_convention: 'jis' }, [['convention_invalid', 'keycode_convention']]);

finds({ name: 'n'.repeat(64) }, []);
finds({ name: '\u{1F600}'.repeat(64) }, []);
finds({ name: ' a ' }, []);
for (const name of ['', '  ', 'a\nb', 'n'.repeat(65), 5, undefined, ['a']])
	finds({ name }, [['name_invalid', 'name']]);

for (const layers of [undefined, null, [], 'x']) finds({ layers }, [['layers_invalid', 'layers']]);
finds({ layers: {} }, [['base_missing', 'layers.base']]);
finds({ layers: { shift: { source: 'one' } } }, [['base_missing', 'layers.base']]);
finds(
	{
		layers: {
			base: { source: 'one', layer: 'command' },
			shift: { source: 'two', layer: 'base' },
			altgr: { source: 'two' },
			shift_altgr: { source: 'one', layer: 'shift_altgr' }
		}
	},
	[]
);
finds(
	{
		layers: {
			base: { source: 'nowhere', layer: 'caps' },
			shift: { source: 'one', layer: 'caps' },
			altgr: 'one',
			shift_altgr: null,
			caps: { source: 'one' }
		}
	},
	[
		['unknown_source', 'layers.base.source', 'nowhere'],
		['unknown_layer', 'layers.shift.layer', 'caps'],
		['spec_invalid', 'layers.altgr'],
		['spec_invalid', 'layers.shift_altgr'],
		['unknown_layer', 'layers.caps', 'caps']
	]
);
finds({ layers: { base: {} } }, [['unknown_source', 'layers.base.source', 'undefined']]);
finds({ layers: { base: { source: ['one'] } } }, [['unknown_source', 'layers.base.source', 'one']]);
finds({ layers: { base: { source: 'toString' } } }, [
	['unknown_source', 'layers.base.source', 'toString']
]);

for (const shortcuts of [null, 3, []]) finds({ shortcuts }, [['shortcuts_invalid', 'shortcuts']]);
finds(
	{
		shortcuts: {
			default: { source: 'one' },
			meta: { source: 'one', layer: 'command' },
			ctrl: { source: 'two' },
			alt: { source: 'two', layer: 'shift' }
		}
	},
	[]
);
finds({ shortcuts: { hyper: { source: 'one' }, default: { source: 'x' }, ctrl: 'one' } }, [
	['unknown_shortcut', 'shortcuts.hyper', 'hyper'],
	['unknown_source', 'shortcuts.default.source', 'x'],
	['spec_invalid', 'shortcuts.ctrl']
]);

for (const rows of [null, 'digits', []]) finds({ rows }, [['rows_invalid', 'rows']]);
for (const rows of [
	{},
	{ order: 'native' },
	{ order: 'digits', edges: true },
	{ order: 'symbols', edges: false }
])
	finds({ rows }, []);
finds({ rows: { order: 'both', edges: 'yes', extra: 1 } }, [
	['rows_invalid', 'rows.extra', 'extra'],
	['rows_invalid', 'rows.order', 'order: both'],
	['rows_invalid', 'rows.edges', 'edges: yes']
]);

for (const overrides of [null, 'x', []]) finds({ overrides }, [['overrides_invalid', 'overrides']]);
finds({ overrides: { nowhere: 'x', base: 'x', ctrl: { KeyA: 'a' } } }, [
	['unknown_target', 'overrides.nowhere', 'nowhere'],
	['overrides_invalid', 'overrides.base']
]);
finds(
	{
		overrides: {
			base: { KeyA: null, KeyB: 'b' },
			shift: { KeyA: { copy: { source: 'two', key: 'KeyB', layer: 'command' } } },
			altgr: {},
			shift_altgr: {},
			caps: { KeyA: 'A' },
			meta: {},
			alt: {}
		}
	},
	[]
);
const copyOf = (source, key, layer) => ({ KeyA: { copy: { source, key, layer } } });
finds(
	{
		overrides: {
			base: { KeyZ: 'z', KeyA: '123456789', KeyB: '' },
			shift: { KeyA: 42, KeyB: {} },
			altgr: { KeyA: { copy: 'one' }, KeyB: ['x'] },
			shift_altgr: copyOf('nowhere', 'KeyB', 'base'),
			caps: copyOf(['one'], 'KeyB', 'base'),
			meta: copyOf('one', 'KeyZ', 'base'),
			ctrl: copyOf('one', 'KeyB', 'caps'),
			alt: { KeyZ: null }
		}
	},
	[
		['unknown_key', 'overrides.base.KeyZ', 'KeyZ'],
		['output_invalid', 'overrides.base.KeyA'],
		['output_invalid', 'overrides.base.KeyB'],
		['override_invalid', 'overrides.shift.KeyA'],
		['override_invalid', 'overrides.shift.KeyB'],
		['override_invalid', 'overrides.altgr.KeyA'],
		['override_invalid', 'overrides.altgr.KeyB'],
		['unknown_source', 'overrides.shift_altgr.KeyA.copy.source', 'nowhere'],
		['unknown_source', 'overrides.caps.KeyA.copy.source', 'one'],
		['unknown_key', 'overrides.meta.KeyA.copy.key', 'KeyZ'],
		['unknown_layer', 'overrides.ctrl.KeyA.copy.layer', 'caps'],
		['unknown_key', 'overrides.alt.KeyZ', 'KeyZ']
	]
);

// =====================================
// ======= 3/ Number-row policy ========
// =====================================

const SYMBOLS = ['&', '~', '"', "'", '(', '-', '#', '_', '^', '@'];
const deadCell = (source, action) => ({ dead: { source, action } });
const symbol = (index) => (index === 4 ? deadCell('s', 'x') : text(SYMBOLS[index]));
const digit = (index) => text(DIGITS[index]);
const nothing = () => null;
const row = (plain, shift) =>
	DIGITS.map((_, index) => ({ plain: plain(index), shift: shift(index) }));

for (const [plain, shift, digits, symbols] of [
	[symbol, digit, '', 'already_symbols_first'],
	[digit, symbol, 'already_digits_first', ''],
	[digit, digit, 'digits_on_both', 'digits_on_both'],
	[symbol, symbol, 'symbols_on_both', 'symbols_on_both'],
	[digit, nothing, 'incomplete', 'incomplete'],
	[digit, () => text(''), 'incomplete', 'incomplete'],
	[nothing, digit, 'incomplete', 'incomplete'],
	[() => ({}), digit, 'incomplete', 'incomplete'],
	[nothing, nothing, 'no_digits', 'no_digits'],
	[symbol, nothing, 'no_digits', 'no_digits'],
	[nothing, symbol, 'no_digits', 'no_digits'],
	// A digit on another digit's key is a character like any other.
	[digit, (index) => text(DIGITS[(index + 1) % 10]), 'already_digits_first', ''],
	[(index) => (index === 9 ? digit(9) : symbol(index)), digit, 'mixed', 'mixed']
])
	assert.deepEqual(Composer.rowAvailability(row(plain, shift)), { digits, symbols });

/** Asserts a refusal that names its reason. */
const throwsRow = (call, message) =>
	assert.throws(call, (error) => {
		assert.ok(error instanceof Composer.ComposerError, String(error));
		assert.equal(error.message, message);
		return true;
	});
for (const levels of [[], row(digit, symbol).slice(1), null, { length: 10 }])
	throwsRow(
		() => Composer.rowAvailability(levels),
		'The number-row availability needs the ten digit keys.'
	);

{
	const usable = { digits: '', symbols: 'already_symbols_first' };
	assert.deepEqual(Composer.rowEffective('digits', usable), { mode: 'digits', reason: '' });
	assert.deepEqual(Composer.rowEffective('symbols', usable), {
		mode: 'native',
		reason: 'already_symbols_first'
	});
	assert.deepEqual(Composer.rowEffective('native', usable), { mode: 'native', reason: '' });
	assert.deepEqual(Composer.rowEffective('unknown', usable), { mode: 'native', reason: '' });
	assert.deepEqual(Composer.rowEffective('symbols', { digits: 'x', symbols: '' }), {
		mode: 'symbols',
		reason: ''
	});
}

const edgePair = (plain, shift) => ({ plain, shift });
const GOOD_EDGE = edgePair(text('-'), text('_'));
const edgesWith = (pair) => [GOOD_EDGE, GOOD_EDGE, pair];
for (const edges of [[], [GOOD_EDGE], null, { length: 3 }])
	throwsRow(
		() => Composer.rowEdgesAvailability(edges, 'digits'),
		'The edge-key availability needs the three edge keys.'
	);
for (const [pair, expected] of [
	[GOOD_EDGE, ''],
	[edgePair(text('a'), text('a')), 'edges_same'],
	[edgePair(text('a'), null), 'edges_incomplete'],
	[edgePair(null, text('a')), 'edges_incomplete'],
	[edgePair(text(''), text('a')), 'edges_incomplete'],
	[edgePair(text('a'), {}), 'edges_incomplete'],
	[edgePair(deadCell('s', 'x'), deadCell('s', 'x')), 'edges_same'],
	[edgePair(deadCell('s', 'x'), deadCell('s', 'y')), ''],
	[edgePair(deadCell('s', 'x'), deadCell('t', 'x')), ''],
	[edgePair(deadCell('s', 'x'), text('a')), ''],
	[edgePair(text('a'), deadCell('s', 'x')), ''],
	// A dead key is not the character it also shows.
	[edgePair(text('^'), { ...deadCell('s', 'x'), text: '^' }), '']
])
	for (const ordering of ['digits', 'symbols'])
		assert.equal(
			Composer.rowEdgesAvailability(edgesWith(pair), ordering),
			expected,
			JSON.stringify(pair)
		);
for (const ordering of ['native', undefined])
	assert.equal(Composer.rowEdgesAvailability(edgesWith(GOOD_EDGE), ordering), 'no_ordering');

// =================================
// ======= 4/ Layers composed ======
// =================================

/** A source with only the machinery its cells need. */
function source(cells, machinery = {}) {
	return {
		id: 'x',
		name: 'X',
		cells,
		actions: {},
		terminators: {},
		compositions: {},
		ambiguous: new Set(),
		...machinery
	};
}
const cellsOf = (base, shift, altgr, shiftAltgr, command) => ({
	base,
	shift,
	altgr,
	shift_altgr: shiftAltgr,
	command
});
const tableOf = (codes) => ({ keys: codes.map((code, mac) => ({ code, mac })) });
const declare = (changes = {}) => ({
	schema_version: 1,
	name: 'Test',
	keycode_convention: 'iso',
	layers: { base: { source: 'one' } },
	...changes
});
const out = (output) => ({ output });

{
	const sources = {
		one: source({
			KeyA: cellsOf(text('a'), text('A'), text('æ'), text('Æ'), text('q')),
			KeyB: cellsOf(text('b'), text('B'), null, null, text('w'))
		}),
		two: source({ KeyA: cellsOf(text('α'), text('Α'), text('1'), text('2'), text('3')) })
	};
	const table = tableOf(['KeyA', 'KeyB', 'KeyC']);
	const layout = Composer.compose(
		declare({
			layers: {
				base: { source: 'one' },
				shift: { source: 'two' },
				altgr: { source: 'two', layer: 'shift_altgr' }
			},
			shortcuts: {
				default: { source: 'one', layer: 'command' },
				ctrl: { source: 'two' }
			}
		}),
		sources,
		table
	);
	const nothingAt = {
		base: null,
		shift: null,
		caps: null,
		altgr: null,
		shift_altgr: null,
		meta: null,
		ctrl: null,
		alt: null
	};
	// The number-row state has its own section.
	delete layout.rows;
	assert.deepEqual(layout, {
		name: 'Test',
		convention: 'iso',
		keys: {
			KeyA: {
				base: out('a'),
				shift: out('Α'),
				caps: out('Α'),
				altgr: out('2'),
				shift_altgr: null,
				meta: out('q'),
				ctrl: out('α'),
				alt: out('q')
			},
			// The second source has no KeyB: Caps keeps the base letter.
			KeyB: { ...nothingAt, base: out('b'), caps: out('b'), meta: out('w'), alt: out('w') },
			KeyC: nothingAt
		},
		actions: {},
		terminators: {},
		problems: []
	});
	// Without shortcuts every chord follows the composed base layer.
	const plain = Composer.compose(
		declare({ overrides: { base: { KeyA: 'x' }, meta: { KeyB: null } } }),
		sources,
		table
	);
	assert.deepEqual(plain.keys.KeyA, {
		...nothingAt,
		base: out('x'),
		caps: out('x'),
		meta: out('x'),
		ctrl: out('x'),
		alt: out('x')
	});
	assert.equal(plain.keys.KeyB.meta, null);
	assert.deepEqual(plain.keys.KeyB.ctrl, out('b'));
}

// ---- The derived Caps level ----
{
	const sources = {
		one: source(
			{
				KeyA: cellsOf(text('é'), text('2')),
				KeyB: cellsOf(text(';'), text(':')),
				KeyC: cellsOf(text('c'), dead('d')),
				KeyD: cellsOf(dead('d'), text('D')),
				KeyE: cellsOf(null, text('E'))
			},
			{ actions: { d: { none: { output: '', next: 'x' } } } }
		)
	};
	const layout = Composer.compose(
		declare({
			layers: { base: { source: 'one' }, shift: { source: 'one' } },
			overrides: { caps: { KeyE: 'É' } }
		}),
		sources,
		tableOf(['KeyA', 'KeyB', 'KeyC', 'KeyD', 'KeyE'])
	);
	assert.deepEqual(
		Object.values(layout.keys).map((cells) => cells.caps),
		[out('2'), out(';'), out('c'), { action: 'one__d' }, out('É')]
	);
}

// ==================================
// ======= 5/ Dead keys composed ====
// ==================================

{
	const accents = source(
		{
			KeyA: cellsOf(dead('acute'), dead('acute')),
			KeyB: cellsOf(dead('lonely'), null)
		},
		{
			actions: {
				acute: {
					none: { output: '', next: 'acute' },
					grave: { output: '`', next: '' },
					acute: { output: '´', next: 'double' }
				},
				lonely: { none: { output: '', next: 'lonely' } },
				unused: { none: { output: '', next: 'unused' } }
			},
			terminators: { acute: '´', lonely: '?', unused: '!', '': 'nothing' },
			compositions: {
				acute: {
					e: { output: 'é', next: '' },
					b: { output: '', next: 'loop' },
					z: { output: 'ź', next: '' },
					w: { output: 'ẃ', next: '' },
					fi: { output: 'ﬁ', next: '' }
				},
				double: { e: { output: 'ő', next: '' } },
				// A state that leads back to itself ends all the same.
				loop: { b: { output: 'β', next: 'loop' } },
				grave: { e: { output: 'è', next: '' } },
				'': { e: { output: 'no', next: '' } }
			}
		}
	);
	const letters = source({
		KeyC: cellsOf(text('fi'), text('e')),
		KeyD: cellsOf(text('b'), text('n'))
	});
	const table = tableOf(['KeyA', 'KeyB', 'KeyC', 'KeyD']);
	const declaration = declare({
		layers: { base: { source: 'letters' }, shift: { source: 'letters' } },
		overrides: {
			base: {
				KeyA: { copy: { source: 'accents', key: 'KeyA', layer: 'base' } },
				KeyB: { copy: { source: 'accents', key: 'KeyB', layer: 'base' } }
			},
			// A character only Caps types composes; one only a chord types does not.
			caps: { KeyD: 'w' },
			ctrl: {
				KeyC: 'z',
				KeyD: 'e',
				KeyB: { copy: { source: 'accents', key: 'KeyA', layer: 'base' } }
			}
		}
	});
	const layout = Composer.compose(declaration, { letters, accents }, table);
	assert.deepEqual(layout.problems, []);
	assert.deepEqual(layout.actions, {
		accents__acute: {
			none: { output: '', next: 'accents__acute' },
			accents__grave: { output: '`', next: '' },
			accents__acute: { output: '´', next: 'accents__double' }
		},
		accents__lonely: { none: { output: '', next: 'accents__lonely' } },
		c_0062: {
			none: { output: 'b', next: '' },
			accents__acute: { output: '', next: 'accents__loop' },
			accents__loop: { output: 'β', next: 'accents__loop' }
		},
		c_0065: {
			none: { output: 'e', next: '' },
			accents__acute: { output: 'é', next: '' },
			accents__double: { output: 'ő', next: '' }
		},
		c_0066_0069: {
			none: { output: 'fi', next: '' },
			accents__acute: { output: 'ﬁ', next: '' }
		},
		c_0077: { none: { output: 'w', next: '' }, accents__acute: { output: 'ẃ', next: '' } }
	});
	// The character actions come in character order, whatever key types them.
	assert.deepEqual(Object.keys(layout.actions).slice(2), [
		'c_0062',
		'c_0065',
		'c_0066_0069',
		'c_0077'
	]);
	assert.deepEqual(layout.terminators, { accents__acute: '´', accents__lonely: '?' });
	assert.deepEqual(layout.keys, {
		KeyA: {
			base: { action: 'accents__acute' },
			shift: null,
			caps: { action: 'accents__acute' },
			altgr: null,
			shift_altgr: null,
			// A dead key in a chord types nothing.
			meta: null,
			ctrl: null,
			alt: null
		},
		KeyB: {
			base: { action: 'accents__lonely' },
			shift: null,
			caps: { action: 'accents__lonely' },
			altgr: null,
			shift_altgr: null,
			meta: null,
			ctrl: null,
			alt: null
		},
		KeyC: {
			base: { action: 'c_0066_0069' },
			shift: { action: 'c_0065' },
			caps: { action: 'c_0065' },
			altgr: null,
			shift_altgr: null,
			meta: out('fi'),
			ctrl: out('z'),
			alt: out('fi')
		},
		KeyD: {
			base: { action: 'c_0062' },
			shift: out('n'),
			caps: { action: 'c_0077' },
			altgr: null,
			shift_altgr: null,
			meta: out('b'),
			ctrl: out('e'),
			alt: out('b')
		}
	});
}

// ---- A text spelled like a script word is only a text ----
{
	const machinery = {
		actions: { d: { none: { output: '', next: 'd' } } },
		compositions: { d: { undefined: { output: 'U', next: '' } } }
	};
	const build = (cells) =>
		Composer.compose(declare(), { one: source(cells, machinery) }, tableOf(Object.keys(cells)));
	assert.deepEqual(build({ KeyA: cellsOf(dead('d')) }).actions, {
		one__d: { none: { output: '', next: 'one__d' } }
	});
	const layout = build({ KeyA: cellsOf(dead('d')), KeyB: cellsOf(text('undefined')) });
	assert.deepEqual(layout.keys.KeyA.base, { action: 'one__d' });
	assert.equal(layout.actions[layout.keys.KeyB.base.action].one__d.output, 'U');
}

// ---- Two sources whose ids and states join to the same text ----
{
	const deadSource = (state, made) =>
		source(
			{ KeyA: cellsOf(dead('d')), KeyB: cellsOf(dead('d')) },
			{
				actions: { d: { none: { output: '', next: state } } },
				terminators: { [state]: made },
				compositions: { [state]: { e: { output: made, next: '' } } }
			}
		);
	const layout = Composer.compose(
		declare({
			layers: { base: { source: 'a' }, shift: { source: 'ab', layer: 'base' } },
			overrides: { base: { KeyB: 'e' } }
		}),
		{ a: deadSource('bc', '1'), ab: deadSource('c', '2') },
		tableOf(['KeyA', 'KeyB'])
	);
	assert.deepEqual(layout.terminators, { a__bc: '1', ab__c: '2' });
	assert.deepEqual(layout.actions.c_0065, {
		none: { output: 'e', next: '' },
		a__bc: { output: '1', next: '' },
		ab__c: { output: '2', next: '' }
	});
}

// ---- A later source does not change the dead key an earlier one placed ----
{
	const deadSource = (action, state, terminator) =>
		source(
			{ KeyA: cellsOf(dead(action)) },
			{
				actions: { [action]: { none: { output: '', next: state } } },
				terminators: { [state]: terminator }
			}
		);
	const layout = Composer.compose(
		declare({
			layers: { base: { source: 'a' }, shift: { source: 'a__b', layer: 'base' } },
			overrides: { caps: { KeyA: null } }
		}),
		{ a: deadSource('b__c', 'first', '1'), a__b: deadSource('c', 'second', '2') },
		tableOf(['KeyA'])
	);
	const entered = layout.actions[layout.keys.KeyA.base.action].none.next;
	assert.equal(layout.terminators[entered], '1');
}

// ================================
// ======= 6/ Build refusals ======
// ================================

{
	const TWO_RESULTS = `<keyboard name="Twice"><layouts><layout first="0" last="0" mapSet="s" modifiers="m"/></layouts>
<modifierMap id="m" defaultIndex="0"/>
<keyMapSet id="s"><keyMap index="0"><key code="0" action="d"/><key code="1" action="e1"/><key code="2" action="d"/><key code="3" output="n"/></keyMap></keyMapSet>
<actions><action id="d"><when state="none" next="acute"/></action>
<action id="e1"><when state="none" output="e"/><when state="acute" output="é"/></action>
<action id="e2"><when state="none" output="e"/><when state="acute" output="è"/></action></actions></keyboard>`;
	const table = tableOf(['KeyA', 'KeyB', 'KeyC', 'KeyD']);
	const sources = { one: Composer.parseSource('one', TWO_RESULTS, 'iso', table) };
	assert.deepEqual(Composer.build(declare(), sources, table), {
		ok: false,
		problems: [{ code: 'ambiguous_composition', path: 'sources.one', detail: 'acute e' }],
		layout: null
	});
	// The doubt is no problem while no key types the character.
	const built = Composer.build(declare({ overrides: { base: { KeyB: 'n' } } }), sources, table);
	assert.equal(built.ok, true);
	assert.deepEqual(built.problems, []);
	assert.deepEqual(built.layout.keys.KeyB.base, out('n'));
	assert.deepEqual(Composer.build(declare({ name: '' }), sources, table), {
		ok: false,
		problems: [{ code: 'name_invalid', path: 'name', detail: '' }],
		layout: null
	});
	const silent = { KeyA: null, KeyB: null, KeyC: null, KeyD: null };
	assert.deepEqual(
		Composer.build(declare({ overrides: { base: silent, shift: { KeyA: 'a' } } }), sources, table),
		{
			ok: false,
			problems: [{ code: 'base_empty', path: 'layers.base', detail: '' }],
			layout: null
		}
	);
	// One base key is enough.
	delete silent.KeyD;
	assert.equal(Composer.build(declare({ overrides: { base: silent } }), sources, table).ok, true);
}

// ==========================================
// ======= 7/ Number-row options applied ====
// ==========================================

const ROW_CODES = DIGIT_CODES.concat(EDGE_CODES, ['KeyA']);
const ROW_TABLE = tableOf(ROW_CODES);
/** An AZERTY-like row: symbols on the base level, one of them a dead key. */
function rowSource() {
	const cells = {};
	DIGIT_CODES.forEach((code, index) => {
		const plain = index === 4 ? dead('d') : text(SYMBOLS[index]);
		cells[code] = cellsOf(plain, text(DIGITS[index]), text(`g${index}`));
	});
	cells.Backquote = cellsOf(text('²'), text('³'));
	cells.Minus = cellsOf(text('é'), text('É'));
	cells.Equal = cellsOf(text('='), text('+'));
	cells.KeyA = cellsOf(text('a'), text('A'));
	return source(cells, { actions: { d: { none: { output: '', next: 'd' } } } });
}
function composeRow(rows, { cells = {}, overrides, codes = ROW_CODES } = {}) {
	const one = rowSource();
	Object.assign(one.cells, cells);
	const declaration = declare({
		layers: { base: { source: 'one' }, shift: { source: 'one' }, altgr: { source: 'one' } }
	});
	if (rows) declaration.rows = rows;
	if (overrides) declaration.overrides = overrides;
	return Composer.compose(declaration, { one }, tableOf(codes));
}
const levelText = (layout, code, level) => {
	const cell = layout.keys[code][level];
	return cell && (cell.output === undefined ? cell.action : cell.output);
};
const levelsText = (layout, code) =>
	['base', 'shift', 'caps'].map((level) => levelText(layout, code, level));
const state = (order, reason, stored, applies, edges) => ({
	order,
	reason,
	edges: { stored, applies, reason: edges }
});

{
	const layout = composeRow({ order: 'digits', edges: true });
	assert.deepEqual(layout.rows, state('digits', '', true, true, ''));
	DIGIT_CODES.forEach((code, index) => {
		const was = index === 4 ? 'one__d' : SYMBOLS[index];
		assert.deepEqual(levelsText(layout, code), [DIGITS[index], was, DIGITS[index]], code);
		assert.equal(levelText(layout, code, 'altgr'), `g${index}`);
		// The chords keep the key's own base level; a dead one types nothing.
		assert.equal(levelText(layout, code, 'ctrl'), index === 4 ? null : was);
	});
	assert.deepEqual(levelsText(layout, 'Backquote'), ['³', '²', '³']);
	assert.deepEqual(levelsText(layout, 'Minus'), ['É', 'é', 'é'], 'Caps follows the new cased base');
	assert.deepEqual(levelsText(layout, 'Equal'), ['+', '=', '+']);
	assert.deepEqual(levelsText(layout, 'KeyA'), ['a', 'A', 'A'], 'another key is untouched');
	assert.equal(layout.actions.one__d.none.next, 'one__d', 'the dead cell keeps its machine');
}
for (const [rows, options, expected] of [
	[undefined, {}, state('native', '', false, false, '')],
	[{}, {}, state('native', '', false, false, '')],
	[{ order: 'native', edges: true }, {}, state('native', '', true, false, 'no_ordering')],
	[
		{ order: 'symbols', edges: false },
		{},
		state('native', 'already_symbols_first', false, false, '')
	],
	[
		{ order: 'symbols', edges: true },
		{},
		state('native', 'already_symbols_first', true, false, 'no_ordering')
	],
	[
		{ order: 'digits', edges: true },
		{ overrides: { base: { Digit3: '3' } } },
		state('native', 'mixed', true, false, 'no_ordering')
	],
	// A table without the whole row cannot take an ordering.
	[
		{ order: 'digits', edges: true },
		{ codes: ROW_CODES.filter((code) => code !== 'Digit0') },
		state('native', 'no_digits', true, false, 'no_ordering')
	],
	[
		{ order: 'digits', edges: true },
		{ codes: ROW_CODES.filter((code) => code !== 'Equal') },
		state('native', 'no_digits', true, false, 'no_ordering')
	],
	[
		{ order: 'digits', edges: false },
		{ codes: ROW_CODES.filter((code) => code !== 'Equal') },
		state('native', 'no_digits', false, false, 'no_ordering')
	]
]) {
	const layout = composeRow(rows, options);
	assert.deepEqual(layout.rows, expected, JSON.stringify(rows));
	assert.deepEqual(
		levelsText(layout, 'Digit1'),
		['&', '1', '&'],
		'a refused choice changes nothing'
	);
	assert.deepEqual(levelsText(layout, 'Minus'), ['é', 'É', 'É']);
}
for (const [rows, cells, expected] of [
	[{ order: 'digits', edges: false }, {}, state('digits', '', false, false, '')],
	[{ order: 'digits' }, {}, state('digits', '', false, false, '')],
	[
		{ order: 'digits', edges: true },
		{ Equal: cellsOf(text('='), null) },
		state('digits', '', true, false, 'edges_incomplete')
	],
	[
		{ order: 'digits', edges: true },
		{ Equal: cellsOf(text('='), text('=')) },
		state('digits', '', true, false, 'edges_same')
	]
]) {
	const layout = composeRow(rows, { cells });
	assert.deepEqual(layout.rows, expected);
	assert.deepEqual(levelsText(layout, 'Digit1'), ['1', '&', '1']);
	assert.deepEqual(levelsText(layout, 'Minus'), ['é', 'É', 'É'], 'the edges stay together');
}
{
	// A hand-made Caps cell, even an empty one, survives the exchange.
	const layout = composeRow(
		{ order: 'digits', edges: false },
		{ overrides: { caps: { Digit1: 'x', Digit2: null } } }
	);
	assert.deepEqual(levelsText(layout, 'Digit1'), ['1', '&', 'x']);
	assert.deepEqual(levelsText(layout, 'Digit2'), ['2', '~', null]);
	assert.deepEqual(levelsText(layout, 'Digit3'), ['3', '"', '3']);
}

// ==============================
// ======= 8/ The file ==========
// ==============================

assert.equal(Composer.escapeAttribute("a é'\u{1F600}~"), "a é'\u{1F600}~");
assert.equal(Composer.escapeAttribute('&<>"'), '&#x0026;&#x003C;&#x003E;&#x0022;');
assert.equal(Composer.escapeAttribute('\u0001\u001f \u007f'), '&#x0001;&#x001F; &#x007F;');

// FNV-1a test vectors (Fowler, Noll, Vo): "" 811c9dc5, "a" e40c292c, "foobar" bf9cf968.
assert.equal(Composer.keyboardId(''), -(2700000 + (0x811c9dc5 % 100000)));
assert.equal(Composer.keyboardId('a'), -(2700000 + (0xe40c292c % 100000)));
assert.equal(Composer.keyboardId('foobar'), -(2700000 + (0xbf9cf968 % 100000)));

// The keys that type no character of the layout, by Apple's virtual key code
// (Carbon HIToolbox/Events.h): what each sends in Apple's own layouts.
const UNUSED = '&#x0010;';
const OTHER = new Map([
	[36, '&#x000D;'], // Return
	[48, '&#x0009;'], // Tab
	[51, '&#x0008;'], // Delete
	[52, '&#x0003;'], // Enter of the older portables
	[53, '&#x001B;'], // Escape
	[65, '.'],
	[66, '&#x001D;'],
	[67, '*'],
	[69, '+'],
	[70, '&#x001C;'],
	[71, '&#x001B;'], // Clear
	[72, '&#x001F;'],
	[75, '/'],
	[76, '&#x0003;'], // Keypad Enter
	[77, '&#x001E;'],
	[78, '-'],
	[81, '='],
	[82, '0'],
	[83, '1'],
	[84, '2'],
	[85, '3'],
	[86, '4'],
	[87, '5'],
	[88, '6'],
	[89, '7'],
	[91, '8'],
	[92, '9'],
	[114, '&#x0005;'], // Help
	[115, '&#x0001;'], // Home
	[116, '&#x000B;'], // Page Up
	[117, '&#x007F;'], // Forward Delete
	[119, '&#x0004;'], // End
	[121, '&#x000C;'], // Page Down
	[123, '&#x001C;'], // Left
	[124, '&#x001D;'], // Right
	[125, '&#x001F;'], // Down
	[126, '&#x001E;'] // Up
]);
for (const code of [64, 79, 80, 118, 120, 122]) OTHER.set(code, UNUSED);
for (let code = 96; code <= 113; code++) OTHER.set(code, UNUSED);

// The eight levels, as the table of layout-composer.md lists them.
const SELECTORS = [
	['base', ''],
	['shift', 'anyShift caps?'],
	['caps', 'caps'],
	['altgr', 'anyOption caps?'],
	['shift_altgr', 'anyShift anyOption caps?'],
	['meta', 'command anyShift? caps?'],
	['ctrl', 'anyControl anyShift? caps?'],
	['alt', 'anyOption command anyShift? caps?']
];

{
	const empty = Object.fromEntries(SELECTORS.map(([id]) => [id, null]));
	const layout = {
		name: 'a',
		convention: 'ansi',
		keys: {
			Backquote: { ...empty, base: { action: 's__"d"' }, ctrl: out('<') },
			KeyA: { ...empty, base: { action: 'c_0061' }, shift: out('AB'), alt: out('q') }
		},
		actions: {
			's__"d"': { none: { output: '', next: 's__>' } },
			c_0061: {
				none: { output: 'a', next: '' },
				's__>': { output: '&', next: 's__2' }
			}
		},
		terminators: { 's__>': '>', s__2: '' },
		problems: []
	};
	const table = {
		keys: [
			{ code: 'Backquote', mac: { iso: 10, ansi: 50 } },
			{ code: 'KeyA', mac: 0 }
		]
	};
	// What the two keys write, level by level.
	const written = {
		base: ['action="c_0061"', 'action="s__&#x0022;d&#x0022;"'],
		shift: ['output="AB"', null],
		ctrl: [null, 'output="&#x003C;"'],
		alt: ['output="q"', null]
	};
	const expected = [
		'<?xml version="1.1" encoding="UTF-8"?>',
		'<!DOCTYPE keyboard SYSTEM "file://localhost/System/Library/DTDs/KeyboardLayout.dtd">',
		'<!-- Written by the ErgoptiPlus layout composer from a composition of registry layouts. -->',
		'<keyboard group="126" id="-2702220" maxout="2" name="a">',
		'\t<layouts>',
		'\t\t<layout first="0" last="0" mapSet="composed" modifiers="composedModifiers"/>',
		'\t</layouts>',
		'\t<modifierMap id="composedModifiers" defaultIndex="0">'
	];
	SELECTORS.forEach(([, keys], index) =>
		expected.push(
			`\t\t<keyMapSelect mapIndex="${index}">`,
			`\t\t\t<modifier keys="${keys}"/>`,
			'\t\t</keyMapSelect>'
		)
	);
	expected.push('\t</modifierMap>', '\t<keyMapSet id="composed">');
	SELECTORS.forEach(([id], index) => {
		const [keyA, backquote] = written[id] || [null, null];
		const lines = new Map([...OTHER].map(([code, output]) => [code, `output="${output}"`]));
		lines.set(0, keyA || `output="${UNUSED}"`);
		lines.set(50, backquote || `output="${UNUSED}"`);
		expected.push(`\t\t<keyMap index="${index}">`);
		for (let code = 0; code < 128; code++)
			if (lines.has(code)) expected.push(`\t\t\t<key code="${code}" ${lines.get(code)}/>`);
		expected.push('\t\t</keyMap>');
	});
	expected.push(
		'\t</keyMapSet>',
		'\t<actions>',
		'\t\t<action id="s__&#x0022;d&#x0022;">',
		'\t\t\t<when state="none" next="s__&#x003E;"/>',
		'\t\t</action>',
		'\t\t<action id="c_0061">',
		'\t\t\t<when state="none" output="a"/>',
		'\t\t\t<when state="s__&#x003E;" output="&#x0026;" next="s__2"/>',
		'\t\t</action>',
		'\t</actions>',
		'\t<terminators>',
		'\t\t<when state="s__&#x003E;" output="&#x003E;"/>',
		'\t\t<when state="s__2" output=""/>',
		'\t</terminators>',
		'</keyboard>',
		''
	);
	assert.deepEqual(Composer.serialize(layout, table).split('\n'), expected);

	/** The maxout of a layout with these outputs. */
	const maxout = (outputs, whens) =>
		/ maxout="(\d+)"/.exec(
			Composer.serialize(
				{
					...layout,
					keys: { KeyA: { ...empty, base: outputs[0], shift: outputs[1] } },
					actions: { x: whens },
					terminators: {}
				},
				table
			)
		)[1];
	assert.equal(maxout([null, null], { none: { output: '', next: 's' } }), '1');
	assert.equal(maxout([out('abc'), out('d')], { none: { output: 'ab', next: '' } }), '3');
	assert.equal(maxout([out('a'), null], { none: { output: 'abcd', next: '' } }), '4');
	assert.equal(maxout([out('\u{1F600}\u{1F600}'), null], {}), '2', 'code points, not code units');

	const named = Composer.serialize({ ...layout, name: 'R&D' }, table);
	assert.equal(Composer.parseModel(named).name, 'R&D');
}

// =======================================
// ======= 9/ Declaration edits ==========
// =======================================

{
	const declaration = Composer.emptyDeclaration('New', 'ansi', 'one');
	const from = (id) => ({ source: id });
	assert.deepEqual(declaration, {
		schema_version: 1,
		name: 'New',
		keycode_convention: 'ansi',
		layers: { base: from('one'), shift: from('one'), altgr: from('one'), shift_altgr: from('one') },
		shortcuts: {},
		overrides: {}
	});
	Composer.setLayerSource(declaration, 'base', 'two');
	Composer.setLayerSource(declaration, 'shift', 'two', 'altgr');
	Composer.setLayerSource(declaration, 'altgr', 'two', 'altgr');
	assert.deepEqual(declaration.layers, {
		base: from('two'),
		shift: { source: 'two', layer: 'altgr' },
		altgr: from('two'),
		shift_altgr: from('one')
	});
	Composer.setRowOptions(declaration, 'digits', true);
	assert.deepEqual(declaration.rows, { order: 'digits', edges: true });
}
{
	const declaration = {};
	const spec = { source: 'one', layer: 'command' };
	Composer.setShortcutSource(declaration, 'ctrl', spec);
	Composer.setShortcutSource(declaration, 'default', { source: 'two' });
	spec.source = 'changed later';
	assert.deepEqual(declaration.shortcuts, {
		ctrl: { source: 'one', layer: 'command' },
		default: { source: 'two' }
	});
	Composer.setShortcutSource(declaration, 'ctrl', null);
	assert.deepEqual(declaration.shortcuts, { default: { source: 'two' } });
}
{
	const declaration = {};
	Composer.clearOverride(declaration, 'base', 'KeyA');
	assert.deepEqual(declaration, {}, 'nothing to clear');
	const value = { copy: { source: 'one', key: 'KeyB', layer: 'base' } };
	Composer.setOverride(declaration, 'base', 'KeyA', value);
	Composer.setOverride(declaration, 'base', 'KeyB', null);
	Composer.setOverride(declaration, 'ctrl', 'KeyA', 'x');
	value.copy.key = 'changed later';
	assert.deepEqual(declaration.overrides, {
		base: { KeyA: { copy: { source: 'one', key: 'KeyB', layer: 'base' } }, KeyB: null },
		ctrl: { KeyA: 'x' }
	});
	Composer.clearOverride(declaration, 'alt', 'KeyA');
	Composer.clearOverride(declaration, 'base', 'KeyA');
	assert.deepEqual(declaration.overrides, { base: { KeyB: null }, ctrl: { KeyA: 'x' } });
	Composer.clearOverride(declaration, 'base', 'KeyB');
	assert.deepEqual(declaration.overrides, { ctrl: { KeyA: 'x' } }, 'an empty target goes away');
}

// ---- The stored bytes: fixed order, tabs, final newline ----
assert.equal(
	Composer.writeDeclaration({
		overrides: { alt: { KeyB: 'b', KeyA: null }, nowhere: { KeyA: 'x' }, base: { KeyC: 'c' } },
		rows: { extra: 1, edges: false, order: 'digits' },
		shortcuts: { alt: { source: 'a' }, default: { source: 'd' }, hyper: 1, meta: { source: 'm' } },
		layers: { shift: { source: 's' }, base: { source: 'b' }, other: 1 },
		keycode_convention: 'iso',
		name: 'Order',
		schema_version: 1,
		unknown: true
	}),
	`{
	"schema_version": 1,
	"name": "Order",
	"keycode_convention": "iso",
	"layers": {
		"base": {
			"source": "b"
		},
		"shift": {
			"source": "s"
		}
	},
	"shortcuts": {
		"default": {
			"source": "d"
		},
		"meta": {
			"source": "m"
		},
		"alt": {
			"source": "a"
		}
	},
	"overrides": {
		"base": {
			"KeyC": "c"
		},
		"alt": {
			"KeyA": null,
			"KeyB": "b"
		}
	},
	"rows": {
		"order": "digits",
		"edges": false
	}
}
`
);
assert.deepEqual(JSON.parse(Composer.writeDeclaration({ rows: { edges: true } })), {
	layers: {},
	shortcuts: {},
	overrides: {},
	rows: { edges: true }
});
// Only the declaration's own fields are stored.
assert.deepEqual(
	JSON.parse(Composer.writeDeclaration({ rows: Object.create({ order: 'digits' }) })).rows,
	{}
);
assert.equal('rows' in JSON.parse(Composer.writeDeclaration({ name: 'x' })), false);

for (const [stored, declaration, problem] of [
	[null, null, null],
	[undefined, null, null],
	['{"name":"x"}', { name: 'x' }, null],
	['{ not json', null, 'declaration_not_json'],
	['', null, 'declaration_not_json'],
	['[]', null, 'declaration_invalid'],
	['null', null, 'declaration_invalid'],
	['3', null, 'declaration_invalid']
])
	assert.deepEqual(Composer.readDeclaration(stored), { declaration, problem }, String(stored));

console.log('test-editor-mutation-composer-build: OK');
