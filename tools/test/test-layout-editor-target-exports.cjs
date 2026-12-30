// tools/test/test-layout-editor-target-exports.cjs

/**
 * ==============================================================================
 * MODULE: Layout Editor XKB and KLC Export Tests
 * DESCRIPTION:
 * Loads the layout editor's scripts in a vm context in the order index.html
 * loads them, with the vendored fengari VM, the shared Lua export adapter and
 * the generated KLC generator the site loads on demand, and checks that the
 * page's Linux XKB archive and Windows .klc equal, byte for byte, what the
 * repository tool writes (`export-xkb`, `export-klc`) for the corpus fixture
 * and a registry layout, refusals included. The app's layout editor window
 * loads the same scripts with the generated export data
 * (_generated/export_assets.js) in place of the site's fetches; its downloads
 * are checked to be the same bytes. The macOS and Linux windows run the
 * export adapter with the host's own Lua (lua_export, export_step.lua); the
 * files built through that path are checked to be the site's bytes too.
 * ==============================================================================
 */

'use strict';

const { HANG_BOUND_MS } = require('./lib/hang-bound.cjs');
const { hostUse } = require('./lib/lua-host-use.cjs');
const { generator } = require('../lib/layouts/generator.cjs');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');
const { spawnSync } = require('node:child_process');
const { REPO_ROOT, shared } = require('../lib/paths.cjs');
const { loadLayoutSource } = require('../lib/layouts/layout-source.cjs');
const { exportXkb } = require('../lib/layouts/layout-source-xkb.cjs');
const { exportKlc } = require('../lib/layouts/layout-source-klc.cjs');
const klcCodegen = require('../codegen/layouts/codegen-layout-editor-klc-js.cjs');
const assetsCodegen = require('../codegen/layouts/codegen-layout-editor-export-assets-js.cjs');

const UI = shared('ui');
const XKB_DATA = path.join(
	REPO_ROOT,
	'packages',
	'layout',
	'generator',
	'src',
	'linux',
	'xkb_generation',
	'data'
);
// The scripts the site loads on demand, after the page's own.
const ON_DEMAND = ['vendor/fengari-web.js', 'layout_editor/_generated/klc_generator.js'];

/** The page's scripts as index.html lists them, then the on-demand ones. */
function loadPage() {
	const html = fs.readFileSync(path.join(UI, 'layout_editor', 'index.html'), 'utf8');
	const scripts = [...html.matchAll(/<script src="([^"]+)"/g)]
		// index.html names its scripts by URL: compare them with '/' on every OS.
		.map((m) =>
			path
				.relative(UI, path.resolve(path.join(UI, 'layout_editor'), m[1]))
				.split(path.sep)
				.join('/')
		)
		.filter(
			(file) =>
				![
					'i18n.js',
					// The site's chosen theme: a page concern, no export reads it.
					'theme_choice.js',
					// The visitor's display preferences: also a page concern.
					'a11y_prefs.js',
					// The live analysis panel: page UI that listens on the document
					// from its load (the app's keystats tables); no export reads it.
					'layout_analysis/analysis_panel.js',
					'layout_editor/editor_view.js',
					'layout_editor/editor_page.js',
					'layout_editor/standalone.js'
				].includes(file)
		);
	for (const needed of ['layout_composer/target_export.js', 'layout_editor/lua_runner.js'])
		assert(scripts.includes(needed), `index.html loads ${needed}`);
	const context = vm.createContext({ TextEncoder });
	// fengari-web's UMD wrapper reads the page's `window`.
	context.window = context;
	for (const file of scripts.concat(ON_DEMAND)) {
		const text = fs
			.readFileSync(path.join(UI, file), 'utf8')
			.replace(
				/^const (LAYOUT_COMPOSER_DATA|LAYER_EDITOR_DATA|LAYOUT_SOURCE_TABLES) =/m,
				'var $1 ='
			);
		vm.runInContext(text, context, { filename: file });
	}
	return vm.runInContext(
		'({ IO: LayoutSourceIO, Lua: LayoutLuaRunner, generator: LayoutKlcGenerator, fengari: LayoutLuaRunner.loadedVm(globalThis) })',
		context
	);
}

const page = loadPage();
const luaSources = Object.fromEntries(
	page.Lua.MODULES.map((name) => [name, fs.readFileSync(shared(page.Lua.modulePath(name)), 'utf8')])
);
const assets = {
	lua: page.Lua.create(page.fengari, luaSources),
	keysyms: JSON.parse(fs.readFileSync(path.join(XKB_DATA, 'key_sym.json'), 'utf8')),
	template: fs.readFileSync(path.join(XKB_DATA, 'xkb_symbols.txt'), 'utf8'),
	types: fs.readFileSync(path.join(XKB_DATA, 'xkb_types.txt'), 'utf8'),
	generator: page.generator
};
const Source = loadLayoutSource();
const clone = (value) => JSON.parse(JSON.stringify(value));
const fixture = Source.read(
	fs.readFileSync(shared('tests', 'corpus', 'layouts', 'source', 'source.toml'), 'utf8')
);
const registryXml = (id) =>
	fs.readFileSync(
		path.join(
			REPO_ROOT,
			'packages',
			'layout',
			'layouts',
			'catalog',
			'common',
			id,
			`${id}.keylayout`
		),
		'utf8'
	);
// The page validates its own documents: give it a copy made in its realm.
const pageDoc = (document) => {
	const parsed = page.IO.parse(Source.write(document));
	assert(parsed.ok, 'the page reads the source the tool writes');
	return parsed.doc;
};
let checks = 0;

/** The page's XKB archive holds the tool's files, byte for byte, under one folder. */
async function sameXkb(document, label) {
	const tool = exportXkb(document);
	const archive = await page.IO.xkbArchive(pageDoc(document), assets);
	assert.deepEqual(
		clone(archive.files.map((file) => file.path)),
		[...tool.files.keys()],
		`${label}: same file tree`
	);
	for (const file of archive.files)
		assert.equal(file.text, tool.files.get(file.path), `${label}: ${file.path}`);
	const text = Buffer.from(archive.bytes).toString('latin1');
	for (const file of archive.files)
		assert(text.includes(`${tool.report.name}_xkb/${file.path}`), `${label}: zipped ${file.path}`);
	assert.equal(archive.filename, `${tool.report.name}_xkb.zip`);
	checks++;
}

/** The page's .klc bytes are the tool's. */
async function sameKlc(document, label) {
	const tool = exportKlc(document);
	const name = `${document.exports.windows.dll_name}.klc`;
	const file = await page.IO.klcFile(pageDoc(document), assets);
	assert.equal(file.filename, name);
	assert(Buffer.from(file.bytes).equals(Buffer.from(tool.files.get(name))), `${label}: KLC bytes`);
	assert.deepEqual(
		clone(file.report),
		JSON.parse(tool.files.get('export.json')),
		`${label}: report`
	);
	checks++;
}

/**
 * One export step through the app hosts' path: the shared bridge's lua_export
 * and export_step.lua, under the Lua the tool runs (as Hammerspoon's 5.4).
 * @param {'read'|'xkb'} step
 * @param {object} input
 * @returns {object}
 */
function hostStep(step, input) {
	const result = spawnSync(
		'lua',
		[path.join(REPO_ROOT, 'tools', 'lib', 'layouts/layout_export_host_step.lua'), shared(), step],
		{
			encoding: 'utf8',
			input: JSON.stringify(input),
			timeout: HANG_BOUND_MS,
			maxBuffer: 32 * 1024 * 1024
		}
	);
	if (result.error) throw new Error(`host export step: ${result.error.message}`);
	if (result.status !== 0) throw new Error(`host export step: ${result.stderr.trim()}`);
	return JSON.parse(result.stdout);
}

// The Windows driver's export step (windows/platform/script_native/lua_host.c): the
// committed executable on Windows once its identity is committed beside it, or a
// local build named by ERGOPTI_LUA_EXPORT_HOST (tools/build/build-lua-export-host.cjs).
const WINDOWS_VENDOR = path.join(REPO_ROOT, 'apps', 'ergoptia', 'src', 'windows', 'vendor');
const WINDOWS_HOST_IDENTITY = path.join(WINDOWS_VENDOR, 'ergopti_lua_export.json');
function windowsHostExecutable() {
	if (process.env.ERGOPTI_LUA_EXPORT_HOST) return process.env.ERGOPTI_LUA_EXPORT_HOST;
	if (process.platform === 'win32' && fs.existsSync(WINDOWS_HOST_IDENTITY))
		return path.join(WINDOWS_VENDOR, 'ergopti_lua_export.exe');
	return null;
}

/**
 * One export step through the Windows driver's host executable, as the
 * AutoHotkey host runs it: the shared folder, the step and a file holding the
 * input in argv (its process runner has no stdin), the result's JSON on stdout.
 * @param {string} executable
 * @param {'read'|'xkb'} step
 * @param {object} input
 * @returns {object}
 */
function windowsHostStep(executable, step, input) {
	const folder = fs.mkdtempSync(path.join(require('node:os').tmpdir(), 'ergopti-lua-export-'));
	try {
		const inputFile = path.join(folder, 'input.json');
		fs.writeFileSync(inputFile, JSON.stringify(input));
		const result = spawnSync(
			executable,
			[...hostUse(executable, 'export'), shared(), step, inputFile],
			{
				encoding: 'utf8',
				timeout: HANG_BOUND_MS,
				maxBuffer: 32 * 1024 * 1024
			}
		);
		if (result.error) throw new Error(`Windows export host: ${result.error.message}`);
		// A refusal is one « code<TAB>detail » line on stdout with a non-zero exit code.
		if (result.status !== 0) throw new Error(`Windows export host: ${result.stdout.trim()}`);
		return JSON.parse(result.stdout);
	} finally {
		fs.rmSync(folder, { recursive: true, force: true });
	}
}

async function main() {
	// The generated KLC generator is the tool's module, wrapped verbatim.
	assert.equal(fs.readFileSync(klcCodegen.OUT_PATH, 'utf8'), klcCodegen.buildSource());
	assert.deepEqual(
		Object.keys(page.generator),
		Object.keys(generator('windows-keyboard-layout.cjs'))
	);
	checks++;

	// The corpus fixture: XKB equal; KLC refused by both with the same reason.
	await sameXkb(fixture, 'fixture');
	{
		let toolReason = null;
		try {
			exportKlc(fixture);
		} catch (error) {
			toolReason = error.message;
		}
		assert(toolReason, 'the tool refuses the fixture KLC');
		await assert.rejects(
			() => page.IO.klcFile(pageDoc(fixture), assets),
			(error) => error.code === 'target_export_refused' && error.path === toolReason
		);
		checks++;
	}

	// A key's shortcut_key: the page carries it as the tool does, on both targets.
	{
		const shortcutKeys = Source.read(
			fs.readFileSync(shared('tests', 'corpus', 'layouts', 'source', 'shortcut_keys.toml'), 'utf8')
		);
		await sameXkb(shortcutKeys, 'shortcut keys');
		await sameKlc(shortcutKeys, 'shortcut keys');
	}

	// A registry layout, preserved and structured, both targets.
	{
		const windows = { locale: 'fr-FR', layout_id: '0000040c', dll_name: 'kbdergo' };
		const preserved = Source.importKeylayout(registryXml('ergopti'), 'ergopti', 'iso');
		preserved.exports = { windows };
		const structured = clone(Source.importStructured(registryXml('ergopti'), 'ergopti', 'iso'));
		structured.exports.windows = windows;
		await sameXkb(preserved, 'ergopti preserved');
		await sameXkb(structured, 'ergopti structured');
		await sameKlc(preserved, 'ergopti preserved');
		await sameKlc(structured, 'ergopti structured');

		// The macOS and Linux windows: the host's Lua builds the site's bytes, the
		// preserved import's KLC included (its .keylayout is read by the host).
		const viaHost = {
			...assets,
			lua: { call: (step, input) => Promise.resolve(hostStep(step, input)) }
		};
		const executable = windowsHostExecutable();
		const hosts = [['host', viaHost]];
		if (executable !== null)
			hosts.push([
				'Windows host',
				{
					...assets,
					lua: {
						call: (step, input) => Promise.resolve(windowsHostStep(executable, step, input))
					}
				}
			]);
		const shortcutKeys = Source.read(
			fs.readFileSync(shared('tests', 'corpus', 'layouts', 'source', 'shortcut_keys.toml'), 'utf8')
		);
		for (const [document, label] of [
			[preserved, 'ergopti preserved'],
			[structured, 'ergopti structured'],
			[shortcutKeys, 'shortcut keys']
		]) {
			const site = await page.IO.xkbArchive(pageDoc(document), assets);
			const siteKlc = await page.IO.klcFile(pageDoc(document), assets);
			for (const [kind, via] of hosts) {
				const host = await page.IO.xkbArchive(pageDoc(document), via);
				assert(
					Buffer.from(host.bytes).equals(Buffer.from(site.bytes)),
					`${label}: ${kind} XKB bytes`
				);
				const hostKlc = await page.IO.klcFile(pageDoc(document), via);
				assert(
					Buffer.from(hostKlc.bytes).equals(Buffer.from(siteKlc.bytes)),
					`${label}: ${kind} KLC bytes`
				);
			}
		}
		if (executable !== null) console.log(`  Windows export host checked: ${executable}`);
		checks++;
	}

	// The direct compilers' extra levels: XKB's fifth level, KLC's Kana and Roya bits.
	{
		const direct = Source.read(
			fs.readFileSync(shared('tests', 'corpus', 'layouts', 'source', 'direct_levels.toml'), 'utf8')
		);
		await sameXkb(direct, 'direct levels');
		await sameKlc(direct, 'direct levels');
	}

	// The app's editor window: every script it needs is a static tag, and the shipped
	// export data builds what the site's fetched files build, byte for byte.
	{
		assert.equal(fs.readFileSync(assetsCodegen.OUT_PATH, 'utf8'), assetsCodegen.buildSource());
		const html = fs.readFileSync(path.join(UI, 'layout_editor_window', 'index.html'), 'utf8');
		const tags = [...html.matchAll(/<script src="([^"]+)"/g)].map((m) =>
			path
				.relative(UI, path.resolve(path.join(UI, 'layout_editor_window'), m[1]))
				.split(path.sep)
				.join('/')
		);
		for (const needed of [
			'layout_composer/target_export.js',
			'layout_editor/lua_runner.js',
			...ON_DEMAND,
			'layout_editor/_generated/export_assets.js'
		])
			assert(tags.includes(needed), `the editor window loads ${needed}`);
		const context = vm.createContext({ TextEncoder });
		context.window = context;
		for (const file of [
			'layout_editor/lua_runner.js',
			...ON_DEMAND,
			'layout_editor/_generated/export_assets.js'
		])
			vm.runInContext(fs.readFileSync(path.join(UI, file), 'utf8'), context, { filename: file });
		const shipped = vm.runInContext(
			'LayoutLuaRunner.assets(window, LayoutExportAssetData, LayoutKlcGenerator)',
			context
		);
		assert.deepEqual(clone(shipped.keysyms), clone(assets.keysyms));
		assert.equal(shipped.template, assets.template);
		assert.equal(shipped.types, assets.types);
		const windows = { locale: 'fr-FR', layout_id: '0000040c', dll_name: 'kbdergo' };
		const structured = clone(Source.importStructured(registryXml('ergopti'), 'ergopti', 'iso'));
		structured.exports.windows = windows;
		const mixed = { ...shipped, generator: page.generator };
		const viaSite = await page.IO.xkbArchive(pageDoc(structured), assets);
		const viaApp = await page.IO.xkbArchive(pageDoc(structured), mixed);
		assert(
			Buffer.from(viaApp.bytes).equals(Buffer.from(viaSite.bytes)),
			'the app builds the site XKB archive'
		);
		const klcSite = await page.IO.klcFile(pageDoc(structured), assets);
		const klcApp = await page.IO.klcFile(pageDoc(structured), mixed);
		assert(
			Buffer.from(klcApp.bytes).equals(Buffer.from(klcSite.bytes)),
			'the app builds the site KLC'
		);
		checks++;
	}

	// A Lua refusal reaches the page as the tool's reason.
	{
		const read = assets.lua.call('read', { xml: '<keyboard/>' });
		assert.equal(read.ok, false);
		assert.equal(typeof read.reason, 'string');
		// The host passes the adapter's refusal on as it is.
		assert.deepEqual(
			hostStep('read', { xml: '<keyboard/>' }),
			clone(read),
			'the host refuses as the page'
		);
		checks++;
	}

	console.log(
		`[OK] layout editor target exports: ${checks} checks (XKB and KLC byte equality with the tool and through the host's Lua, refusals)`
	);
}

main().catch((error) => {
	console.error(error);
	process.exit(1);
});
