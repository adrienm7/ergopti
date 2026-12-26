// tools/test/editor-package/sourceio-driver-report.cjs

/**
 * ==============================================================================
 * MODULE: Layout Editor Source I/O Tests, Driver Rows
 * DESCRIPTION:
 * Checks that the driver rows of {editor}/src/common/layout_editor/source_io.js
 * list only what neither the compiled .keylayout nor the emulation table
 * carries, as the repository tool's report does (driver-rows-emulated).
 *
 * FEATURES & RATIONALE:
 * 1. The page and the tool are compared on every source of the shared corpus
 *    and on small ones, one per kind of record, so neither can drift.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const { shared } = require('../../lib/paths.cjs');
const { targetReport } = require('../../lib/layouts/layout-source-report.cjs');
const { loadEditorPackage } = require('../lib/layout-editor-package.cjs');
const { test, runChecks, clone, structured } = require('../lib/editor-mutation-sourceio.cjs');

const { IO } = loadEditorPackage();
const DRIVERS = ['driver_macos', 'driver_linux'];

/** The status and omissions of one driver row. */
function verdict(rows, target) {
	const { status, omitted } = clone(rows.find((row) => row.target === target));
	return { status, omitted };
}

/** The verdict both reports give, which must be one. */
function agreed(doc, target) {
	const page = verdict(IO.capabilities(doc), target);
	assert.deepEqual(page, verdict(targetReport(clone(doc)), target), `${target}: the tool agrees`);
	return page;
}

/** An editable source with some records added. */
const withRecords = (records) => Object.assign(structured(), records);
const custom = (keys) => ({ id: 'nav', mode: 'held', keys });
const layer = (required, keys) => ({ id: 'extra', required, optional: [], keys });

/** Sources the drivers perform whole, by the record no .keylayout holds. */
const EMULATED = {
	shortcut: withRecords({
		shortcuts: [
			{ key: 'KeyA', modifiers: ['control'], send_key: 'KeyB', send_modifiers: ['control'] }
		]
	}),
	tap_hold: withRecords({
		tap_holds: [{ key: 'Space', tap: { text: ' ' }, hold_modifier: 'shift', threshold_ms: 200 }]
	}),
	remap: withRecords({ remap: { Escape: 'Tab' } }),
	custom_layer: withRecords({
		modifiers: [custom(['AltRight'])],
		layers: [...structured().layers, layer(['nav'], { KeyA: { text: 'n' } })]
	})
};

for (const [name, doc] of Object.entries(EMULATED))
	test(`a source with a ${name} is emulated whole`, () => {
		assert.deepEqual(clone(IO.check(doc)), { ok: true });
		for (const target of DRIVERS)
			assert.deepEqual(agreed(doc, target), { status: 'emulated', omitted: [] }, target);
	});

test('what the emulation cannot perform is listed once, with its own reason', () => {
	const doc = withRecords({ remap: { Pause: 'KeyA' } });
	const partial = (path, reason) => ({ status: 'partial', omitted: [{ path, reason }] });
	for (const target of DRIVERS)
		assert.deepEqual(agreed(doc, target), partial('remap.Pause', 'physical_key_not_emulated'));
	// macOS selects a sided layer natively; the Linux file and table both cannot.
	const sided = withRecords({
		layers: [...structured().layers, layer(['shift_left'], { KeyA: { text: 's' } })]
	});
	assert.deepEqual(agreed(sided, 'driver_macos'), { status: 'emulated', omitted: [] });
	assert.deepEqual(
		agreed(sided, 'driver_linux'),
		partial('layers.extra', 'sided_modifier_not_emulated')
	);
	const kana = withRecords({
		layers: [
			...structured().layers,
			{ ...layer(['alt'], { KeyA: { text: 'o' } }), id: 'option' },
			layer(['kana'], { KeyA: { text: 'k' } })
		]
	});
	for (const target of DRIVERS)
		assert.deepEqual(agreed(kana, target), partial('layers.extra', 'kana_level_taken_by_alt'));
});

test('the page and the tool agree on every source of the corpus', () => {
	const corpus = shared('tests', 'corpus', 'layouts', 'source');
	const files = fs.readdirSync(corpus).filter((name) => name.endsWith('.toml'));
	assert.ok(files.length > 1, 'the corpus holds sources');
	for (const name of files) {
		const read = IO.parse(
			fs.readFileSync(shared('tests', 'corpus', 'layouts', 'source', name), 'utf8')
		);
		assert.ok(read.ok, name);
		if (IO.isPreserved(read.doc)) continue;
		for (const target of DRIVERS) agreed(read.doc, target);
	}
});

runChecks('driver rows');
