// tools/test/test-layout-editor-model.cjs

/**
 * ==============================================================================
 * MODULE: Unified Layout Editor Model Tests
 * DESCRIPTION:
 * Runs the editor's pure scripts in a vm context, in the order the page loads
 * them (the vendored TOML codec included), and checks the source I/O module
 * and the editing model: round trips, refusals, .keylayout preservation and
 * projection, the navigation layer conversion, dead-key typing and history,
 * and a layout's own repeat and magic keys: placed by the key panel, their
 * tables created with the first key and removed with the last, kept through
 * a swap, and a Kawalyzer « Clever Keys » table saved and read back.
 * ==============================================================================
 */

'use strict';

const { kbdDll, kbdSource } = require('../lib/layouts/generator.cjs');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');
const repoPaths = require('#paths');
const { shared } = require('../lib/paths.cjs');
const { pythonExecutable } = require('../lib/host/python.cjs');

const ROOT = path.resolve(__dirname, '..', '..');
const UI = shared('ui');
const PAGE_SCRIPTS = [
	'layer_editor/_generated/layer_data.js',
	'layout_composer/_generated/composer_data.js',
	'layer_editor/layer_model.js',
	'layout_composer/composer_model.js',
	'layout_composer/reference_layouts.js',
	'layout_composer/source_model.js',
	'layout_composer/source_compiler.js',
	'layout_composer/source_emulation.js',
	'layout_editor/_generated/key_tables.js',
	'layout_editor/zip_writer.js',
	'layout_editor/workspace.js',
	'layout_editor/toml_prelude.js',
	'vendor/smol-toml.js',
	'layout_composer/target_compiler.js',
	'layout_editor/_generated/kbd_dll_writer.js',
	'layout_editor/_generated/kbd_setup_stub.js',
	'layout_editor/source_io.js',
	'edit_history.js',
	'layout_editor/editor_model.js',
	'layout_editor/start_lists.js'
];

/** The scripts index.html loads, in its order, with the same global names. */
function loadEditor() {
	const html = fs.readFileSync(path.join(UI, 'layout_editor', 'index.html'), 'utf8');
	const loaded = [...html.matchAll(/<script src="([^"]+)"/g)]
		// index.html names its scripts by URL: compare them with '/' on every OS.
		.map((m) =>
			path
				.relative(UI, path.resolve(path.join(UI, 'layout_editor'), m[1]))
				.split(path.sep)
				.join('/')
		)
		.filter((file) => PAGE_SCRIPTS.includes(file));
	assert.deepEqual(loaded, PAGE_SCRIPTS, 'index.html loads the model scripts in this order');
	// The globals a page has that the scripts use.
	const context = vm.createContext({
		TextEncoder,
		TextDecoder,
		Blob,
		Response,
		DecompressionStream,
		atob
	});
	for (const file of PAGE_SCRIPTS) {
		// A top-level const is not a property of the context; the page reads these as globals.
		const source = fs
			.readFileSync(path.join(UI, file), 'utf8')
			.replace(
				/^const (LAYOUT_COMPOSER_DATA|LAYER_EDITOR_DATA|LAYOUT_SOURCE_TABLES) =/m,
				'var $1 ='
			);
		vm.runInContext(source, context, { filename: file });
	}
	return vm.runInContext(
		'({ IO: LayoutSourceIO, M: LayoutEditorModel, Start: LayoutEditorStart, Zip: LayoutZipWriter, W: LayoutEditorWorkspace, LayerModel, LayoutComposer, DATA: LAYER_EDITOR_DATA, COMPOSER: LAYOUT_COMPOSER_DATA, STUB: LayoutKbdSetupStub })',
		context
	);
}

const { IO, M, Start, Zip, W, LayerModel, LayoutComposer, DATA, COMPOSER, STUB } = loadEditor();
const plain = (value) => JSON.parse(JSON.stringify(value));
const registry = (id) =>
	fs.readFileSync(
		path.join(ROOT, 'packages', 'layout', 'layouts', 'catalog', 'common', id, `${id}.keylayout`),
		'utf8'
	);
const tests = [];
const test = (name, fn) => tests.push([name, fn]);
const refuses = (fn, code) =>
	assert.throws(fn, (error) => error.code === code, `expected the refusal ${code}`);

test('the vendored codec is the locked smol-toml release, byte for byte', () => {
	const manifest = JSON.parse(
		fs.readFileSync(path.join(UI, 'vendor', 'vendor-manifest.json'), 'utf8')
	);
	const asset = manifest.assets.find((entry) => entry.file === 'smol-toml.js');
	const lock = JSON.parse(fs.readFileSync(path.join(ROOT, 'package-lock.json'), 'utf8'));
	assert.equal(lock.packages['node_modules/smol-toml'].version, asset.version);
	const installed = path.join(ROOT, 'node_modules', 'smol-toml', 'dist', 'index.cjs');
	if (fs.existsSync(installed))
		assert.ok(
			fs.readFileSync(installed).equals(fs.readFileSync(path.join(UI, 'vendor', 'smol-toml.js')))
		);
});

test('a new source saves and reads back unchanged', () => {
	let doc = IO.create('my_layout', 'Mine');
	doc = M.setMapping(doc, 'base', 'KeyA', { text: 'ffi🦆' }, null);
	doc = M.setLayout(doc, { description: 'Test', author: 'Someone' });
	const text = IO.serialize(doc);
	const read = IO.parse(text);
	assert.equal(read.ok, true);
	assert.deepEqual(plain(read.doc), plain(doc));
	assert.equal(IO.serialize(read.doc), text);
});

test('an unreadable or foreign document is refused with a stable code', () => {
	assert.deepEqual(plain(IO.parse('format = ')).error.code, 'toml_syntax');
	const foreign = IO.parse(
		'format = "other"\nversion = 1\n[layout]\nid = "a"\nname = "A"\n[physical]\nbase = "iso"\n'
	);
	assert.equal(foreign.error.code, 'source_format');
	const typo = IO.parse(
		IO.serialize(IO.create('a', 'A')).replace('[layout]', '[layout]\nnmae = "x"')
	);
	assert.equal(typo.error.code, 'source_unknown_field');
});

test('platform overrides win on their OS only and vanish when cleared', () => {
	let doc = IO.create('a', 'A');
	doc = M.setMapping(doc, 'base', 'KeyQ', { text: 'q' }, null);
	doc = M.setMapping(doc, 'base', 'KeyQ', { action: 'arrow_left' }, 'macos');
	assert.deepEqual(plain(M.mappingAt(doc, 'base', 'KeyQ', 'macos')), {
		mapping: { action: 'arrow_left' },
		scope: 'macos'
	});
	assert.equal(M.mappingAt(doc, 'base', 'KeyQ', 'linux').scope, 'all');
	doc = M.setMapping(doc, 'base', 'KeyQ', null, 'macos');
	assert.equal(Object.prototype.hasOwnProperty.call(doc.layers[0], 'platform_keys'), false);
	refuses(() => M.setMapping(doc, 'base', 'KeyQ', { text: 'x' }, 'beos'), 'platform_unknown');
});

test("a key's shortcut_key keeps its other properties, round-trips and clears", () => {
	let doc = IO.create('a', 'A');
	doc = M.setKeyProperties(doc, 'KeyW', { name: 'E acute' });
	doc = M.setShortcutKey(doc, 'KeyW', 'KeyC');
	assert.deepEqual(plain(doc.keys.KeyW), { name: 'E acute', shortcut_key: 'KeyC' });
	assert.deepEqual(plain(IO.parse(IO.serialize(doc)).doc.keys.KeyW), plain(doc.keys.KeyW));
	refuses(() => M.setShortcutKey(doc, 'KeyW', 'KeyW'), 'source_shortcut_key_self');
	doc = M.setShortcutKey(doc, 'KeyW', null);
	assert.deepEqual(plain(doc.keys.KeyW), { name: 'E acute' });
	doc = M.setKeyProperties(doc, 'KeyW', null);
	assert.equal(Object.prototype.hasOwnProperty.call(doc, 'keys'), false);
});

test('an invalid edit is refused and leaves the document as it was', () => {
	const doc = IO.create('a', 'A');
	const before = JSON.stringify(doc);
	refuses(
		() => M.setMapping(doc, 'base', 'KeyA', { dead_key: 'missing' }, null),
		'source_reference'
	);
	refuses(
		() => M.setMapping(doc, 'base', 'KeyA', { text: 'a', action: 'x' }, null),
		'source_invalid'
	);
	assert.equal(JSON.stringify(doc), before);
});

test('modifiers, layers and dead keys still in use cannot be removed', () => {
	let doc = IO.create('a', 'A');
	doc = M.setModifier(doc, 'roya', 'locked', ['ScrollLock']);
	doc = M.addLayer(doc, 'roya', ['roya'], ['shift']);
	refuses(() => M.removeModifier(doc, 'roya'), 'modifier_in_use');
	refuses(() => M.removeLayer(doc, 'base'), 'layer_base_required');
	doc = M.setTapHold(doc, {
		key: 'CapsLock',
		tap: { key: 'Escape' },
		hold_layer: 'roya',
		threshold_ms: 180
	});
	refuses(() => M.removeLayer(doc, 'roya'), 'layer_in_use');
	doc = M.removeTapHold(doc, 'CapsLock');
	doc = M.removeLayer(doc, 'roya');
	doc = M.removeModifier(doc, 'roya');
	assert.equal(doc.modifiers, undefined);
	doc = M.setDeadKey(doc, 'circ', 'Circumflex', '^');
	doc = M.setMapping(doc, 'base', 'BracketLeft', { dead_key: 'circ' }, null);
	refuses(() => M.removeDeadKey(doc, 'circ'), 'dead_key_in_use');
	refuses(() => M.setModifier(doc, 'shift', 'held', ['Fn']), 'source_duplicate');
});

test('a repeat or magic key is placed, its table outlives its keys and saves', () => {
	let doc = IO.create('a', 'A');
	doc = M.setMapping(doc, 'base', 'IntlBackslash', { repeat: 2 }, null);
	refuses(() => M.setMapping(doc, 'base', 'KeyQ', { repeat: 3 }, null), 'source_invalid');
	// A key naming a table the layout lacks creates it empty, with the empty fallback.
	doc = M.setMapping(doc, 'base', 'KeyL', { magic: 'sfb' }, null);
	assert.deepEqual(plain(doc.magic), [{ id: 'sfb', fallback: '', rules: [] }]);
	doc = M.setMagicRule(doc, 'sfb', 'e', 'd');
	doc = M.setMagicRule(doc, 'sfb', 'ce', 's');
	doc = M.setMagicFallback(doc, 'sfb', 'x');
	refuses(() => M.setMagicRule(doc, 'sfb', 'abc', 'd'), 'source_magic_context');
	refuses(() => M.setMagicRule(doc, 'sfb', 'e', 'x'.repeat(257)), 'source_magic_types');
	refuses(() => M.setMagicRule(doc, 'sfb', 'e', ''), 'source_invalid');
	// A rule types a text.
	doc = M.setMagicRule(doc, 'sfb', 'ti', 'ons');
	assert.equal(doc.magic[0].rules.find((rule) => rule.after === 'ti').types, 'ons');
	doc = M.setMagicRule(doc, 'sfb', 'ti', null);
	refuses(() => M.setMagicRule(doc, 'other', 'e', 'd'), 'magic_unknown');
	// A second key on the same table, then a swap with a key of another table:
	// both tables keep their rules.
	doc = M.setMapping(doc, 'base', 'KeyK', { magic: 'sfb' }, null);
	doc = M.setMapping(doc, 'base', 'KeyJ', { magic: 'second' }, null);
	doc = M.setMagicRule(doc, 'second', 'a', 'b');
	doc = M.transferMapping(doc, 'base', 'KeyK', 'KeyJ', null, false);
	assert.deepEqual(
		plain(doc.magic).map((entry) => [entry.id, entry.rules.length]),
		[
			['sfb', 2],
			['second', 1]
		]
	);
	doc = M.transferMapping(doc, 'base', 'KeyL', 'KeyK', null, false);
	assert.equal(doc.magic.find((entry) => entry.id === 'sfb').rules.length, 2);
	// Saved and read back through the source format, as the page saves it.
	const text = IO.serialize(doc);
	assert.deepEqual(plain(IO.parse(text).doc), plain(doc));
	// The swaps left KeyL on « second », KeyK and KeyJ on « sfb ». Clearing
	// every key of a table leaves the table, with its rules (maintainer, 2026-11-26).
	doc = M.setMapping(doc, 'base', 'KeyK', null, null);
	doc = M.setMapping(doc, 'base', 'KeyL', { text: 'l' }, null);
	doc = M.setMapping(doc, 'base', 'KeyJ', null, null);
	assert.deepEqual(
		plain(doc.magic).map((entry) => [entry.id, entry.rules.length]),
		[
			['sfb', 2],
			['second', 1]
		],
		'a table no key names is kept'
	);
	assert.deepEqual(plain(IO.parse(IO.serialize(doc)).doc), plain(doc), 'and saves with them');
	// Tables are added and removed on their own; a table a key names stays.
	doc = M.addMagicTable(doc, 'spare');
	refuses(() => M.addMagicTable(doc, 'spare'), 'magic_exists');
	doc = M.setMagicRule(doc, 'spare', 'a', 'bc');
	doc = M.setMapping(doc, 'base', 'KeyJ', { magic: 'spare' }, null);
	refuses(() => M.removeMagicTable(doc, 'spare'), 'magic_in_use');
	refuses(() => M.removeMagicTable(doc, 'none'), 'magic_unknown');
	doc = M.setMapping(doc, 'base', 'KeyJ', null, null);
	for (const id of ['spare', 'second', 'sfb']) doc = M.removeMagicTable(doc, id);
	assert.equal(doc.magic, undefined, 'the last table removed leaves no field');
});

test('a Kawalyzer « Clever Keys » file fills a magic table that saves and reads back', () => {
	// The Studio's reader of other formats (layout_formats.js), pure, in its own context.
	const formats = vm.createContext({});
	vm.runInContext(
		fs.readFileSync(path.join(UI, 'layout_analysis', 'layout_formats.js'), 'utf8'),
		formats
	);
	const F = vm.runInContext('LAYOUT_FORMATS', formats);
	const read = F.fromKawalyzerRules(
		fs.readFileSync(
			path.join(ROOT, 'tools', 'test', 'fixtures', 'layout-formats', 'kawalyzer-clever-keys.json'),
			'utf8'
		)
	);
	let doc = M.setMapping(IO.create('a', 'A'), 'base', 'Quote', { magic: 'clever' }, null);
	doc = M.setMagicRules(doc, 'clever', read.rules);
	doc = M.setMagicFallback(doc, 'clever', read.fallback);
	const back = IO.parse(IO.serialize(doc));
	assert.equal(back.ok, true);
	assert.deepEqual(plain(back.doc.magic), [
		{
			id: 'clever',
			fallback: 'à',
			rules: [
				{ after: 'é', types: 'e' },
				{ after: 's', types: 'c' },
				{ after: 'ea', types: 'u' },
				{ after: 'm', types: 'ent' },
				{ after: 'c', types: 'onstitutionnellement' }
			]
		}
	]);
	assert.deepEqual(plain(back.doc.layers[0].keys.Quote), { magic: 'clever' });
});

test('the most specific layer the held modifiers reach is chosen', () => {
	let doc = IO.create('a', 'A');
	doc = M.addLayer(doc, 'shift', ['shift'], []);
	doc = M.addLayer(doc, 'altgr', ['alt'], ['shift']);
	doc = M.addLayer(doc, 'shift_altgr', ['shift', 'alt'], []);
	assert.equal(M.layerFor(doc, []), 'base');
	assert.equal(M.layerFor(doc, ['shift']), 'shift');
	assert.equal(M.layerFor(doc, ['alt']), 'altgr');
	assert.equal(M.layerFor(doc, ['shift', 'alt']), 'shift_altgr');
	assert.equal(M.layerFor(doc, ['control']), null);
});

test('typing follows dead keys, chains, terminators and ligatures', () => {
	let doc = IO.create('a', 'A');
	doc = M.setDeadKey(doc, 'circ', '', '^');
	doc = M.setDeadKey(doc, 'tilde', '', '~');
	doc = M.setDeadRule(doc, 'circ', 'a', { text: 'â' });
	doc = M.setDeadRule(doc, 'circ', '~', { next: 'tilde' });
	doc = M.setDeadRule(doc, 'tilde', 'e', { text: 'ễ' });
	doc = M.setMapping(doc, 'base', 'BracketLeft', { dead_key: 'circ' }, null);
	doc = M.setMapping(doc, 'base', 'KeyA', { text: 'a' }, null);
	doc = M.setMapping(doc, 'base', 'KeyE', { text: 'e' }, null);
	doc = M.setMapping(doc, 'base', 'KeyX', { text: 'x' }, null);
	doc = M.setMapping(doc, 'base', 'KeyT', { text: '~' }, null);
	doc = M.setMapping(doc, 'base', 'KeyL', { text: 'ffl' }, null);
	const press = (...codes) => codes.map((code) => ({ code, held: [] }));
	assert.equal(M.simulate(doc, press('BracketLeft', 'KeyA'), null).text, 'â');
	assert.equal(M.simulate(doc, press('BracketLeft', 'KeyX'), null).text, '^x');
	assert.equal(M.simulate(doc, press('BracketLeft', 'KeyT', 'KeyE'), null).text, 'ễ');
	assert.equal(M.simulate(doc, press('BracketLeft', 'BracketLeft'), null).text, '^');
	assert.deepEqual(plain(M.simulate(doc, press('BracketLeft', 'KeyT'), null)), {
		text: '',
		pending: 'tilde'
	});
	assert.equal(M.simulate(doc, press('KeyL', 'KeyQ'), null).text, 'ffl');
});

test('history undoes and redoes whole snapshots', () => {
	const first = IO.create('a', 'A');
	const history = M.createHistory(first);
	const step = { key: 'edit_history.step.change_key', values: { key: 'A' } };
	const second = history.push(M.setMapping(first, 'base', 'KeyA', { text: 'a' }, null), step);
	assert.equal(history.canUndo(), true);
	assert.equal(history.undoLabel(), step, 'Undo names the step it takes back');
	assert.equal(history.undo(), first);
	assert.equal(history.redoLabel(), step, 'Redo names the step it replays');
	assert.equal(history.redo(), second);
	history.undo();
	history.push(M.setMapping(first, 'base', 'KeyB', { text: 'b' }, null), step);
	assert.equal(history.canRedo(), false, 'a new edit after an undo clears the redo steps');
	assert.throws(() => history.push(first), /locale key/, 'a step without a name is refused');
});

test('an imported .keylayout exports byte for byte until it is edited', () => {
	for (const id of ['ergopti', 'ergopti_plus', 'ergopti_ansi']) {
		const xml = registry(id);
		const convention = id.endsWith('_ansi') ? 'ansi' : 'iso';
		const doc = IO.importKeylayout(xml, id, convention);
		assert.equal(IO.exportKeylayout(IO.parse(IO.serialize(doc)).doc), xml);
		assert.equal(IO.capabilities(doc).find((row) => row.target === 'macos').status, 'native');
		refuses(() => M.setMapping(doc, 'base', 'KeyA', { text: 'z' }, null), 'source_preserved');
	}
});

/** The four character levels the composer reader sees, as held modifiers. */
const LEVELS = {
	base: [],
	shift: ['shift_left'],
	altgr: ['alt_left'],
	shift_altgr: ['shift_left', 'alt_left']
};

/** Every printable cell of the four levels types the same text in the converted source. */
function assertTypesLike(xml, doc, label) {
	const source = LayoutComposer.parseSource('x', xml, 'iso', COMPOSER);
	let checked = 0;
	for (const [layer, held] of Object.entries(LEVELS))
		for (const [code, cells] of Object.entries(source.cells)) {
			const cell = cells[layer];
			if (!cell || cell.text === undefined) continue;
			assert.equal(
				M.simulate(doc, [{ code, held }], null).text,
				cell.text,
				`${label} ${layer} ${code}`
			);
			checked++;
		}
	assert.ok(checked > 150, `${label}: only ${checked} cells compared`);
}

test('the exact conversion keeps the behaviour and compiles back to the same characters', () => {
	for (const id of ['ergopti', 'ergopti_plus']) {
		const xml = registry(id);
		const converted = IO.convertImport(IO.importKeylayout(xml, id, 'iso'));
		assert.deepEqual(plain(converted.lost), ['keylayout_original_xml']);
		assertTypesLike(xml, converted.doc, id);
		const compiled = IO.keylayoutFile(converted.doc, 'iso');
		assert.match(compiled.filename, /\.keylayout$/);
		const before = LayoutComposer.parseSource('a', xml, 'iso', COMPOSER).cells;
		const after = LayoutComposer.parseSource('b', compiled.text, 'iso', COMPOSER).cells;
		for (const layer of Object.keys(LEVELS))
			for (const code of Object.keys(before))
				assert.equal(
					(after[code][layer] || {}).text,
					(before[code][layer] || {}).text,
					`${id} compiled ${layer} ${code}`
				);
		assert.ok(IO.keylayoutFile(converted.doc, 'ansi').text.length > 0, 'the ANSI variant compiles');
		const report = IO.capabilities(converted.doc);
		assert.ok(['native', 'partial'].includes(report.find((row) => row.target === 'macos').status));
		for (const target of ['driver_macos', 'driver_linux'])
			assert.ok(
				['emulated', 'partial'].includes(report.find((row) => row.target === target).status),
				target
			);
		const payload = IO.installPayload(converted.doc, 'linux');
		assert.equal(IO.parse(payload.source).ok, true);
		assert.match(payload.keylayout, /<keyboard /);
		const emulation = JSON.parse(payload.emulation);
		assert.equal(emulation.platform, 'linux');
		assert.equal(emulation.layout, converted.doc.layout.id);
	}
	refuses(() => IO.convertImport(IO.create('a', 'A')), 'source_not_imported');
});

test('the repository tool writes the payload « Install and use » sends', () => {
	const os = require('node:os');
	const { spawnSync } = require('node:child_process');
	const file = repoPaths.abs('layouts.registry', 'ergopti', 'sources', 'ergopti.toml');
	const out = path.join(fs.mkdtempSync(path.join(os.tmpdir(), 'install-payload-')), 'payload.json');
	// The Linux E2E rows run the tool with no node_modules: any npm package it
	// loads is refused here, as it is missing there.
	const guard = path.join(path.dirname(out), 'no-packages.cjs');
	fs.writeFileSync(
		guard,
		[
			"const Module = require('node:module');",
			"const { isAbsolute } = require('node:path');",
			'const resolve = Module._resolveFilename;',
			'Module._resolveFilename = function (request, ...rest) {',
			// A path is a file, never a package; Windows starts an absolute one with its drive.
			'\tif (!/^[./]/.test(request) && !isAbsolute(request) && !Module.isBuiltin(request))',
			'\t\tthrow new Error(`npm package ${request} is not installed in the E2E rows`);',
			'\treturn resolve.call(this, request, ...rest);',
			'};',
			''
		].join('\n')
	);
	try {
		const run = spawnSync(
			process.execPath,
			[
				'--require',
				guard,
				path.join(ROOT, 'tools', 'layout-source.cjs'),
				'install-payload',
				file,
				'linux',
				out
			],
			{ encoding: 'utf8' }
		);
		assert.equal(run.status, 0, run.stderr);
		const page = plain(IO.installPayload(IO.parse(fs.readFileSync(file, 'utf8')).doc, 'linux'));
		assert.deepEqual(
			JSON.parse(fs.readFileSync(out, 'utf8')),
			page,
			'the tool and the page send the same'
		);
	} finally {
		fs.rmSync(path.dirname(out), { recursive: true, force: true });
	}
});

// Direct XKB compiler (2026-11-13): the Linux host installs the XKB written from
// the source's canonical form, so a fifth-level layer reaches the install.
test('the Linux install carries the converter target with its fifth level (direct-xkb-install)', () => {
	const file = path.join(shared('tests', 'corpus', 'layouts', 'source'), 'direct_levels.toml');
	const doc = IO.parse(fs.readFileSync(file, 'utf8')).doc;
	const target = JSON.parse(IO.installPayload(doc, 'linux').target);
	assert.equal(target.format, 'ergopti-layout-target');
	assert.equal(target.version, 1);
	assert.equal(target.layout, 'sided');
	assert.equal(target.platform, 'linux');
	assert.equal(target.canonical.name, 'sided', 'named as the compiled .keylayout');
	assert.deepEqual(target.level5, { keys: [{ xkb: 'RCTL', keysym: 'ISO_Level5_Shift' }] });
	assert(
		target.canonical.selects.some((select) =>
			select.modifiers.some((modifier) => modifier.required.includes('level5'))
		),
		'the Right Ctrl layer is selected by the fifth level'
	);
	assert.equal(IO.installPayload(doc, 'macos').target, undefined, 'macOS installs its .keylayout');
	assert.equal(IO.installPayload(doc, 'windows').target, undefined, 'Windows installs its DLLs');
});

test('a preserved import installs and exports its own XML, only in its own variant', () => {
	const xml = registry('ergopti');
	const doc = IO.importKeylayout(xml, 'ergopti', 'iso');
	assert.equal(IO.installPayload(doc, 'macos').keylayout, xml);
	assert.equal(IO.installPayload(doc, 'macos').emulation, undefined, 'an import has no table');
	assert.equal(IO.installPayload(doc, 'linux').target, undefined, 'an import has no target');
	assert.equal(IO.keylayoutFile(doc, 'iso').text, xml);
	refuses(() => IO.keylayoutFile(doc, 'ansi'), 'source_export_unavailable');
});

test('the approximate conversion keeps the composer levels and says what it drops', () => {
	const xml = registry('ergopti');
	const projected = IO.approximateImport(IO.importKeylayout(xml, 'ergopti', 'iso'));
	assert.deepEqual(plain(projected.lost), ['keylayout_original_xml', 'keylayout_sided_modifiers']);
	assertTypesLike(xml, projected.doc, 'approximate');
	assert.ok(projected.doc.dead_keys.length > 0, 'dead keys are kept');
	for (const dead of projected.doc.dead_keys) assert.ok(dead.rules.length > 0, dead.id);
	assert.ok(
		IO.approximateImport(IO.importKeylayout(registry('ergopti_ansi'), 'x', 'ansi')).lost.includes(
			'keylayout_ansi_projected_iso'
		)
	);
	refuses(() => IO.approximateImport(IO.create('a', 'A')), 'source_not_imported');
});

test('sided modifiers and alternative selectors reach their layer', () => {
	let doc = IO.create('a', 'A');
	doc = M.addLayer(doc, 'shift', ['shift'], []);
	doc = M.addLayer(doc, 'left_alt', ['alt_left'], []);
	assert.equal(M.layerFor(doc, ['shift_right']), 'shift');
	assert.equal(M.layerFor(doc, ['alt_left']), 'left_alt');
	assert.equal(M.layerFor(doc, ['alt_right']), null);
	const next = plain(doc);
	next.layers.find((layer) => layer.id === 'left_alt').alternatives = [
		{ required: ['meta'], optional: [] }
	];
	assert.equal(IO.check(next).ok, true);
	assert.equal(M.layerFor(next, ['meta_left']), 'left_alt');
});

/** What layers.toml gives each key on one OS, `primary` resolved. */
function navEffective(text, os) {
	const doc = LayerModel.readLayerFile(text, DATA).doc;
	const out = {};
	for (const [code, { value }] of Object.entries(LayerModel.effective(doc, DATA.layer, os)))
		out[code] = value.replace(/primary\+/g, `${DATA.primary_modifier[os]}+`);
	return out;
}

test('the navigation layer converts both ways without changing a binding on any OS', () => {
	const recommended = fs.readFileSync(shared('layouts', 'data', 'layers.recommended.toml'), 'utf8');
	const doc = IO.withNavLayer(IO.create('a', 'A'), recommended, ['CapsLock'], DATA);
	const nav = doc.layers.find((layer) => layer.id === 'nav');
	assert.deepEqual(plain(nav.required), ['nav']);
	assert.deepEqual(plain(doc.modifiers.find((m) => m.id === 'nav').keys), ['CapsLock']);
	const written = IO.navLayerFile(doc, DATA);
	assert.equal(LayerModel.readLayerFile(written, DATA).problem, null);
	for (const os of DATA.platforms)
		assert.deepEqual(navEffective(written, os), navEffective(recommended, os), os);
	const again = IO.withNavLayer(IO.create('a', 'A'), written, ['CapsLock'], DATA);
	assert.equal(IO.navLayerFile(again, DATA), written, 'the conversion is a fixpoint');
	assert.equal(IO.parse(IO.serialize(doc)).ok, true);
});

test('a compiled layers.toml names its source and the hash of its body (studio-nav-compiled)', () => {
	const recommended = fs.readFileSync(shared('layouts', 'data', 'layers.recommended.toml'), 'utf8');
	const doc = IO.withNavLayer(IO.create('my_layout', 'Mine'), recommended, ['CapsLock'], DATA);
	const written = IO.navLayerFile(doc, DATA);
	const lines = written.split('\n');
	const source = lines.find((line) => line.startsWith(IO.NAV_FILE_SOURCE));
	const hash = lines.find((line) => line.startsWith(IO.NAV_FILE_HASH));
	assert.equal(source, `${IO.NAV_FILE_SOURCE}my_layout`);
	const body = written.slice(written.indexOf('\n', written.indexOf(hash)) + 1);
	assert.equal(
		hash,
		IO.NAV_FILE_HASH + IO.fnv1a32(body),
		'the hash covers the body below the header'
	);
	assert.ok(body.startsWith('# layers.toml'), 'the body is the layer file the loaders read');
	// The published FNV-1a vectors, so the hash is the standard one.
	assert.equal(IO.fnv1a32(''), '811c9dc5');
	assert.equal(IO.fnv1a32('a'), 'e40c292c');
	assert.equal(IO.fnv1a32('foobar'), 'bf9cf968');
	// A hand edit no longer matches the recorded hash.
	assert.notEqual(IO.fnv1a32(body.replace('arrow_left', 'arrow_right')), IO.fnv1a32(body));
});

test('navigation layer refusals name their cause', () => {
	const file = (binding) =>
		`[_meta]\nschema_version = 1\n\n[layers.nav.all]\n"KeyA" = "${binding}"\n`;
	refuses(
		() =>
			IO.withNavLayer(IO.create('a', 'A'), file('keystroke:ctrl+KeyA,KeyB'), ['CapsLock'], DATA),
		'nav_binding_sequence'
	);
	refuses(
		() => IO.withNavLayer(IO.create('a', 'A'), file('arrow_left'), [], DATA),
		'nav_hold_key_missing'
	);
	refuses(
		() => IO.withNavLayer(IO.create('a', 'A'), '[_meta]\nschema_version = 9\n', ['CapsLock'], DATA),
		'nav_file_invalid'
	);
	const fn = IO.withNavLayer(IO.create('a', 'A'), file('keystroke:fn+KeyA'), ['CapsLock'], DATA);
	assert.ok(
		fn.modifiers.some((m) => m.id === 'fn'),
		'fn is declared when a binding uses it'
	);
	let doc = M.setMapping(IO.create('a', 'A'), 'base', 'KeyA', { text: 'a' }, null);
	doc = M.setModifier(doc, 'nav', 'held', ['CapsLock']);
	doc = M.addLayer(doc, 'nav', ['nav'], []);
	doc = M.setMapping(doc, 'nav', 'KeyA', { text: 'a' }, null);
	refuses(() => IO.navLayerFile(doc, DATA), 'nav_mapping_unsupported');
	refuses(
		() =>
			IO.withNavLayer(
				IO.importKeylayout(registry('ergopti'), 'e', 'iso'),
				file('arrow_left'),
				['CapsLock'],
				DATA
			),
		'source_preserved'
	);
});

test('identifiers derived from file names are valid format identifiers', () => {
	assert.equal(IO.identifierFrom('Ergopti v2.2 (ISO)', 'layout'), 'ergopti_v2_2_iso');
	assert.equal(IO.identifierFrom('2024 Été', 'layout'), 'layout_2024_ete');
});

test('drag and drop swaps two keys, and a copy leaves the source', () => {
	let doc = IO.create('a', 'A');
	doc = M.setMapping(doc, 'base', 'KeyA', { text: 'a' }, null);
	doc = M.setMapping(doc, 'base', 'KeyB', { text: 'b' }, null);
	const swapped = M.transferMapping(doc, 'base', 'KeyA', 'KeyB', null, false);
	assert.equal(swapped.layers[0].keys.KeyA.text, 'b');
	assert.equal(swapped.layers[0].keys.KeyB.text, 'a');
	const copied = M.transferMapping(doc, 'base', 'KeyA', 'KeyC', null, true);
	assert.equal(copied.layers[0].keys.KeyC.text, 'a');
	assert.equal(copied.layers[0].keys.KeyA.text, 'a');
	const moved = M.transferMapping(doc, 'base', 'KeyA', 'KeyD', null, false);
	assert.equal(moved.layers[0].keys.KeyA, undefined, 'a swap with an empty key empties the source');
	assert.equal(M.transferMapping(doc, 'base', 'KeyA', 'KeyA', null, false), doc);
});

test('a letter fills its other case on the case layer, never over a mapping', () => {
	let doc = IO.create('a', 'A');
	assert.equal(M.caseLayer(doc, 'base'), null, 'no Shift layer yet');
	doc = M.addLayer(doc, 'shift', ['shift'], []);
	assert.equal(M.caseLayer(doc, 'base').id, 'shift');
	assert.equal(M.caseLayer(doc, 'shift').id, 'base');
	doc = M.setMappingWithCase(doc, 'base', 'KeyQ', { text: 'é' }, null, false);
	assert.equal(M.mappingAt(doc, 'shift', 'KeyQ', null).mapping.text, 'É');
	doc = M.setMappingWithCase(doc, 'shift', 'KeyW', { text: 'Ω' }, null, false);
	assert.equal(M.mappingAt(doc, 'base', 'KeyW', null).mapping.text, 'ω');
	doc = M.setMapping(doc, 'shift', 'KeyE', { text: '!' }, null);
	doc = M.setMappingWithCase(doc, 'base', 'KeyE', { text: 'e' }, null, false);
	assert.equal(M.mappingAt(doc, 'shift', 'KeyE', null).mapping.text, '!', 'a mapped partner stays');
	doc = M.setMappingWithCase(doc, 'base', 'KeyE', { text: 'e' }, null, true);
	assert.equal(M.mappingAt(doc, 'shift', 'KeyE', null).mapping.text, 'E', 'overwrite replaces it');
	// No one-letter other case: ß (SS), a digit, a ligature.
	for (const text of ['ß', '1', 'ff'])
		assert.equal(
			M.mappingAt(
				M.setMappingWithCase(doc, 'base', 'KeyR', { text }, null, false),
				'shift',
				'KeyR',
				null
			),
			null,
			text
		);
	// A platform override fills the partner's override, not the shared cell.
	doc = M.setMappingWithCase(doc, 'base', 'KeyT', { text: 'þ' }, 'linux', false);
	assert.equal(M.mappingAt(doc, 'shift', 'KeyT', 'linux').scope, 'linux');
	assert.equal(M.mappingAt(doc, 'shift', 'KeyT', null), null);
});

test('every mapping of a layer moves or copies to another layer at once', () => {
	let doc = M.addLayer(IO.create('a', 'A'), 'shift', ['shift'], []);
	doc = M.setMapping(doc, 'base', 'KeyA', { text: 'a' }, null);
	doc = M.setMapping(doc, 'shift', 'KeyB', { text: 'B' }, null);
	const moved = M.transferLayer(doc, 'base', 'shift', false);
	assert.equal(M.mappingAt(moved, 'shift', 'KeyA', null).mapping.text, 'a');
	assert.equal(M.mappingAt(moved, 'shift', 'KeyB', null).mapping.text, 'B', 'other cells stay');
	assert.equal(M.mappingAt(moved, 'base', 'KeyA', null), null);
	const copied = M.transferLayer(doc, 'base', 'shift', true);
	assert.equal(M.mappingAt(copied, 'base', 'KeyA', null).mapping.text, 'a');
	refuses(() => M.transferLayer(doc, 'base', 'nowhere', true), 'layer_unknown');
});

test('the preview types through the web emulation on top of the native layout', () => {
	const fixture = fs.readFileSync(
		shared('tests', 'corpus', 'layouts', 'source', 'source.toml'),
		'utf8'
	);
	const doc = IO.parse(fixture).doc;
	// macOS sees no Scroll Lock press; the emulated Kana key is Insert here.
	doc.modifiers[0].keys = ['Insert'];
	const typist = M.previewTypist(doc, 'macos');
	const presses = [];
	const add = (entries) => presses.push(...plain(entries));
	const type = () => M.simulate(doc, presses, null).text;
	// A native key passes through to the .keylayout typing.
	add(typist.down('KeyA', [], 0));
	assert.equal(type(), 'a');
	// The locked Kana modifier selects its emulated layer, and a second press unlocks it.
	assert.ok(typist.owns('Insert'));
	add(typist.down('Insert', [], 10));
	add(typist.up('Insert', 20));
	add(typist.down('KeyA', [], 30));
	add(typist.down('Insert', [], 40));
	add(typist.up('Insert', 50));
	assert.equal(type(), 'aあ');
	// A tap-hold: a quick tap types its tap, a hold reaches its layer.
	assert.equal(typist.pendingThreshold(), null);
	add(typist.down('Space', [], 100));
	assert.equal(typist.pendingThreshold(), 180);
	add(typist.up('Space', 150));
	assert.equal(type(), 'aあ ');
	add(typist.down('Space', [], 200));
	add(typist.tick(400));
	add(typist.down('KeyJ', [], 410));
	add(typist.up('KeyJ', 420));
	add(typist.up('Space', 430));
	// The hold reaches the native command layer: the key goes out with Command.
	assert.equal(type(), 'aあ ⟨meta+KeyJ⟩');
	// A shortcut sending another chord shows as that chord.
	add(typist.down('KeyA', ['control_left'], 500));
	assert.equal(type(), 'aあ ⟨meta+KeyJ⟩⟨control+KeyB⟩');
	// Emulated output ends a pending dead key with its terminator.
	add(typist.down('BracketLeft', [], 600));
	presses.push({ text: '!' });
	assert.equal(type(), 'aあ ⟨meta+KeyJ⟩⟨control+KeyB⟩^!');
	refuses(
		() => M.previewTypist(IO.importKeylayout(registry('ergopti'), 'e', 'iso'), 'macos'),
		'source_imported_preserved'
	);
});

test('Windows flags and NLS functions are edited and refused like any record', () => {
	let doc = IO.create('a', 'A');
	doc = M.setWindowsFlags(doc, ['kllf_altgr']);
	doc = M.setNls(doc, {
		key: 'KeyQ',
		modifiers: ['shift'],
		function: 'kana_toggle',
		parameter_key: 'KeyW'
	});
	doc = M.setNls(doc, { key: 'KeyQ', modifiers: ['shift'], function: 'kana_lock' });
	assert.deepEqual(plain(doc.windows), {
		flags: ['kllf_altgr'],
		nls: [{ key: 'KeyQ', modifiers: ['shift'], function: 'kana_lock' }]
	});
	refuses(() => M.setWindowsFlags(doc, ['Bad Flag']), 'source_invalid');
	doc = M.removeNls(M.setWindowsFlags(doc, []), 'KeyQ', ['shift']);
	assert.equal(doc.windows, undefined);
});

test('the ZIP writer produces an archive any unzip reads back, byte for byte', () => {
	const { execFileSync } = require('node:child_process');
	const os = require('node:os');
	const files = [
		{ path: 'b.bundle/Contents/Info.plist', text: '<plist/>\n', encoding: 'utf8' },
		{
			path: 'b.bundle/Contents/Resources/fr.lproj/InfoPlist.strings',
			text: '\ufeff"x" = "Été";\n',
			encoding: 'utf16le'
		}
	];
	const bytes = Zip.pack(files);
	assert.equal(
		Zip.crc32(new TextEncoder().encode('123456789')),
		0xcbf43926,
		'the CRC-32 check value'
	);
	const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'layout-editor-zip-'));
	try {
		const archive = path.join(dir, 'a.zip');
		fs.writeFileSync(archive, bytes);
		const listing = execFileSync(
			// The CPython on PATH: python3 on macOS and Linux, python on Windows.
			pythonExecutable(),
			[
				'-I',
				'-c',
				'import sys,zipfile,json; z=zipfile.ZipFile(sys.argv[1]); assert z.testzip() is None; print(json.dumps({n: z.read(n).hex() for n in z.namelist()}))',
				archive
			],
			{ encoding: 'utf8' }
		);
		const read = JSON.parse(listing);
		assert.deepEqual(
			Object.keys(read),
			files.map((file) => file.path)
		);
		assert.equal(Buffer.from(read[files[0].path], 'hex').toString('utf8'), files[0].text);
		assert.equal(Buffer.from(read[files[1].path], 'hex').toString('utf16le'), files[1].text);
	} finally {
		fs.rmSync(dir, { recursive: true, force: true });
	}
	assert.throws(() => Zip.pack([{ path: '../x', text: '', encoding: 'utf8' }]), /unsafe path/);
	assert.deepEqual(Zip.pack(files), bytes, 'the same files give the same bytes');
});

test('a structured source downloads its macOS bundle as one archive', () => {
	const converted = IO.convertImport(IO.importKeylayout(registry('ergopti'), 'ergopti', 'iso')).doc;
	const archive = IO.macosBundleArchive(converted);
	assert.match(archive.filename, /\.bundle\.zip$/);
	assert.ok(archive.bytes.length > 1000);
	refuses(
		() => IO.macosBundleArchive(IO.importKeylayout(registry('ergopti'), 'e', 'iso')),
		'source_export_unavailable'
	);
});

test('the macOS download follows the export format drop-down', () => {
	const converted = IO.convertImport(IO.importKeylayout(registry('ergopti'), 'ergopti', 'iso')).doc;
	assert.match(IO.macosDownload(converted).filename, /\.bundle\.zip$/, 'bundle by default');
	const iso = IO.macosDownload(converted, 'iso');
	const ansi = IO.macosDownload(converted, 'ansi');
	assert.equal(iso.mime, 'application/xml');
	assert.equal(iso.text, IO.keylayoutFile(converted, 'iso').text);
	assert.equal(ansi.text, IO.keylayoutFile(converted, 'ansi').text);
	assert.notEqual(iso.text, ansi.text);
	const preserved = IO.importKeylayout(registry('ergopti'), 'e', 'iso');
	assert.equal(IO.macosDownload(preserved).text, registry('ergopti'), 'an import stays verbatim');
	refuses(() => IO.macosDownload(preserved, 'bundle'), 'source_export_unavailable');
	refuses(() => IO.macosDownload(preserved, 'ansi'), 'source_export_unavailable');
});

test('a layer fills from a reference or a registry layout, dead keys included', () => {
	const sources = IO.fillSources([
		{ id: 'ergopti', name: 'Ergopti', convention: 'iso', text: registry('ergopti') },
		{ id: 'broken', name: 'Broken', convention: 'iso', text: '<keyboard' }
	]);
	assert.deepEqual(
		plain(sources.map((entry) => entry.id)),
		['qwerty', 'azerty', 'ergopti'],
		'references first, an unreadable layout left out'
	);
	const azerty = sources.find((entry) => entry.id === 'azerty');
	let doc = M.setMapping(IO.create('a', 'A'), 'base', 'Digit9', { text: 'stale' }, null);
	doc = IO.fillLayer(doc, azerty, 'base', 'base');
	const press = (...codes) => codes.map((code) => ({ code, held: [] }));
	assert.equal(M.simulate(doc, press('KeyQ', 'KeyW'), null).text, 'az');
	assert.equal(
		M.simulate(doc, press('BracketLeft', 'KeyE'), null).text,
		'ê',
		'the circumflex dead key came along'
	);
	doc = M.addLayer(doc, 'shift', ['shift'], []);
	const again = IO.fillLayer(IO.fillLayer(doc, azerty, 'shift', 'shift'), azerty, 'shift', 'shift');
	assert.equal(
		again.dead_keys.length,
		IO.fillLayer(doc, azerty, 'shift', 'shift').dead_keys.length,
		'filling twice replaces, never duplicates, its dead keys'
	);
	const ergopti = IO.fillLayer(IO.create('b', 'B'), sources[2], 'base', 'base');
	const reference = LayoutComposer.parseSource('e', registry('ergopti'), 'iso', COMPOSER).cells;
	for (const [code, cells] of Object.entries(reference))
		if (cells.base && cells.base.text !== undefined)
			assert.equal(M.simulate(ergopti, press(code), null).text, cells.base.text, code);
	refuses(() => IO.fillLayer(doc, azerty, 'base', 'missing'), 'layer_unknown');
});

test('a new layout starts blank or as a copy of a reference or a registry layout', () => {
	const sources = IO.fillSources(
		['bepo', 'ergol', 'ergopti'].map((id) => ({
			id,
			name: id,
			convention: 'iso',
			text: registry(id)
		}))
	);
	const press = (...codes) => codes.map((code) => ({ code, held: [] }));
	const shift = (code) => [{ code, held: ['shift'] }];
	const azerty = IO.startFrom(
		sources.find((entry) => entry.id === 'azerty'),
		'azerty_custom',
		'My AZERTY'
	);
	assert.deepEqual(plain(azerty.lost), [], 'a reference projects without loss');
	assert.equal(azerty.doc.layout.id, 'azerty_custom');
	assert.equal(azerty.doc.layout.name, 'My AZERTY');
	assert.equal(M.simulate(azerty.doc, press('KeyQ', 'KeyW'), null).text, 'az');
	assert.equal(M.simulate(azerty.doc, shift('KeyQ'), null).text, 'A', 'the Shift level came along');
	for (const id of ['bepo', 'ergol', 'ergopti']) {
		const started = IO.startFrom(
			sources.find((entry) => entry.id === id),
			`${id}_custom`,
			`My ${id}`
		);
		assert.equal(LayoutSourceIO_preserved(started.doc), false, `${id}: an editable source`);
		assert.equal(started.doc.layout.id, `${id}_custom`);
		const reference = LayoutComposer.parseSource(id, registry(id), 'iso', COMPOSER).cells;
		for (const [code, cells] of Object.entries(reference))
			if (cells.base && cells.base.text !== undefined)
				assert.equal(
					M.simulate(started.doc, press(code), null).text,
					cells.base.text,
					`${id} ${code}`
				);
		// It compiles for the drivers like any source.
		assert.match(IO.installPayload(started.doc, 'linux').keylayout, /<keyboard /);
	}
});

test('the page writes the Windows DLLs the repository tool writes, and the Windows host gets them', () => {
	const PeWriter = kbdDll('pe-writer.cjs');
	const KbdSource = kbdSource;
	const { readDll } = kbdDll('reader.cjs');
	const { compareLayout } = kbdDll('compare.cjs');
	const text = fs.readFileSync(
		repoPaths.abs('layouts.registry', 'ergopti', 'sources', 'ergopti.toml'),
		'utf8'
	);
	const doc = IO.parse(text).doc;
	const page = IO.windowsDlls(doc);
	const tool = KbdSource.fromSource(plain(doc));
	assert.equal(page.dllName, tool.model.dll_name);
	assert.deepEqual(plain(page.omitted), tool.omitted, 'the same omissions as the tool');
	const written = PeWriter.writeDlls(tool.model);
	assert.deepEqual(Object.keys(page.dlls), ['x86', 'wow64', 'x64', 'arm64']);
	for (const [arch, bytes] of Object.entries(page.dlls)) {
		assert.ok(Buffer.from(bytes).equals(Buffer.from(written[arch])), `${arch}: the tool's bytes`);
		assert.deepEqual(
			compareLayout(tool.model, readDll(bytes).layout),
			[],
			`${arch} reads back as its model`
		);
	}
	// The download: the generic installer, its layout.ini, the four images and
	// what the tables leave out.
	// The generic installer is its own shipped file (never bytes in a script):
	// the page packs it once its size and SHA-256 match the recorded ones.
	const stubBytes = fs.readFileSync(shared(...STUB.path.split('/')));
	assert.equal(stubBytes.length, STUB.size, 'the shipped installer has the recorded size');
	assert.equal(
		IO.sha256Hex(new Uint8Array(stubBytes)),
		require('node:crypto').createHash('sha256').update(stubBytes).digest('hex'),
		'the page SHA-256 is the standard one'
	);
	assert.equal(
		IO.sha256Hex(new Uint8Array(0)),
		require('node:crypto').createHash('sha256').digest('hex')
	);
	for (const size of [55, 56, 63, 64, 65, 119, 120, 1000]) {
		const sample = new Uint8Array(size).map((_, i) => (i * 31 + 7) & 0xff);
		assert.equal(
			IO.sha256Hex(sample),
			require('node:crypto').createHash('sha256').update(sample).digest('hex'),
			`SHA-256 of ${size} bytes`
		);
	}
	const archive = IO.windowsPackage(doc, new Uint8Array(stubBytes));
	assert.equal(archive.filename, `${page.dllName}-windows.zip`);
	const zipText = Buffer.from(archive.bytes).toString('latin1');
	for (const arch of Object.keys(page.dlls))
		assert.ok(
			zipText.includes(`${page.dllName}/${arch}/${page.dllName}.dll`),
			`${arch} in the ZIP`
		);
	assert.ok(zipText.includes(`${page.dllName}/omitted.json`));
	assert.ok(zipText.includes(`${page.dllName}/${page.dllName}-setup.exe`), 'the installer');
	assert.ok(zipText.includes(`${page.dllName}/layout.ini`), 'its layout.ini');
	assert.ok(
		Buffer.from(archive.bytes).indexOf(stubBytes) > 0,
		'the generic installer, byte for byte'
	);
	const iniBytes = Buffer.from(kbdDll('layout-ini.cjs').layoutIni(tool.model));
	assert.ok(
		Buffer.from(archive.bytes).indexOf(iniBytes) > 0,
		"the tool's layout.ini, byte for byte"
	);
	const x64At = Buffer.from(archive.bytes).indexOf(Buffer.from(page.dlls.x64));
	assert.ok(x64At > 0, 'the image is stored byte for byte');
	// composer_save on Windows carries every image, base64.
	const payload = IO.installPayload(doc, 'windows');
	assert.equal(payload.dll_name, page.dllName);
	for (const [arch, bytes] of Object.entries(page.dlls))
		assert.ok(
			Buffer.from(payload.dlls[arch], 'base64').equals(Buffer.from(bytes)),
			`${arch} base64`
		);
	// A missing, truncated or altered installer is refused, never packed.
	refuses(() => IO.windowsPackage(doc), 'kbd_setup_stub_missing');
	refuses(
		() => IO.windowsPackage(doc, new Uint8Array(stubBytes).slice(1)),
		'kbd_setup_stub_mismatch'
	);
	const altered = new Uint8Array(stubBytes);
	altered[altered.length - 1] ^= 1;
	refuses(() => IO.windowsPackage(doc, altered), 'kbd_setup_stub_mismatch');
	assert.equal(IO.installPayload(doc, 'linux').dlls, undefined, 'only the Windows host gets DLLs');
	refuses(
		() => IO.windowsDlls(IO.importKeylayout(registry('ergopti'), 'e', 'iso')),
		'source_preserved'
	);
});

// (layout-editor-workspace) The tabs « Éditer » keeps, as the stored text and as a backup.
test('a workspace stores each tab as its source and reads back the same tabs', () => {
	const mine = IO.serialize(
		M.setMapping(IO.create('mine', 'Mine'), 'base', 'KeyA', { text: 'é' }, null)
	);
	const imported = IO.serialize(IO.importKeylayout(registry('ergopti'), 'ergopti', 'iso'));
	const text = W.serialize(
		[
			{ text: mine, dirty: true },
			{ text: imported, dirty: false }
		],
		1
	);
	assert.deepEqual(plain(W.parse(text)), {
		active: 1,
		tabs: [
			{ text: mine, dirty: true, versions: [] },
			{ text: imported, dirty: false, versions: [] }
		]
	});
	assert.ok(!text.includes('versions'), 'a tab without versions is stored as before them');
	assert.equal(
		IO.parse(W.parse(text).tabs[1].text).ok,
		true,
		'an imported .keylayout tab reads back'
	);
});

test('a stored workspace that does not read is refused, naming what', () => {
	const refusal = (text, path) =>
		assert.throws(
			() => W.parse(text),
			(error) => error.code === 'workspace_invalid' && error.path === path,
			path
		);
	refusal('{broken', 'json');
	refusal('{"schema":2,"active":0,"tabs":[{"text":"a","dirty":false}]}', 'schema');
	refusal('{"schema":1,"active":0,"tabs":[]}', 'tabs');
	refusal('{"schema":1,"active":0,"tabs":[{"text":"","dirty":false}]}', 'tabs[0]');
	refusal('{"schema":1,"active":0,"tabs":[{"text":"a","dirty":"yes"}]}', 'tabs[0]');
	refusal('{"schema":1,"active":1,"tabs":[{"text":"a","dirty":false}]}', 'active');
	refuses(() => W.serialize([], 0), 'workspace_invalid');
	refuses(() => W.serialize([{ text: 'a', dirty: false }], 2), 'workspace_invalid');
	refusal(
		'{"schema":1,"active":0,"tabs":[{"text":"a","dirty":false,"versions":{}}]}',
		'tabs[0].versions'
	);
	refusal(
		'{"schema":1,"active":0,"tabs":[{"text":"a","dirty":false,"versions":[{"name":" ","text":"a","at":1}]}]}',
		'tabs[0].versions[0]'
	);
	refusal(
		'{"schema":1,"active":0,"tabs":[{"text":"a","dirty":false,"versions":[{"name":"v","text":"a","at":-1}]}]}',
		'tabs[0].versions[0]'
	);
});

// (layout-editor-versions) Saved versions (an idea seen in the Layouts Wiki
// playground): kept with their tab in the stored text, bounded, never dropped.
test('a tab keeps its saved versions in the stored workspace, at most MAX_VERSIONS', () => {
	const first = IO.serialize(IO.create('mine', 'Mine'));
	const second = IO.serialize(
		M.setMapping(IO.create('mine', 'Mine'), 'base', 'KeyA', { text: 'é' }, null)
	);
	const versions = [
		{ name: 'Before the swap', text: first, at: Date.UTC(2026, 10, 25, 9, 0) },
		{ name: 'é on A', text: second, at: Date.UTC(2026, 10, 25, 10, 0) }
	];
	const text = W.serialize([{ text: second, dirty: true, versions }], 0);
	assert.deepEqual(plain(W.parse(text).tabs[0].versions), versions, 'read back in order');
	const many = Array.from({ length: W.MAX_VERSIONS + 1 }, (_, n) => ({
		name: `v${n}`,
		text: first,
		at: n
	}));
	refuses(
		() => W.serialize([{ text: first, dirty: false, versions: many }], 0),
		'workspace_invalid'
	);
	refuses(
		() =>
			W.serialize(
				[
					{
						text: first,
						dirty: false,
						versions: [{ name: 'x'.repeat(W.MAX_VERSION_NAME + 1), text: first, at: 0 }]
					}
				],
				0
			),
		'workspace_invalid'
	);
});

// (layout-editor-version-branches) Each version names the one it came from
// and one at most is the layout's base: the branch graph survives a reload.
test('a version keeps its branch and the base mark, each checked', () => {
	const first = IO.serialize(IO.create('mine', 'Mine'));
	const versions = [
		{ name: 'Root', text: first, at: 1 },
		{ name: 'Branch A', text: first, at: 2, from: 1 },
		{ name: 'Branch B', text: first, at: 3, from: 1, base: true }
	];
	const text = W.serialize([{ text: first, dirty: false, versions }], 0);
	assert.deepEqual(plain(W.parse(text).tabs[0].versions), versions, 'from and base read back');
	const store = (list) => () => W.serialize([{ text: first, dirty: false, versions: list }], 0);
	refuses(store([{ name: 'v', text: first, at: 1, from: -1 }]), 'workspace_invalid');
	refuses(store([{ name: 'v', text: first, at: 1, base: false }]), 'workspace_invalid');
	refuses(
		store([
			{ name: 'a', text: first, at: 1 },
			{ name: 'b', text: first, at: 1 }
		]),
		'workspace_invalid'
	);
	refuses(
		store([
			{ name: 'a', text: first, at: 1, base: true },
			{ name: 'b', text: first, at: 2, base: true }
		]),
		'workspace_invalid'
	);
});

test('the differences of two layouts list each key mapped differently, per layer and OS', () => {
	const base = IO.create('mine', 'Mine');
	const edited = M.setMapping(
		M.setMapping(
			M.setMapping(base, 'base', 'KeyA', { text: 'é' }, null),
			'base',
			'KeyB',
			{ text: 'b' },
			null
		),
		'base',
		'KeyA',
		{ text: 'à' },
		'macos'
	);
	assert.equal(M.differences(base, base).length, 0, 'a layout against itself');
	const found = M.differences(base, edited).map((change) => [
		change.layer,
		change.scope,
		change.code,
		change.before,
		change.after
	]);
	const before = (code) =>
		base.layers[0].keys[code] === undefined ? null : base.layers[0].keys[code];
	assert.deepEqual(
		plain(found),
		plain([
			['base', 'all', 'KeyA', before('KeyA'), { text: 'é' }],
			['base', 'all', 'KeyB', before('KeyB'), { text: 'b' }],
			['base', 'macos', 'KeyA', null, { text: 'à' }]
		])
	);
	const back = M.differences(edited, base);
	assert.equal(back.length, 3, 'the other way lists the same keys');
	assert.deepEqual(plain(back[2].before), { text: 'à' });
});

/** A one-entry ZIP whose entry is deflated, as archivers other than the editor write it. */
function deflatedZip(name, text) {
	const data = Buffer.from(text, 'utf8');
	const packed = require('node:zlib').deflateRawSync(data);
	const stored = Buffer.from(Zip.pack([{ path: name, text, encoding: 'utf8' }]));
	const local = Buffer.from(stored.subarray(0, 30 + name.length));
	local.writeUInt16LE(8, 8);
	local.writeUInt32LE(packed.length, 18);
	const centralAt = stored.readUInt32LE(stored.length - 6);
	const central = Buffer.from(stored.subarray(centralAt, stored.length - 22));
	central.writeUInt16LE(8, 10);
	central.writeUInt32LE(packed.length, 20);
	const end = Buffer.from(stored.subarray(stored.length - 22));
	end.writeUInt32LE(local.length + packed.length, 16);
	return new Uint8Array(Buffer.concat([local, packed, central, end]));
}

test('the backup holds one source per tab and reads back, other archivers included', async () => {
	const a = IO.serialize(IO.create('mine', 'Mine'));
	const b = IO.serialize(IO.create('mine', 'Mine again'));
	const archive = W.backup([
		{ id: 'mine', text: a },
		{ id: 'mine', text: b }
	]);
	assert.equal(archive.filename, 'ergopti-studio-layouts.zip');
	assert.deepEqual(plain(await W.readArchive(archive.bytes)), [
		{ name: 'mine.toml', text: a },
		{ name: 'mine-2.toml', text: b }
	]);
	// Folders and files the editor does not open are skipped.
	const mixed = Zip.pack([
		{ path: 'notes.txt', text: 'x', encoding: 'utf8' },
		{ path: 'layouts/mine.toml', text: a, encoding: 'utf8' }
	]);
	assert.deepEqual(plain(await W.readArchive(mixed)), [{ name: 'mine.toml', text: a }]);
	assert.deepEqual(plain(await W.readArchive(deflatedZip('mine.toml', a))), [
		{ name: 'mine.toml', text: a }
	]);
});

test('an archive that does not read is refused, never half read', async () => {
	const rejects = (bytes, label) =>
		assert.rejects(W.readArchive(bytes), (error) => error.code === 'backup_invalid', label);
	await rejects(new TextEncoder().encode('not a zip at all, long enough to scan'), 'not a ZIP');
	const archive = W.backup([{ id: 'mine', text: IO.serialize(IO.create('mine', 'Mine')) }]).bytes;
	const damaged = archive.slice();
	damaged[60] ^= 0xff;
	await rejects(damaged, 'a damaged entry fails its CRC');
	await rejects(archive.subarray(0, archive.length - 30), 'a cut archive');
});

function LayoutSourceIO_preserved(doc) {
	return IO.isPreserved(doc);
}

test('« Start from » lists the saved sources, the own layouts, then the library (saved-in-start-from)', () => {
	const groups = Start.groups(
		[
			{ file: 'z.toml', name: 'zeta' },
			{ file: 'a.toml', name: 'Alpha' }
		],
		[{ id: 'azerty', name: 'My AZERTY' }],
		[{ id: 'azerty', name: 'AZERTY' }]
	);
	const values = (shown) => plain(shown.map((g) => [g.id, g.entries.map((e) => e.value)]));
	assert.deepEqual(values(groups), [
		['saved', ['saved:a.toml', 'saved:z.toml']],
		['own', ['own:azerty']],
		['library', ['azerty']]
	]);
	assert.deepEqual(values(Start.filter(groups, ' AZER ')), [
		['own', ['own:azerty']],
		['library', ['azerty']]
	]);
	assert.deepEqual(values(Start.filter(groups, 'none')), []);
	assert.deepEqual(plain(Start.choice(groups, 'saved:z.toml')), {
		group: 'saved',
		id: 'z.toml',
		layout: { file: 'z.toml', name: 'zeta' }
	});
	assert.equal(Start.choice(groups, 'own:azerty').layout.name, 'My AZERTY');
	assert.equal(Start.choice(groups, 'azerty').layout.name, 'AZERTY', 'one id, two groups');
	assert.equal(Start.choice(groups, ''), null);
});

test('base64 carries the bytes of a download whole', () => {
	for (const size of [0, 1, 2, 3, 70000]) {
		const bytes = Uint8Array.from({ length: size }, (unused, i) => (i * 7 + (i >> 15)) & 255);
		assert.equal(IO.base64(bytes), Buffer.from(bytes).toString('base64'), String(size));
	}
});

(async () => {
	let failed = 0;
	for (const [name, fn] of tests) {
		try {
			await fn();
			console.log(`ok - ${name}`);
		} catch (error) {
			failed++;
			console.error(`not ok - ${name}\n${error.stack}`);
		}
	}
	if (failed) {
		console.error(`${failed} of ${tests.length} layout editor model tests failed`);
		process.exit(1);
	}
	console.log(`ok - ${tests.length} layout editor model tests`);
})();
