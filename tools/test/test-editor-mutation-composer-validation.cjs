// tools/test/test-editor-mutation-composer-validation.cjs

/**
 * ==============================================================================
 * MODULE: Layout Composer Validation Tests
 * DESCRIPTION:
 * Holds composer_model.js to {editor}/docs/layout-composer.md: the published
 * constants and every validation problem of a declaration.
 *
 * FEATURES & RATIONALE:
 * 1. Small hand-written sources and key tables, so an expected layout can be
 *    checked against the documented rules by eye.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const {
	Composer,
	clone,
	DIGIT_CODES,
	EDGE_CODES,
	source
} = require('./lib/editor-mutation-composer-build.cjs');

// =====================================
// ======= 1/ Published contract =======
// =====================================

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

console.log('test-editor-mutation-composer-validation: OK');
