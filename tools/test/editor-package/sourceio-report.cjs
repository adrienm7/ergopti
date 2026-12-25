// tools/test/editor-package/sourceio-report.cjs

/**
 * ==============================================================================
 * MODULE: Layout Editor Source I/O Tests, Target Report
 * DESCRIPTION:
 * Checks what {editor}/src/common/layout_editor/source_io.js reports for each
 * target of a source: what is native, emulated, partial or unavailable.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { loadEditorPackage } = require('../lib/layout-editor-package.cjs');
const { test, runChecks, clone, withFields } = require('../lib/editor-mutation-sourceio.cjs');
const {
	Compiler,
	throwing,
	structured,
	preserved
} = require('../lib/editor-mutation-sourceio-exports.cjs');

const { IO } = loadEditorPackage();

// ================================
// ======= 1/ Target report =======
// ================================

const row = (rows, target) => clone(rows.find((entry) => entry.target === target));
const TARGETS = [
	'macos',
	'linux',
	'windows',
	'driver_macos',
	'driver_linux',
	'driver_windows',
	'web'
];

test('a structured source reports its macOS bundle and its emulations', () => {
	const rows = IO.capabilities(structured());
	assert.deepEqual(
		rows.map((entry) => entry.target),
		TARGETS
	);
	const macos = row(rows, 'macos');
	assert.equal(macos.status, 'native');
	assert.equal(macos.artifact, 'bundle');
	assert.deepEqual(macos.omitted, []);
	assert.deepEqual(
		macos.variants.map((variant) => variant.variant),
		['iso', 'ansi']
	);
	for (const target of ['driver_macos', 'driver_linux'])
		assert.deepEqual(row(rows, target), {
			target,
			status: 'emulated',
			artifact: 'emulation',
			reason: 'compiled_keylayout_installed_by_composer_host',
			blockers: [],
			omitted: []
		});
	for (const target of ['linux', 'windows'])
		assert.equal(row(rows, target).reason, 'tooling_export_required', target);
});

test('what no target of the source holds makes its rows partial', () => {
	const doc = structured();
	doc.windows = { flags: ['altgr'] };
	const omitted = [{ path: 'windows', reason: 'windows_only_flags' }];
	const rows = IO.capabilities(doc);
	for (const target of ['macos', 'driver_macos', 'driver_linux']) {
		assert.equal(row(rows, target).status, 'partial', target);
		assert.deepEqual(row(rows, target).omitted, omitted, target);
	}
});

test('each driver’s row compiles for that driver’s system', () => {
	const asked = [];
	const real = Compiler.targetKeylayout;
	return withFields(
		Compiler,
		{
			targetKeylayout: (doc, tables, platform) => {
				asked.push(platform);
				return real(doc, tables, platform);
			}
		},
		() => {
			IO.capabilities(structured());
			assert.deepEqual(asked, ['macos', 'linux']);
		}
	);
});

test('a preserved import keeps the format owner’s report', () => {
	const rows = IO.capabilities(preserved());
	assert.deepEqual(row(rows, 'macos'), {
		target: 'macos',
		status: 'native',
		artifact: 'keylayout',
		reason: 'original_keylayout_preserved',
		blockers: []
	});
	assert.equal(row(rows, 'driver_macos').status, 'unavailable');
});

test('a target the compiler refuses is unavailable, with the refusal', async () => {
	const sameNames = structured();
	sameNames.exports.macos = { format: 'bundle', internal_name: 'a', ansi_internal_name: 'a' };
	const rows = IO.capabilities(sameNames);
	assert.deepEqual(row(rows, 'macos'), {
		target: 'macos',
		status: 'unavailable',
		artifact: 'bundle',
		reason: 'source_duplicate',
		blockers: ['exports.macos.ansi_internal_name']
	});
	assert.equal(row(rows, 'driver_macos').status, 'emulated', 'the other rows stand');

	const reported = (error) =>
		withFields(Compiler, { exportMacos: throwing(error), targetKeylayout: throwing(error) }, () =>
			IO.capabilities(structured())
		);
	const coded = await reported(
		Object.assign(new Error('refused'), { code: 'source_import_modifier', path: 'layers[2]' })
	);
	const unavailable = (target, artifact, reason, blocker) => ({
		target,
		status: 'unavailable',
		artifact,
		reason,
		blockers: [blocker]
	});
	assert.deepEqual(
		coded.map((entry) => entry.target),
		TARGETS
	);
	for (const [target, artifact] of [
		['macos', 'bundle'],
		['driver_macos', 'emulation'],
		['driver_linux', 'emulation']
	])
		assert.deepEqual(
			row(coded, target),
			unavailable(target, artifact, 'source_import_modifier', 'layers[2]')
		);
	// A failure with no code is still said, by its message.
	for (const [error, blocker] of [
		[new RangeError('too deep'), 'too deep'],
		[null, 'null'],
		[Object.assign(new Error('odd'), { code: 7, path: 7 }), 'odd']
	])
		assert.deepEqual(
			row(await reported(error), 'macos'),
			unavailable('macos', 'bundle', 'compile_refused', blocker)
		);
});

runChecks('target report');
