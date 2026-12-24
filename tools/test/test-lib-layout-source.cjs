// tools/test/test-lib-layout-source.cjs

/**
 * ==============================================================================
 * MODULE: Layout Source Exports Test
 * DESCRIPTION:
 * Runs the loader and the exports of a source on planted models: what each step reads,
 * what a refusal keeps, and what the report says of a target that cannot build.
 *
 * ROOT CAUSE ENCODED:
 * The report tells an author which files a layout gives. A refusal without its
 * reason, or a target announced before it compiled, promises a file that never comes.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const childProcess = require('node:child_process');
const fs = require('node:fs');
const path = require('node:path');
const repoPaths = require('../lib/repo-paths.cjs');
const { shared } = require('../lib/paths.cjs');

const planted = [];
const plant = (file, exports) => {
	const id = require.resolve(file);
	planted.push(id);
	require.cache[id] = { id, loaded: true, exports };
};
const fresh = (name) => {
	const id = require.resolve(`../lib/${name}.cjs`);
	planted.push(id);
	delete require.cache[id];
	return require(id);
};
const realSpawn = childProcess.spawnSync;
let spawn;
childProcess.spawnSync = (...args) => spawn(...args);
const json = (...parts) => JSON.parse(fs.readFileSync(shared('layouts', 'data', ...parts), 'utf8'));
const report = (target) => ({ target, status: 'available' });

try {
	// ============================
	// ======= 1/ The loader ======
	// ============================

	const FORMAT = repoPaths.abs('format', 'src', 'common', 'index.js');
	const { MODEL_SCRIPTS } = require(FORMAT);
	plant(FORMAT, { MODEL_SCRIPTS, createLayoutSource: (input) => input });
	const input = fresh('layout-source').loadLayoutSource();
	assert.deepEqual(
		input.scripts.map(({ filename }) => path.basename(filename)),
		[...MODEL_SCRIPTS]
	);
	for (const { filename, text } of [...input.scripts, input.codec])
		assert.equal(text, fs.readFileSync(filename, 'utf8'));
	assert.ok(!input.codec.filename.includes('node_modules'), 'the codec is the one the page ships');
	assert.deepEqual(input.tables, {
		macKeycodes: json('mac_keycodes.json'),
		physicalKeys: json('keycodes', 'physical_keys.json'),
		hidUsages: json('keycodes', 'hid_usages.json')
	});

	// ================================
	// ======= 2/ The Linux export ====
	// ================================

	class TargetExportError extends Error {
		constructor(message, details) {
			super(message);
			this.name = 'TargetExportError';
			this.details = details;
		}
	}
	const calls = [];
	const source = {
		target: (document, target) => {
			calls.push([target, document]);
			return document.target;
		},
		targetExport: {
			xkbRequest: (document, target, assets) => {
				if (document.refused) throw document.refused;
				return { input: { target, types: assets.types.length > 0 }, assets };
			},
			xkbFiles: (target, request, output) => {
				assert.deepEqual(Object.keys(request.assets).sort(), [
					'keycodes',
					'keysyms',
					'template',
					'types'
				]);
				assert.deepEqual(request.assets.keycodes, json('mac_keycodes.json'));
				assert.ok(Object.keys(request.assets.keysyms).length > 0);
				assert.match(request.assets.template, /xkb_symbols|key/);
				assert.match(request.assets.types, /type/);
				return { report: { ...output, gone: undefined }, files: [{ path: 'a/b', text: target }] };
			},
			klcMetadata: () => ({ dll_name: 'planted' }),
			klcExport: (document, target, canonical, tables) => {
				if (document.refused) throw document.refused;
				assert.deepEqual(tables, {
					keycodes: json('mac_keycodes.json'),
					physicalKeys: json('keycodes', 'physical_keys.json')
				});
				return { report: { canonical, gone: undefined }, klc: 'KBD é\n' };
			}
		}
	};
	plant('../lib/layout-source.cjs', { loadLayoutSource: () => source });
	const lua = (result) => {
		spawn = (command, args, options) => {
			calls.push([command, args.at(-1), JSON.parse(options.input)]);
			assert.ok(
				fs.statSync(args[0]).isFile() && args[1] === shared(),
				'the adapter and its shared tree'
			);
			return { status: 0, stdout: '', stderr: '', ...result };
		};
	};
	const xkb = fresh('layout-source-xkb');
	lua({ stdout: '{"ok":true}' });
	const exported = xkb.exportXkb({ target: 'T' });
	assert.deepEqual(exported, { report: { ok: true }, files: new Map([['a/b', 'T']]) });
	assert.deepEqual(calls, [
		['linux', { target: 'T' }],
		['lua', 'xkb', { target: 'T', types: true }]
	]);
	for (const [result, said] of [
		[{ error: new Error('no lua') }, /^xkb_runtime: no lua$/],
		[{ status: 1, stderr: ' broken\n' }, /^xkb_runtime: broken$/]
	]) {
		lua(result);
		assert.throws(
			() => xkb.exportXkb({ target: 'T' }),
			(error) => said.test(error.message)
		);
	}
	const details = { key: 'KeyA', gone: undefined };
	for (const [refused, expected] of [
		[
			new TargetExportError('no', details),
			{ name: 'Error', message: 'no', details: { key: 'KeyA' } }
		],
		[new TargetExportError('bare'), { name: 'Error', message: 'bare' }]
	])
		assert.throws(
			() => xkb.exportXkb({ target: 'T', refused }),
			(error) => {
				assert.deepEqual({ name: error.name, message: error.message, ...error }, expected);
				return true;
			}
		);
	const foreign = new RangeError('bug');
	assert.throws(
		() =>
			xkb.admitted(() => {
				throw foreign;
			}),
		(error) => error === foreign
	);
	assert.throws(
		() =>
			xkb.admitted(() => {
				throw null;
			}),
		(error) => error === null
	);
	assert.equal(
		xkb.admitted(() => 5),
		5
	);

	// ==================================
	// ======= 3/ The Windows export ====
	// ==================================

	const klc = fresh('layout-source-klc');
	calls.length = 0;
	const structured = klc.exportKlc({ target: { canonical: { a: 1 } } });
	assert.deepEqual(structured.report, { canonical: { a: 1 } });
	assert.deepEqual([...structured.files.keys()], ['planted.klc', 'export.json']);
	const bytes = Buffer.from(structured.files.get('planted.klc'));
	assert.ok(bytes.includes(Buffer.from('KBD', 'utf16le')), 'MSKLC reads UTF-16');
	assert.equal(structured.files.get('export.json'), '{\n  "canonical": {\n    "a": 1\n  }\n}\n');
	assert.deepEqual(
		calls.map(([name]) => name),
		['windows'],
		'a structured source needs no Lua'
	);
	lua({ stdout: '{"ok":true,"canonical":{"b":2}}' });
	assert.deepEqual(klc.exportKlc({ target: { text: '<xml>' } }).report, { canonical: { b: 2 } });
	assert.deepEqual(calls.at(-1), ['lua', 'read', { xml: '<xml>' }]);
	lua({ stdout: '{"ok":false,"reason":"not a layout"}' });
	assert.throws(() => klc.exportKlc({ target: { text: 'x' } }), /^Error: not a layout$/);
	lua({ status: 2, stderr: 'gone' });
	assert.throws(() => klc.exportKlc({ target: { text: 'x' } }), /klc_runtime: gone/);

	// ============================
	// ======= 4/ The report ======
	// ============================

	const TARGETS = ['macos', 'linux', 'windows', 'driver_macos', 'driver_linux', 'web'];
	let answers;
	plant('../lib/layout-source.cjs', {
		loadLayoutSource: () => ({
			capabilities: () => TARGETS.map((target) => ({ target, status: 'pure' })),
			exportMacos: (document, options, icons) => answers.macos(document, options, icons),
			targetKeylayout: (document, target) => answers.keylayout(document, target),
			compileEmulation: (document, options) => answers.emulation(document, options)
		})
	});
	plant('../lib/layout-source-xkb.cjs', { exportXkb: (document) => answers.linux(document) });
	plant('../lib/layout-source-klc.cjs', { exportKlc: (document) => answers.windows(document) });
	const { targetReport } = fresh('layout-source-report');
	const omission = (reason) => ({ reason });
	const good = {
		macos: (_document, options, icons) => ({ report: { ...report('macos'), options, icons } }),
		linux: () => ({ report: report('linux') }),
		windows: () => ({ report: report('windows') }),
		keylayout: (_document, target) => {
			assert.equal(target, 'macos');
			return { omitted: [omission('action_not_in_keylayout'), omission('lost')] };
		},
		emulation: (_document, { platform }) => ({ not_emulated: [omission(`not on ${platform}`)] })
	};
	const of = (change, document = {}) => {
		answers = { ...good, ...change };
		const reports = targetReport(document, 'icons');
		assert.deepEqual(
			reports.map(({ target }) => target),
			TARGETS
		);
		return Object.fromEntries(reports.map((entry) => [entry.target, entry]));
	};
	const all = of({});
	assert.deepEqual(all.macos, { ...report('macos'), options: undefined, icons: 'icons' });
	assert.deepEqual([all.linux, all.windows], [report('linux'), report('windows')]);
	assert.deepEqual(all.web, { target: 'web', status: 'pure' });
	for (const platform of ['macos', 'linux'])
		assert.deepEqual(all[`driver_${platform}`], {
			target: `driver_${platform}`,
			status: 'partial',
			artifact: 'emulation',
			reason: 'compiled_keylayout_and_emulation_table_by_composer_host',
			blockers: [],
			omitted: [omission('lost'), omission(`not on ${platform}`)]
		});
	const emulated = [
		'custom_modifier_not_in_keylayout',
		'modifier_not_in_keylayout',
		'shortcut_output_not_in_keylayout',
		'shortcut_key_types_nothing_in_keylayout',
		'shortcut_level_types_text_in_keylayout',
		'tap_hold_not_in_keylayout',
		'system_or_modifier_key_remap',
		'key_chord_not_in_keylayout',
		'action_not_in_keylayout',
		'context_key_not_in_keylayout'
	];
	const complete = of({
		keylayout: () => ({ omitted: emulated.map(omission) }),
		emulation: () => ({ not_emulated: [] })
	});
	assert.deepEqual([complete.driver_macos.status, complete.driver_macos.omitted], ['emulated', []]);

	const imported = of(
		{
			emulation: () => assert.fail('an import has no emulation'),
			macos: () => assert.fail('an import keeps its own file')
		},
		{ imported_keylayout: '<xml>' }
	);
	assert.deepEqual(imported.macos, { target: 'macos', status: 'pure' });
	assert.deepEqual(imported.driver_linux.omitted, [omission('lost')]);

	const fail = (error) => () => {
		throw error;
	};
	for (const [target, artifact] of [
		['macos', 'bundle'],
		['linux', 'xkb'],
		['windows', 'klc']
	]) {
		const unavailable = { target, status: 'unavailable', artifact, reason: 'no', blockers: ['no'] };
		const failed = of({ [target]: fail(new Error('no')) });
		assert.deepEqual(failed[target], unavailable);
		assert.equal(failed.driver_linux.status, 'partial', 'the other targets are still tried');
		assert.deepEqual(
			of({ [target]: fail(Object.assign(new Error('no'), { details: [1] })) })[target],
			{
				...unavailable,
				details: [1]
			}
		);
	}
	assert.deepEqual(of({ keylayout: fail(new Error('no file')) }).driver_macos, {
		target: 'driver_macos',
		status: 'unavailable',
		artifact: 'emulation',
		reason: 'no file',
		blockers: ['no file']
	});
} finally {
	childProcess.spawnSync = realSpawn;
	for (const id of planted) delete require.cache[id];
}
console.log('[OK] layout source exports: each target compiles, or gives its reason.');
