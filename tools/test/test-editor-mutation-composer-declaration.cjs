// tools/test/test-editor-mutation-composer-declaration.cjs

/**
 * ==============================================================================
 * MODULE: Layout Composer Declaration Edit Tests
 * DESCRIPTION:
 * Holds composer_model.js to {editor}/docs/layout-composer.md: the declaration
 * edits, its stored bytes and how a stored declaration is read back.
 *
 * FEATURES & RATIONALE:
 * 1. Small hand-written sources and key tables, so an expected layout can be
 *    checked against the documented rules by eye.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { Composer, source } = require('./lib/editor-mutation-composer-build.cjs');

// ====================================
// ======= 1/ Declaration edits =======
// ====================================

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

console.log('test-editor-mutation-composer-declaration: OK');
