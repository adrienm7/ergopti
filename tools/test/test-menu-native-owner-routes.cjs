// tools/test/test-menu-native-owner-routes.cjs

/**
 * ==============================================================================
 * MODULE: Native Owners Of A Menu Row
 * DESCRIPTION:
 * The readers that credit a menu row to the driver code that builds it, on the
 * committed driver files: each owner is accepted as it stands, then refused
 * with any one of its lines taken away or misspelt, but for the lines the
 * reader leaves to the owner. The full menu checks hold the same readers inside
 * several minutes of other work; this one answers in seconds.
 * ==============================================================================
 */

'use strict';

require('../lib/drivers/config-key-source-view.cjs').install(); // driver Lua may name a generated constant
const assert = require('node:assert/strict');
const fs = require('node:fs');
const repoPaths = require('../lib/repo-paths.cjs');
const { COMMAND } = require('../lib/_generated/config_keys.cjs');
const download = require('../lib/menu/menu-native-download-binding.cjs');
const personal = require('../lib/menu/menu-native-personal-info-binding.cjs');
const layout = require('../lib/menu/menu-native-layout-binding.cjs');
const startup = require('../lib/menu/menu-native-startup-binding.cjs');

const macos = (file) => fs.readFileSync(repoPaths.abs('ergoptia.macos', file), 'utf8');
const MENU = JSON.parse(
	fs.readFileSync(repoPaths.abs('ergoptia.shared', 'menu/_generated/menu_manifest.json'), 'utf8')
);

/** Where a Lua function starts and ends, by its first line and its indentation. */
function blockOf(source, signature) {
	const at = source.indexOf(signature);
	assert.ok(at >= 0, signature);
	const start = source.lastIndexOf('\n', at) + 1;
	const close = `\n${source.slice(start, at)}end\n`;
	const end = `${source}\n`.indexOf(close, at);
	assert.ok(end >= 0, `${signature} has no end`);
	return [start, end + close.length - 1];
}

/**
 * The lines of a function whose loss, or whose first name misspelt, still
 * leaves the source accepted.
 * @param {string} source An accepted source.
 * @param {string} signature First line of the function.
 * @param {(source: string) => boolean} accepts The reader.
 * @returns {string[]} The lines, in order, each once.
 */
function unwatched(source, signature, accepts) {
	assert.equal(accepts(source), true, signature);
	const [start, end] = blockOf(source, signature);
	const free = new Set();
	let offset = start;
	for (const line of source.slice(start, end).split('\n')) {
		const code = line.replace(/--.*$/, '').trim();
		for (const other of code ? ['', line.replace(/[A-Za-z_]\w*/, 'zz_other')] : [])
			if (
				other !== line &&
				accepts(source.slice(0, offset) + other + source.slice(offset + line.length))
			)
				free.add(code);
		offset += line.length + 1;
	}
	return [...free];
}

/** A source with a statement, written once in any spacing, replaced. */
function edited(source, statement, into) {
	const words = statement.split(' ').map((word) => word.replace(/[^\w]/g, '\\$&'));
	const parts = source.split(new RegExp(words.join(String.raw`\s+`)));
	assert.equal(parts.length, 2, statement);
	return parts.join(into);
}

// ==============================
// ======= 1/ The download row =======
// ==============================

{
	const SIGNATURE = 'local function build_download_item()';
	const file = macos('ai/ui/menu/init.lua');
	const own = file.slice(...blockOf(file, SIGNATURE));
	const accepts = (source) => download.retainedNativeDownloadProjection(source);
	const free = unwatched(own, SIGNATURE, accepts);
	const callback = own.slice(own.indexOf('= function()\n'), own.indexOf('}, {}, {})'));
	assert.deepEqual(
		free.filter((line) => !callback.includes(line)),
		[],
		'only the body of the callback is free'
	);
	assert.ok(free.length >= 3, 'the callback may say what it wants');
	assert.equal(accepts(file), true);
	const body = own.slice(own.indexOf('\n'), own.lastIndexOf('end'));
	assert.equal(download.retainedNativeDownloadProjection(body, true), true, 'the body alone');
	assert.equal(accepts(body), false, 'which is no whole owner');
	for (const [source, why] of [
		[`${own}\n${own}`, 'two owners'],
		[`${own}\nend`, 'a block closed twice'],
		[own.replace('return item\n', 'return item\nlocal late = 1\n'), 'a statement after the end'],
		[own.replace('local root =', 'local extra = 1\nlocal root ='), 'a statement of its own'],
		[
			own.replace("'", '"').replace('"menu.engine.manifest_menu"', "'menu.engine.manifest_menu'"),
			'quotes'
		],
		[null, 'no source'],
		['', 'an empty source']
	])
		assert.equal(accepts(source), false, why);
	const offset = download.retainedNativeDownloadTemplateCallOffset(own);
	assert.ok(own.slice(offset).startsWith('template_owner("llm_download_shortcut_frame"'));
	assert.equal(download.retainedNativeDownloadTemplateCallOffset(''), -1);
}

// ==============================
// ======= 2/ The personal information row =======
// ==============================

{
	const file = macos('hotstrings/ui/menu/hotstrings.lua');
	const accepts = (source) => personal.retainedPersonalInfoProjection(source);
	assert.deepEqual(unwatched(file, 'local function personal_info_editor_source()', accepts), []);
	assert.deepEqual(
		unwatched(file, 'local function buildPersonalInfoItems(ctx, description)', accepts),
		[],
		'every line of the rows is watched'
	);
	const shared = personal.sharedSource();
	const withShared = (source) => personal.withSharedSource(source, () => accepts(file));
	for (const signature of ['local function read_source(renderer)', 'function M.read(renderer)'])
		assert.deepEqual(unwatched(shared, signature, withShared), [], signature);
	assert.equal(personal.sharedSource(), shared, 'the module on disk is back');
	assert.throws(() =>
		personal.withSharedSource('', () => {
			throw new Error('x');
		})
	);
	assert.equal(personal.sharedSource(), shared, 'after a failure too');
	const offset = personal.retainedPersonalInfoTemplateCallOffset(file);
	assert.ok(file.slice(offset).startsWith('template("personal_info_editor_frame"'));
	assert.equal(personal.retainedPersonalInfoTemplateCallOffset(file, 'hs'), offset);
	assert.equal(personal.retainedPersonalInfoTemplateCallOffset(file, 'linux'), -1);
	assert.equal(personal.retainedPersonalInfoTemplateCallOffset(''), -1);
	assert.equal(personal.retainedPersonalInfoManifestAliasOffset(file), -1, 'a Linux question');
	for (const line of [
		'local ManifestMenu = require("menu.engine.manifest_menu")',
		'local PersonalInfoSource = require("menu.engine.frames.personal_info_source")',
		'local DeferredWork = require("core.timing.engine.deferred_work")',
		'local pi_items = buildPersonalInfoItems(ctx, desc)'
	]) {
		assert.equal(accepts(edited(file, line, '')), false, `without ${line}`);
		assert.equal(accepts(edited(file, line, `${line}\n${line}`)), false, `twice ${line}`);
	}
	for (const line of ['ManifestMenu = nil', 'getmetatable = nil', 'PersonalInfoSource = {}'])
		assert.equal(accepts(`${line}\n${file}`), false, line);
}

// ==============================
// ======= 3/ The layout rows =======
// ==============================

{
	const file = macos('layouts/ui/menu/keyboard_layout.lua');
	const SECTION = 'layout_native_record_choice';
	const rows = MENU[SECTION];
	const reads =
		(ownership, section = SECTION, definition = MENU[section]) =>
		(source) =>
			layout.nativeLayoutTemplatePublication(source, section, definition, ownership);
	for (const [signature, ownership, free] of [
		['local function layout_declared_row(', undefined, []],
		['local function layout_declared_row(', 'behavior', []],
		['local function layout_native_choice(', 'behavior', []],
		['local function defer_tis_call(', 'behavior', []]
	])
		assert.deepEqual(unwatched(file, signature, reads(ownership)), free, signature);
	const all = reads('behavior');
	for (const line of [
		'set_input_source_async(target_localised, target_kl_name, function()',
		'local row = layout_native_choice(row_label, r.selected, not r.selected, function()',
		'local row = layout_native_choice(display_for_record(record), current_id == id, true, function()',
		'native_rows[#native_rows + 1] = row',
		'state.layout_on_pause = id',
		'state.layout_on_resume = id',
		'local active_rows = active_layout_rows()',
		'["active_layouts"] = function() return active_rows end',
		'["layout_switching"] = function() return switching_rows end',
		'local set_input_source_async = input_sources.set_input_source_async',
		'local DeferredWork = require("core.timing.engine.deferred_work")',
		'local input_sources = require("layouts.engine.input_sources")'
	])
		assert.equal(all(edited(file, line, 'zz_other()')), false, line);
	for (const line of [
		'require = nil',
		'local pcall = nil',
		'layout_declared_row = nil',
		'layout_native_choice = nil',
		'defer_tis_call = nil',
		'DeferredWork.after = nil'
	])
		assert.equal(all(`${file}\n${line}`), false, line);
	assert.equal(all(3), false);
	for (const definition of [[], null, [...rows, ...rows], [{ ...rows[0], caption_getter: 'x' }]])
		assert.equal(reads(undefined, SECTION, definition)(file), false, JSON.stringify(definition));
	for (const change of [
		{ type: 'command' },
		{ id: 'x' },
		{ caption_source: 'x' },
		{ checked_when: ['x'] },
		{ disabled_when: [] }
	])
		assert.equal(
			reads(undefined, SECTION, [{ ...rows[0], ...change }])(file),
			false,
			JSON.stringify(change)
		);
	assert.equal(reads(undefined, 'layout_native_parent')(file), true);
	for (const change of [{ type: 'command' }, { id: 'x' }])
		assert.equal(
			reads(undefined, 'layout_native_parent', [{ ...MENU.layout_native_parent[0], ...change }])(
				file
			),
			false
		);
	assert.equal(reads('behavior', 'layout_native_parent')(file), false);
	assert.equal(reads('inert')(file), false, 'the choice is no inert row');
	assert.equal(reads('other')(file), false);
	assert.equal(reads(undefined, 'other', rows)(file), false);

	const TITLE = () => 'Name %s';
	/** Whether a row of the section is owned, with one argument changed. */
	const owns = (changes = {}) => {
		const own = {
			source: file,
			extension: '.lua',
			platform: 'hs',
			section: SECTION,
			row: rows[0],
			caption: TITLE,
			ownership: 'behavior',
			...changes
		};
		return layout.nativeLayoutRowOwnership(
			own.source,
			own.extension,
			own.platform,
			own.section,
			own.row,
			own.definition ?? [own.row],
			own.caption,
			own.ownership
		);
	};
	assert.equal(owns({ definition: rows }), true);
	assert.equal(owns(), true);
	const { platforms, ...nowhere } = rows[0];
	assert.deepEqual(platforms, ['hs']);
	for (const changes of [
		{ source: null },
		{ source: 'x' },
		{ extension: '.ahk' },
		{ platform: 'linux' },
		{ ownership: 'inert' },
		{ ownership: 'other' },
		{ definition: [{ ...rows[0] }] },
		{ definition: [rows[0], rows[0]] },
		{ definition: 'x' },
		{ caption: null },
		{ row: null },
		{ row: nowhere },
		{ row: { ...rows[0], platforms: ['hs', 'linux'] } },
		{ row: { ...rows[0], platforms: ['linux'] } },
		{ row: { ...rows[0], unavailable: 'grey' } },
		{ row: { ...rows[0], id: '' } },
		{ row: { ...rows[0], id: 3 } },
		{ row: { ...rows[0], type: 'command' } },
		{ row: { ...rows[0], type: 'group' } },
		{ row: { ...rows[0], more: 1 } },
		{ row: { ...rows[0], caption_getter: '' } },
		...['command', 'action', 'callback', 'handler', 'provider'].map((field) => ({
			row: { ...rows[0], [field]: 'x' }
		}))
	])
		assert.equal(owns(changes), false, JSON.stringify(Object.keys(changes)));
}

// ==============================
// ======= 4/ The startup tray =======
// ==============================

{
	const inputs = startup.startupInputs(repoPaths.REPO_ROOT, MENU);
	const rows = (own, platform = 'ahk') => [...startup.nativeStartupRows(own, platform)];
	assert.deepEqual(
		rows(inputs).map((row) => row.id),
		['suspend', 'reload', 'quit', 'startup_inert_status']
	);
	assert.ok(rows(inputs).every((row) => Object.values(MENU).some((own) => own.includes?.(row))));
	assert.deepEqual(startup.startupReaderSections(inputs), [
		'tray_startup_suspend',
		'tray_startup_inert_frame'
	]);
	for (const own of [null, {}, { ...inputs, manifest: null }, { ...inputs, manifest: [] }])
		assert.deepEqual(startup.startupReaderSections(own), []);
	for (const platform of ['hs', 'linux']) assert.deepEqual(rows(inputs, platform), []);
	for (const own of [
		null,
		{},
		{ ...inputs, generated: `${inputs.generated} ` },
		{ ...inputs, generated: 3 }
	])
		assert.deepEqual(rows(own), []);
	const policy = (change) => {
		const own = structuredClone(inputs.policy);
		change(own);
		return own;
	};
	for (const own of [
		policy((value) => value.commands.rows.reverse()),
		policy((value) => delete value.captions),
		policy((value) => (value.more = 1)),
		policy((value) => (value.commands.more = value)),
		policy((value) => (value[Symbol('s')] = 1)),
		policy((value) =>
			Object.defineProperty(value, 'captions', {
				get: () => inputs.policy.captions,
				enumerable: true
			})
		),
		Object.assign(Object.create({ a: 1 }), inputs.policy)
	])
		assert.deepEqual(rows({ ...inputs, policy: own }), []);
	const EDITS = {
		entry: [
			['#Include tray/adapters/menu.ahk', '; #Include tray/adapters/menu.ahk'],
			['#Include menu/engine/dispatcher.ahk', ''],
			['_InstallSafeBootstrapTray()', 'if false\n\t_InstallSafeBootstrapTray()']
		],
		bootstrap: [
			['return Prepared', 'return []'],
			['Callback: Commands[CommandId]', 'Callback: Commands["quit"]']
		],
		adapter: [['MenuObj.Disable(Label)', '']],
		dispatcher: [
			['#Include startup_commands.ahk', ''],
			['MenuObj.Add(ItemName, Wrapper)', 'A_TrayMenu.Add(ItemName, Wrapper)']
		],
		safe: [
			['class MenuStartupSafeCommand {', 'class MenuStartupSafeCommand {\n\tstatic Extra := 1']
		]
	};
	const { keys } = startup;
	for (const [key, edits] of Object.entries(EDITS))
		for (const [line, other] of edits) {
			const source = inputs.sources[keys[key]];
			const sources = { ...inputs.sources, [keys[key]]: edited(source, line, other) };
			assert.deepEqual(rows({ ...inputs, sources }), [], line);
		}
	for (const [line, name] of [
		['SharedStartupTrayProjection := 1', 'entry'],
		['RegisterMenuItem := 1', 'safe']
	]) {
		const sources = { ...inputs.sources, [keys[name]]: `${inputs.sources[keys[name]]}\n${line}\n` };
		assert.deepEqual(rows({ ...inputs, sources }), [], line);
	}

	const { generator } = inputs;
	assert.equal(startup.generatorHook(generator), true);
	assert.equal(startup.generatorHook(`${generator}\n// a comment\n`), true);
	for (const source of [null, 'const = 1', '']) assert.equal(startup.generatorHook(source), false);
	const dropped = [
		...generator.matchAll(
			/^(?:import .*from '(?:smol-toml|fs|(?:\.\.\/)+lib\/(?:paths|menu\/codegen-startup-tray)\.cjs)'|const (?:MANIFEST_PATH|MENU_SOURCE_PATH|OUT_PATH) =.*|build\(\)|\t(?:projectChoices|validate(?:GreyedRows|ChildTemplates|ProviderStatus)|writeFileSync|console\.log)\(.*);$/gm
		)
	];
	assert.ok(dropped.length >= 14, String(dropped.length));
	for (const { 0: line, index } of dropped)
		assert.equal(
			startup.generatorHook(generator.slice(0, index) + generator.slice(index + line.length)),
			false,
			`without ${line}`
		);
	for (const [line, other] of [
		['function build() {', 'function build(x) {'],
		['function build() {', 'async function build() {'],
		['function build() {', 'function* build() {'],
		['build();', 'build();\nbuild();'],
		['build();', 'build();\nlate();'],
		['build();', 'shared.x = 1;\nbuild();'],
		['build();', 'OUT_PATH++;\nbuild();'],
		['${OUT_PATH}', '${late()}']
	]) {
		const at = generator.lastIndexOf(line);
		assert.ok(at >= 0, line);
		assert.equal(
			startup.generatorHook(generator.slice(0, at) + other + generator.slice(at + line.length)),
			false,
			other
		);
	}
}

console.log('menu native owner routes: ok');
