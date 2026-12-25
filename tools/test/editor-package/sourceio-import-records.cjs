// tools/test/editor-package/sourceio-import-records.cjs

/**
 * ==============================================================================
 * MODULE: Layout Editor Source I/O Tests, Records Added to an Import
 * DESCRIPTION:
 * Checks that both conversions of {editor}/src/common/layout_editor/source_io.js
 * keep every record saved beside an imported .keylayout, or say which one the
 * file's own replaced (import-added-records).
 *
 * FEATURES & RATIONALE:
 * 1. The fixture holds every field the format allows beside an import, checked
 *    against the format's own list, so a new record cannot be dropped unseen.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { loadEditorPackage } = require('../lib/layout-editor-package.cjs');
const { test, runChecks, clone } = require('../lib/editor-mutation-sourceio.cjs');
const { PLAIN, preserved, layer } = require('../lib/editor-mutation-sourceio-keylayouts.cjs');

const { IO } = loadEditorPackage();
const CONVERSIONS = ['convertImport', 'approximateImport'];

const NAV = { id: 'nav', required: ['nav'], optional: [], keys: { KeyA: { dead_key: 'mark' } } };
const MARK = { id: 'mark', terminator: '´', rules: [{ input: 'a', text: 'á' }] };
/** Every record the format accepts beside an import, none clashing with the file. */
const RECORDS = {
	modifiers: [{ id: 'nav', mode: 'held', keys: ['F13'] }],
	keys: { KeyA: { name: 'A' } },
	remap: { KeyB: 'KeyC' },
	shortcuts: [
		{ key: 'KeyA', modifiers: ['control'], send_key: 'KeyB', send_modifiers: ['control'] }
	],
	tap_holds: [{ key: 'Space', tap: { text: ' ' }, hold_layer: 'nav', threshold_ms: 200 }],
	windows: { flags: ['altgr'] },
	magic: [{ id: 'star', rules: [{ after: 'a', types: 'b' }] }]
};
const LAYOUT = { id: 'fixture', name: 'Renamed', author: 'Someone', description: 'Mine' };
const EXPORTS = {
	macos: { format: 'iso', version: '2.0' },
	windows: { dll_name: 'kbdmine' },
	linux: { name: 'mine' }
};

/** The plain import with those records added; the parts replace some of them. */
function edited(parts = {}) {
	const doc = Object.assign(
		preserved(PLAIN),
		clone({ ...RECORDS, layout: LAYOUT, exports: EXPORTS, layers: [NAV], dead_keys: [MARK] }),
		parts
	);
	doc.physical.ansi_extra_key = 'Backslash';
	assert.deepEqual(clone(IO.check(doc)), { ok: true }, 'the format accepts the import');
	return doc;
}

for (const conversion of CONVERSIONS) {
	const sample = IO[conversion](preserved(PLAIN));

	test(`${conversion} keeps every record added beside the file`, () => {
		const doc = edited();
		const before = clone(doc);
		const { doc: converted, lost } = IO[conversion](doc);
		assert.deepEqual(lost, sample.lost, 'nothing more is lost than from the bare file');
		for (const [field, record] of Object.entries(RECORDS))
			assert.deepEqual(clone(converted[field]), record, field);
		assert.deepEqual(clone(converted.layout), LAYOUT);
		assert.deepEqual(clone(converted.physical), { base: 'iso', ansi_extra_key: 'Backslash' });
		assert.deepEqual(clone(converted.layers), [...clone(sample.doc.layers), NAV]);
		assert.deepEqual(clone(converted.dead_keys), [MARK]);
		const macos = { ...(sample.doc.exports || {}).macos, ...EXPORTS.macos };
		assert.deepEqual(clone(converted.exports), { ...EXPORTS, macos });
		// Every field of the import is accounted for, but the XML itself.
		const gone = Object.keys(doc).filter((field) => !(field in converted));
		assert.deepEqual(gone, ['imported_keylayout']);
		converted.modifiers[0].keys.push('F14');
		converted.physical.ansi_extra_key = 'Quote';
		assert.deepEqual(clone(doc), before, 'the import itself is not changed');
	});

	test(`${conversion} reports an added layer or dead key the file replaces`, () => {
		const base = { id: 'base', required: [], optional: [], keys: { KeyA: { text: 'z' } } };
		const { doc, lost } = IO[conversion](edited({ layers: [base, clone(NAV)] }));
		assert.deepEqual(lost, [...sample.lost, 'keylayout_added_records']);
		assert.deepEqual(layer(doc, 'base').keys.KeyA, { text: 'a' }, 'the file owns its layer');
		assert.deepEqual(layer(doc, 'nav'), NAV, 'the other one is kept');
	});

	test(`${conversion} keeps exports that name no macOS setting`, () => {
		const { doc } = IO[conversion](edited({ exports: { linux: { name: 'mine' } } }));
		const expected = { ...sample.doc.exports, linux: { name: 'mine' } };
		assert.deepEqual(clone(doc.exports), clone(expected));
	});
}

test('a dead key the file already names is reported too', () => {
	const parts = {
		levels: [['', { 11: { action: 'dead_circ' } }]],
		actions: { dead_circ: { none: { next: 'circ' } } },
		terminators: { circ: '^' }
	};
	for (const conversion of CONVERSIONS) {
		const [{ id }] = IO[conversion](preserved(parts)).doc.dead_keys;
		const doc = preserved(parts);
		doc.dead_keys = [{ id, terminator: 'x', rules: [] }];
		const converted = IO[conversion](doc);
		assert.equal(converted.lost.at(-1), 'keylayout_added_records', conversion);
		assert.deepEqual(
			converted.doc.dead_keys.map((entry) => entry.terminator),
			['^'],
			conversion
		);
	}
});

runChecks('records added to an import');
