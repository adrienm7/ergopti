// tools/test/web-layout-editor-mutation/test-mutation-layout-editor-tools-export.cjs

/**
 * ==============================================================================
 * MODULE: Layout Editor Export Downloads
 * DESCRIPTION:
 * The « Export and downloads » tool: the report of what each target takes, the
 * formats each host can produce, the file each one saves, what it says it
 * could not hold, and why a download failed.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const test = require('node:test');
const { boot } = require('../lib/mutation-layout-editor-page.cjs');
const { layer, openSource } = require('../lib/mutation-layout-editor-tools.cjs');

const ALL = [
	'toml',
	'macos_bundle',
	'macos_iso',
	'macos_ansi',
	'xkb',
	'klc',
	'dll',
	'kla',
	'kalamine',
	'dof',
	'genkey',
	'cmini'
];
const RICH = `
[keys.KeyS]
shortcut_key = "KeyQ"

[[shortcuts]]
key = "KeyA"
modifiers = ["control"]
send_key = "KeyB"
send_modifiers = ["control"]

[[modifiers]]
id = "navlock"
mode = "held"
keys = ["ScrollLock"]
${layer('base', [], 'KeyA = { text = "a" }')}
${layer('nav', ['navlock'], 'KeyJ = { action = "arrow_left" }')}
`;

async function exporting(options) {
	const page = await boot(options);
	await page.openTool('export');
	return page;
}

const formats = (page) => Array.from(page.get('#le-export-format').options, (o) => o.value);

/** Downloads one format and returns its file once the page has said something. */
async function download(page, format) {
	const before = page.downloads.length;
	page.choose('#le-export-format', format);
	page.click('#le-export-download');
	await page.until(() => page.downloads.length > before);
	await page.settle();
	return page.downloads[page.downloads.length - 1];
}

async function refused(page, format) {
	page.choose('#le-export-format', format);
	page.click('#le-export-download');
	await page.until(() => page.message() && page.message().kind === 'error');
	assert.deepEqual(page.downloads, [], format);
	return page.message().text;
}

// ============================
// ======= 1/ Report ==========
// ============================

const rows = (page) =>
	page.$$('#le-report tr').map((row) => ({
		target: row.getAttribute('data-target'),
		cells: Array.from(row.querySelectorAll('td'), (cell) => cell.textContent),
		status: row.querySelectorAll('td')[1].getAttribute('class')
	}));

test('the report says for each target whether it takes the layout, and why not', async () => {
	const page = await exporting();
	const report = rows(page);
	assert.deepEqual(report[0], {
		target: 'macos',
		cells: ['macOS layout', 'Available', ''],
		status: 'le-status native'
	});
	assert.deepEqual(report[1], {
		target: 'linux',
		cells: [
			'Linux XKB',
			'Not yet',
			'Generated on download from the website editor, or by the repository tool.'
		],
		status: 'le-status unavailable'
	});
	assert.equal(page.text('#le-export h2'), 'Export');
	assert.equal(page.$('#le-export-shortcuts'), null);
});

test('what a target leaves out is counted and listed by its path and reason', async () => {
	const page = await openSource(RICH);
	await page.openTool('export');
	const macos = page.get('#le-report tr[data-target="macos"]');
	assert.equal(
		macos.querySelector('summary').textContent,
		page.t('layout_editor.export.omitted', { count: 4 })
	);
	assert.equal(
		macos.querySelector('li').textContent,
		'modifiers.navlock: custom_modifier_not_in_keylayout'
	);
	assert.equal(macos.querySelectorAll('li').length, 4);
});

test('the shortcut overrides are counted, with the targets that cannot hold them', async () => {
	const page = await openSource(RICH);
	await page.openTool('export');
	assert.equal(
		page.text('#le-export-shortcuts'),
		page.t('layout_editor.shortcut.export_partial', { count: 2, targets: 'macOS layout' })
	);
});

test('a report of its own reasons is shown as told, naming every target that drops shortcuts', async () => {
	const page = await openSource(RICH);
	page.run(`LayoutSourceIO.capabilities = () => [
		{ target: 'macos', status: 'partial', reason: 'exporter_not_implemented',
			omitted: [{ path: 'keys.KeyS.shortcut_key', reason: 'x' }] },
		{ target: 'linux', status: 'partial', reason: 'source_platform',
			omitted: [{ path: 'shortcuts.KeyA', reason: 'y' }] },
		{ target: 'windows', status: 'partial',
			omitted: [{ path: 'keys.KeyS.shortcut_key.more', reason: 'z' },
				{ path: 'old.shortcuts.KeyA', reason: 'z' }] },
		{ target: 'web', status: 'native' }
	];`);
	await page.openTool('export');
	const cells = rows(page).map((row) => row.cells[2]);
	assert.ok(cells[0].startsWith('This export is not written yet.'), cells[0]);
	assert.equal(cells[3], '');
	assert.equal(
		page.text('#le-export-shortcuts'),
		page.t('layout_editor.shortcut.export_partial', {
			count: 2,
			targets: 'macOS layout, Linux XKB'
		})
	);
	page.run('LayoutSourceIO.capabilities = () => [];');
	page.editor.render();
	assert.equal(
		page.text('#le-export-shortcuts'),
		page.t('layout_editor.shortcut.export_all', { count: 2 })
	);
});

test('a source that cannot be reported says why instead of the tool', async () => {
	const page = await exporting();
	page.run("LayoutSourceIO.capabilities = () => { throw { code: 'source_platform' }; };");
	page.editor.render();
	assert.equal(page.$('#le-report'), null);
	assert.equal(page.get('.le-export p').getAttribute('class'), 'le-message error');
	assert.ok(page.text('.le-export p').length > 0);
});

// ============================
// ======= 2/ Offers ==========
// ============================

test('the website offers every format, the TOML source first', async () => {
	const page = await exporting();
	assert.deepEqual(formats(page), ALL);
	assert.equal(page.get('#le-export-format').value, 'toml');
	assert.equal(page.get('#le-export-format').options[0].textContent, 'Ergopti source (.toml)');
	assert.equal(page.text('#le-export-download'), 'Download');
});

test('a host that cannot save bytes is offered only the text files', async () => {
	const page = await exporting({ host: { saveBinary: undefined } });
	assert.deepEqual(formats(page), [
		'toml',
		'macos_iso',
		'macos_ansi',
		'kla',
		'kalamine',
		'dof',
		'genkey',
		'cmini'
	]);
});

test('a host without converters says the XKB and KLC files come from the website', async () => {
	const page = await exporting({ host: { exportAssets: undefined, setupStub: undefined } });
	const offered = formats(page);
	assert.equal(offered.includes('xkb'), false);
	assert.equal(offered.includes('klc'), false);
	assert.equal(offered.includes('dll'), false);
	assert.ok(
		page
			.$$('#le-export .le-note')
			.some((note) => note.textContent === page.t('layout_editor.export.targets_note'))
	);
	const website = await exporting();
	assert.equal(
		website
			.$$('#le-export .le-note')
			.some((note) => note.textContent === website.t('layout_editor.export.targets_note')),
		false
	);
});

test('the navigation layer is offered only by a layout that has one', async () => {
	const page = await openSource(RICH);
	await page.openTool('export');
	assert.deepEqual(formats(page), [...ALL, 'nav']);
	const file = await download(page, 'nav');
	assert.equal(file.name, 'layers.toml');
	assert.equal(file.blob.type, 'application/toml;charset=utf-8');
	assert.match(await file.text(), /\n\[layers\.nav\.all\]\n"KeyJ" = "arrow_left"\n/);
});

test('a navigation layer that cannot be written says why', async () => {
	const page = await openSource(RICH);
	await page.openTool('export');
	page.run(
		"LayoutSourceIO.navLayerFile = () => { throw { code: 'source_platform', path: 'nav' }; };"
	);
	assert.match(await refused(page, 'nav'), /\(nav\)$/);
});

test('a macOS file this layout cannot make is not offered, the others are', async () => {
	const page = await exporting();
	page.run(`const make = LayoutSourceIO.macosDownload;
		LayoutSourceIO.macosDownload = (doc, variant) => {
			if (variant === 'iso') throw new Error('refused');
			return make(doc, variant);
		};`);
	page.editor.render();
	assert.deepEqual(
		formats(page),
		ALL.filter((id) => id !== 'macos_iso')
	);
});

test('the chosen format is remembered by this browser', async () => {
	const page = await exporting();
	page.choose('#le-export-format', 'genkey');
	const again = await exporting({ storage: page.env.storage });
	assert.equal(again.get('#le-export-format').value, 'genkey');
	const without = await exporting({
		storage: page.env.storage,
		host: { saveBinary: undefined, saveFile: () => {} }
	});
	assert.equal(without.get('#le-export-format').value, 'genkey');
});

// =============================
// ======= 3/ Downloads ========
// =============================

test('each format saves its file under its name and type', async () => {
	const page = await exporting();
	const expected = {
		macos_bundle: ['ergopti_custom.bundle.zip', 'application/zip'],
		macos_iso: ['ergopti_custom.keylayout', 'application/xml;charset=utf-8'],
		macos_ansi: ['ergopti_custom_ansi.keylayout', 'application/xml;charset=utf-8'],
		xkb: ['ergopti_custom_xkb.zip', 'application/zip']
	};
	for (const [format, [name, type]] of Object.entries(expected)) {
		const file = await download(page, format);
		assert.deepEqual([file.name, file.blob.type], [name, type], format);
		assert.deepEqual(page.message(), { kind: 'ok', text: `${name} saved.` }, format);
	}
});

test('a file of another program says what it could not hold', async () => {
	const page = await exporting();
	const expected = {
		kla: ['ergopti_custom.kla.json', 'application/json', 19],
		kalamine: ['ergopti_custom.kalamine.toml', 'application/toml', 18],
		dof: ['ergopti_custom.dof', 'application/json', 16],
		genkey: ['ergopti_custom.genkey.txt', 'text/plain', 5],
		cmini: ['ergopti_custom.cmini.json', 'application/json', 5]
	};
	for (const [format, [name, type, count]] of Object.entries(expected)) {
		const file = await download(page, format);
		assert.deepEqual([file.name, file.blob.type], [name, type], format);
		assert.ok((await file.bytes()).length > 100, format);
		const said = page.message();
		assert.equal(said.kind, 'ok');
		const start = page.t('layout_editor.status.saved_partial', { name, count, list: '' });
		assert.ok(said.text.startsWith(start.slice(0, -1)), said.text);
		assert.ok(said.text.includes('dead key s2_currency') || said.text.includes('dead key s3'));
	}
});

test('a file that holds everything is just said saved, through saveFile without saveBinary', async () => {
	const saved = [];
	// Kalamine holds these two levels whole: nothing is left out.
	const levels = [
		layer('base', [], 'KeyA = { text = "a" }'),
		layer('shift', ['shift'], 'KeyA = { text = "A" }')
	];
	const page = await openSource(levels.join(''), {
		host: { saveBinary: undefined, saveFile: (...args) => void saved.push(args) }
	});
	await page.openTool('export');
	page.choose('#le-export-format', 'kalamine');
	page.click('#le-export-download');
	await page.settle();
	assert.equal(saved.length, 1);
	assert.equal(saved[0][0], 'bench.kalamine.toml');
	assert.equal(typeof saved[0][1], 'string');
	assert.equal(saved[0][2], 'application/toml');
	assert.deepEqual(page.message(), { kind: 'ok', text: 'bench.kalamine.toml saved.' });
});

test('the Windows files need the .klc identification and say so', async () => {
	const page = await exporting();
	assert.match(
		await refused(page, 'klc'),
		/exports\.windows requires locale, layout_id and dll_name/
	);
	const other = await exporting();
	assert.match(await refused(other, 'dll'), /\(exports\.windows\)$/);
});

test('with its identification the .klc and the Windows package are saved', async () => {
	const page = await boot();
	await page.openTool('windows');
	page.type('#le-win-locale', 'fr-FR');
	page.type('#le-win-layout-id', '0000040c');
	page.type('#le-win-dll-name', 'kbdmine');
	page.click('#le-win-klc-apply');
	await page.openTool('export');
	const klc = await download(page, 'klc');
	assert.match(klc.name, /\.klc$/);
	assert.equal(klc.blob.type, 'application/octet-stream');
	assert.deepEqual(page.message(), { kind: 'ok', text: `${klc.name} saved.` });
	const dll = await download(page, 'dll');
	assert.match(dll.name, /\.zip$/);
	assert.equal(dll.blob.type, 'application/zip');
	assert.deepEqual(page.message(), { kind: 'ok', text: `${dll.name} saved.` });
});

// ============================
// ======= 4/ Failures ========
// ============================

const fails = () => Promise.reject({ code: 'export_assets_unavailable', path: 'there' });

test('a host that cannot save, or load its converters, is said', async () => {
	for (const [host, format] of [
		[{ saveBinary: fails }, 'macos_bundle'],
		[{ saveBinary: fails }, 'kla'],
		[{ saveBinary: fails }, 'xkb'],
		[{ exportAssets: fails }, 'xkb'],
		[{ setupStub: fails }, 'dll']
	]) {
		const page = await exporting({ host });
		assert.match(await refused(page, format), /\(there\)$/, format);
	}
});

test('a file that cannot be written from this layout is said', async () => {
	const page = await exporting();
	page.run(
		"LAYOUT_ANALYSIS_PANEL.layoutFromEditorDoc = () => { throw { code: 'source_platform', path: 'kla' }; };"
	);
	assert.match(await refused(page, 'kla'), /\(kla\)$/);
});

// ====================================
// ======= 5/ Imported keylayout ======
// ====================================

test('an imported .keylayout offers its source and its own file only', async () => {
	const source = await exporting();
	const bytes = await (await download(source, 'macos_ansi')).text();
	const page = await boot();
	await page.openFile('mine.keylayout', bytes);
	await page.openTool('export');
	// No bundle, no other program's file, no Windows package: the XML is kept as it is.
	assert.deepEqual(formats(page), ['toml', 'macos_iso', 'xkb', 'klc']);
	const file = await download(page, 'macos_iso');
	assert.match(file.name, /\.keylayout$/);
	assert.equal(await file.text(), bytes);
});
