// tools/test/test-editor-mutation-sourcemodel-import.cjs

/**
 * ==============================================================================
 * MODULE: Layout Source Model Behaviour Tests, Import and Capabilities
 * DESCRIPTION:
 * Covers the import of a .keylayout, its preservation export, the capabilities
 * report, the codec, the shared constants and the shortcut_key combinations of
 * LayoutSource.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const vm = require('node:vm');
const { S, XML, MINIMAL, clone, refuses } = require('./lib/editor-mutation-sourcemodel.cjs');

// =====================================
// ======= 1/ Import and export =======
// =====================================

const imported = () => S.importKeylayout(XML, 'kept', 'iso');
assert.deepEqual(imported(), {
	format: 'ergopti-layout',
	version: 1,
	layout: { id: 'kept', name: 'Kept' },
	physical: { base: 'iso' },
	imported_keylayout: { text: XML, convention: 'iso' }
});
assert.equal(S.importKeylayout(XML, 'kept', 'ansi').physical.base, 'ansi');
assert.throws(() => S.importKeylayout(XML, 'Kept', 'iso'), { path: 'layout.id' });
assert.throws(() => S.importKeylayout(XML, 'kept', 'jis'), { path: 'physical.base' });
assert.throws(() => S.importKeylayout('', 'kept', 'iso'), { path: 'imported_keylayout.text' });
assert.throws(() => S.importKeylayout(undefined, 'kept', 'iso'), {
	code: 'source_invalid',
	path: 'imported_keylayout.text'
});
for (const entity of ['<!ENTITY x "y">', '<!entity x "y">'])
	assert.throws(() => S.importKeylayout(entity + XML, 'kept', 'iso'), {
		code: 'source_xml_entity',
		path: 'imported_keylayout.text'
	});
// The composer's own refusal code names what is wrong with the file.
assert.throws(
	() => S.importKeylayout('<keyboard/>', 'kept', 'iso'),
	(error) => {
		assert.equal(error.code, 'source_keylayout');
		assert.match(error.path, /^keylayout_[a-z_]+$/);
		return true;
	}
);
{
	const composer = vm.runInThisContext('LayoutComposer');
	const real = composer.parseModel;
	composer.parseModel = () => {
		throw new Error('no code here');
	};
	try {
		assert.throws(() => imported(), { code: 'source_keylayout', path: 'no code here' });
	} finally {
		composer.parseModel = real;
	}
}
const withImport = (change) => {
	const doc = imported();
	change(doc);
	return doc;
};
refuses(
	(d) => (d.imported_keylayout.x = 1),
	'imported_keylayout.x',
	'source_unknown_field',
	withImport
);
refuses(
	(d) => delete d.imported_keylayout.text,
	'imported_keylayout.text',
	'source_invalid',
	withImport
);
refuses(
	(d) => {
		d.imported_keylayout = { text: 4 };
	},
	'imported_keylayout.convention',
	'source_invalid',
	withImport
);
refuses(
	(d) => (d.imported_keylayout.text = ''),
	'imported_keylayout.text',
	'source_invalid',
	withImport
);
refuses(
	(d) => (d.imported_keylayout.convention = 'jis'),
	'imported_keylayout.convention',
	'source_invalid',
	withImport
);
refuses((d) => (d.imported_keylayout = 'x'), 'imported_keylayout', 'source_invalid', withImport);
assert.doesNotThrow(() => S.validate(withImport((d) => (d.physical.base = 'ansi'))));

/** What the preservation export refuses, as its message lists it. */
function blockers(change) {
	try {
		S.exportKeylayout(withImport(change));
	} catch (error) {
		assert.equal(error.code, 'source_export_unavailable');
		return error.path;
	}
	return '';
}
assert.equal(S.exportKeylayout(imported()), XML);
assert.equal(
	blockers((d) => (d.layout.name = 'Other')),
	'layout.name'
);
assert.equal(
	blockers((d) => (d.physical.base = 'ansi')),
	'physical.base'
);
assert.equal(
	blockers((d) => (d.physical.ansi_extra_key = 'KeyA')),
	'physical.ansi_extra_key'
);
const EDITS = {
	modifiers: [{ id: 'nav', mode: 'held', keys: ['F1'] }],
	layers: [{ id: 'base', required: [], optional: [], keys: {} }],
	dead_keys: [{ id: 'd', terminator: '', rules: [] }],
	keys: { KeyA: {} },
	remap: { KeyA: 'KeyB' },
	shortcuts: [{ key: 'KeyA', modifiers: [], send_key: 'KeyB', send_modifiers: [] }],
	tap_holds: [{ key: 'KeyA', tap: { text: 'a' }, hold_modifier: 'shift', threshold_ms: 1 }],
	windows: { kana_key: 'F1' },
	magic: [{ id: 'm', rules: [] }]
};
for (const [field, value] of Object.entries(EDITS)) {
	assert.equal(
		blockers((d) => (d[field] = value)),
		field
	);
	// An empty record edits nothing.
	assert.equal(
		blockers((d) => (d[field] = Array.isArray(value) ? [] : {})),
		''
	);
}
assert.equal(
	blockers((d) => {
		d.layout.name = 'Other';
		d.remap = { KeyA: 'KeyB' };
		d.windows = { kana_key: 'F1' };
	}),
	'layout.name, remap, windows'
);
assert.equal(
	blockers((d) => (d.exports = { macos: { format: 'bundle' } })),
	'exports.macos.format'
);
assert.equal(
	blockers((d) => (d.exports = { macos: { format: 'iso' } })),
	''
);
assert.equal(
	blockers((d) => (d.exports = {})),
	''
);
assert.equal(
	blockers((d) => (d.exports = { linux: {} })),
	''
);
assert.throws(() => S.exportKeylayout(clone(MINIMAL)), {
	code: 'source_export_unavailable',
	path: 'keylayout_generation_not_implemented'
});
assert.throws(() => S.exportKeylayout(withImport((d) => (d.version = 2))), {
	code: 'source_version'
});

// A converter takes the XML under another name or packaging, not an edit.
assert.deepEqual(
	S.conversionSource(
		withImport((d) => {
			d.layout.name = 'Other';
			d.exports = { macos: { format: 'bundle' } };
		})
	),
	{ text: XML, convention: 'iso' }
);
assert.throws(() => S.conversionSource(withImport((d) => (d.remap = { KeyA: 'KeyB' }))), {
	code: 'source_export_unavailable',
	path: 'remap'
});
assert.throws(
	() =>
		S.conversionSource(
			withImport((d) => {
				d.physical.base = 'ansi';
				d.remap = { KeyA: 'KeyB' };
			})
		),
	{ path: 'physical.base, remap' }
);
assert.throws(() => S.conversionSource(withImport((d) => (d.version = 2))), {
	code: 'source_version'
});

// ================================
// ======= 2/ Capabilities =======
// ================================

const UNAVAILABLE = [
	['linux', 'xkb', 'tooling_export_required'],
	['windows', 'klc', 'tooling_export_required'],
	['driver_macos', 'emulation', 'exporter_not_implemented'],
	['driver_linux', 'emulation', 'exporter_not_implemented'],
	['driver_windows', 'emulation', 'exporter_not_implemented'],
	['web', 'emulation', 'exporter_not_implemented']
].map(([target, artifact, reason]) => ({
	target,
	status: 'unavailable',
	artifact,
	reason,
	blockers: [reason]
}));
assert.deepEqual(S.capabilities(imported()), [
	{
		target: 'macos',
		status: 'native',
		artifact: 'keylayout',
		reason: 'original_keylayout_preserved',
		blockers: []
	},
	...UNAVAILABLE
]);
assert.deepEqual(S.capabilities(withImport((d) => (d.layout.name = 'Other')))[0], {
	target: 'macos',
	status: 'unavailable',
	artifact: 'keylayout',
	reason: 'source_edits_not_compiled',
	blockers: ['layout.name']
});
assert.throws(() => S.capabilities({}), { code: 'source_invalid' });

// ================================
// ======= 3/ Codec ==============
// ================================

const codec = { parse: JSON.parse, stringify: JSON.stringify };
assert.deepEqual(S.read(JSON.stringify(MINIMAL), codec), MINIMAL);
assert.throws(() => S.read('{}', codec), { code: 'source_invalid' });
assert.equal(S.write(MINIMAL, codec), JSON.stringify(MINIMAL));
assert.throws(() => S.write({}, codec), { code: 'source_invalid' });

// =====================================
// ======= 4/ Shared constants ========
// =====================================

assert.equal(S.FORMAT, 'ergopti-layout');
assert.equal(S.VERSION, 1);
assert.equal(S.ISO_EXTRA_KEY, 'IntlBackslash');
assert.equal(S.ANSI_EXTRA_KEY, 'Backquote');
assert.deepEqual(S.KEYBOARDS, ['jis', 'abnt']);
assert.deepEqual(clone(S.TEXT_LEVELS), [
	{ id: 'base', required: [] },
	{ id: 'shift', required: ['shift'] },
	{ id: 'altgr', required: ['alt'] },
	{ id: 'shift_altgr', required: ['shift', 'alt'] }
]);
assert(Object.isFrozen(S.TEXT_LEVELS));
for (const level of S.TEXT_LEVELS)
	assert(Object.isFrozen(level) && Object.isFrozen(level.required));
assert.deepEqual(S.SHORTCUT_MODIFIERS, ['shift', 'control', 'alt', 'meta']);
assert(Object.isFrozen(S.SHORTCUT_MODIFIERS));
// Every combination that types no text, AltGr's Control+Alt left out.
assert.deepEqual(S.shortcutKeyCombinations(), [
	['control'],
	['shift', 'control'],
	['meta'],
	['shift', 'meta'],
	['control', 'meta'],
	['shift', 'control', 'meta'],
	['alt', 'meta'],
	['shift', 'alt', 'meta']
]);

console.log('[OK] editor mutation: source model, import, capabilities and constants');
