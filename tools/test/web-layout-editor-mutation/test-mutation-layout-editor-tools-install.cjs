// tools/test/web-layout-editor-mutation/test-mutation-layout-editor-tools-install.cjs

/**
 * ==============================================================================
 * MODULE: Layout Editor Install and Emulate
 * DESCRIPTION:
 * The app's two ways of using a layout and its navigation layer: which buttons
 * a host gets, when they are disabled and why, the question asked first, what
 * the host receives and what the page says of its answer, from the buttons and
 * from another Studio tool's intent.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const test = require('node:test');
const { boot, plain } = require('../lib/mutation-layout-editor-page.cjs');
const { layer, openSource } = require('../lib/mutation-layout-editor-tools.cjs');

const NAV = `
[[modifiers]]
id = "navlock"
mode = "held"
keys = ["ScrollLock"]
${layer('base', [], 'KeyA = { text = "a" }')}
${layer('nav', ['navlock'], 'KeyJ = { action = "arrow_left" }')}
`;

/** A host of the app on one OS, recording what it is asked. */
function app(platform, answers = {}) {
	const got = [];
	const answer = (name) => (value) => {
		got.push([name, value]);
		return answers[name] ? answers[name]() : Promise.resolve(undefined);
	};
	const host = {
		platform,
		install: answer('install'),
		emulate: answer('emulate'),
		applyNav: answer('applyNav')
	};
	return { got, host };
}

async function exporting(host, source) {
	const page = source ? await openSource(source, { host }) : await boot({ host });
	await page.openTool('export');
	return page;
}

const hints = (page) =>
	['#le-install-hint', '#le-emulate-hint'].map((id) => (page.$(id) ? page.text(id) : null));

async function press(page, id, yes) {
	page.click(id);
	const question = page.question();
	page.answer(yes);
	await page.settle();
	return question;
}

// ================================
// ======= 1/ The buttons =========
// ================================

test('the website has no install, emulate or navigation button', async () => {
	const page = await exporting({}, NAV);
	for (const id of ['#le-install', '#le-emulate', '#le-apply-nav']) assert.equal(page.$(id), null);
	assert.deepEqual(hints(page), [null, null]);
});

test('the app offers to install and to emulate, each explained in one line', async () => {
	const page = await exporting(app('macos').host);
	assert.equal(page.text('#le-install'), 'Install on the system');
	assert.equal(page.get('#le-install').getAttribute('class'), 'primary');
	assert.equal(page.text('#le-emulate'), 'Emulate without installing');
	assert.equal(page.get('#le-install').disabled, false);
	assert.equal(page.get('#le-emulate').disabled, false);
	assert.deepEqual(hints(page), [
		page.t('layout_editor.install_hint'),
		page.t('layout_editor.emulate_hint')
	]);
	// No navigation layer: nothing to apply.
	assert.equal(page.$('#le-apply-nav'), null);
});

test('a driver that cannot take the layout, or none, disables both', async () => {
	for (const platform of ['windows', undefined]) {
		const page = await exporting(app(platform).host);
		assert.equal(page.get('#le-install').disabled, true, String(platform));
		assert.equal(page.get('#le-emulate').disabled, true, String(platform));
	}
});

// ============================
// ======= 2/ Install =========
// ============================

for (const [id, name, question, done] of [
	['#le-install', 'install', 'install_confirm', 'installed'],
	['#le-emulate', 'emulate', 'emulate_confirm', 'emulated']
]) {
	test(`${name} asks first, and a refusal of the user sends nothing`, async () => {
		const { got, host } = app('macos');
		const page = await exporting(host);
		assert.equal(await press(page, id, false), page.t(`layout_editor.${question}`));
		assert.deepEqual(got, []);
		assert.equal(page.message(), null);
	});

	test(`${name} hands the host the compiled layout and says it is done`, async () => {
		const { got, host } = app('macos');
		const page = await exporting(host);
		await press(page, id, true);
		assert.equal(got.length, 1);
		assert.equal(got[0][0], name);
		const payload = plain(got[0][1]);
		assert.equal(payload.source, page.source());
		assert.match(payload.keylayout, /<keyboard /);
		assert.equal(JSON.parse(payload.emulation).platform, 'macos');
		assert.deepEqual(page.message(), { kind: 'ok', text: page.t(`layout_editor.status.${done}`) });
	});

	test(`a host that cannot ${name} says why`, async () => {
		const { host } = app('macos', {
			[name]: () => Promise.reject({ code: 'source_platform', path: 'driver' })
		});
		const page = await exporting(host);
		await press(page, id, true);
		assert.equal(page.message().kind, 'error');
		assert.match(page.message().text, /\(driver\)$/);
	});

	test(`a layout that cannot be compiled for ${name} is not sent`, async () => {
		const { got, host } = app('macos');
		const page = await exporting(host);
		page.run(
			"LayoutSourceIO.installPayload = () => { throw { code: 'source_platform', path: 'p' }; };"
		);
		await press(page, id, true);
		assert.deepEqual(got, []);
		assert.equal(page.message().kind, 'error');
		assert.match(page.message().text, /\(p\)$/);
	});
}

test('an install that waits for the next login says so', async () => {
	const { host } = app('macos', { install: () => Promise.resolve({ pending: true }) });
	const page = await exporting(host);
	await press(page, '#le-install', true);
	assert.deepEqual(page.message(), {
		kind: 'ok',
		text: 'Layout installed; macOS turns it on at the next login.'
	});
	const later = app('macos', { install: () => Promise.resolve({ pending: false }) });
	const other = await exporting(later.host);
	await press(other, '#le-install', true);
	assert.equal(other.message().text, 'Layout installed and selected.');
});

// ====================================
// ======= 3/ Navigation layer ========
// ====================================

test('the navigation layer is applied by the host, and the page says whether it was', async () => {
	for (const [answer, kind, status] of [
		[{ applied: true }, 'ok', 'nav_applied'],
		[{ applied: false }, 'error', 'nav_not_applied'],
		[undefined, 'error', 'nav_not_applied']
	]) {
		const { got, host } = app('macos', { applyNav: () => Promise.resolve(answer) });
		const page = await exporting(host, NAV);
		assert.equal(page.text('#le-apply-nav'), 'Apply the navigation layer');
		page.click('#le-apply-nav');
		await page.settle();
		assert.equal(got[0][0], 'applyNav');
		assert.match(got[0][1], /\n\[layers\.nav\.all\]\n"KeyJ" = "arrow_left"\n/);
		assert.deepEqual(page.message(), { kind, text: page.t(`layout_editor.status.${status}`) });
	}
});

test('a navigation layer that cannot be written or applied says why', async () => {
	const failed = app('macos', {
		applyNav: () => Promise.reject({ code: 'source_platform', path: 'save' })
	});
	const page = await exporting(failed.host, NAV);
	page.click('#le-apply-nav');
	await page.settle();
	assert.match(page.message().text, /\(save\)$/);
	const { got, host } = app('macos');
	const other = await exporting(host, NAV);
	other.run(
		"LayoutSourceIO.navLayerFile = () => { throw { code: 'source_platform', path: 'write' }; };"
	);
	other.click('#le-apply-nav');
	await other.settle();
	assert.deepEqual(got, []);
	assert.equal(other.message().kind, 'error');
	assert.match(other.message().text, /\(write\)$/);
});

// ============================================
// ======= 4/ Asked by another tool ===========
// ============================================

async function asked(host, intent) {
	const page = await boot({ host });
	const layout = page.run(
		'LAYOUT_ANALYSIS_PANEL.layoutFromEditorDoc(window.layoutEditor.current())'
	);
	await page.editor.openLayout(layout, intent);
	await page.settle();
	return page;
}

test('an install or emulation asked by another tool asks the user, then runs', async () => {
	for (const action of ['install', 'emulate']) {
		const { got, host } = app('macos');
		const page = await asked(host, { action });
		assert.equal(page.question(), page.t(`layout_editor.${action}_confirm`));
		page.answer(true);
		await page.settle();
		assert.equal(got[0][0], action);
	}
});

test('a driver that cannot take the layout says its reason, or that it cannot', async () => {
	for (const action of ['install', 'emulate']) {
		const windows = await asked(app('windows').host, { action });
		assert.equal(windows.question(), null);
		assert.deepEqual(windows.message(), {
			kind: 'error',
			text: 'This export is not written yet.'
		});
		const nowhere = await asked(app(undefined).host, { action });
		assert.equal(nowhere.question(), null);
		assert.deepEqual(nowhere.message(), {
			kind: 'error',
			text: nowhere.t('layout_editor.export.driver_unavailable')
		});
	}
});

test('a reason the catalog does not word is told as a refusal of that code', async () => {
	const { host } = app('macos');
	const page = await boot({ host });
	page.run(`LayoutSourceIO.capabilities = () => [
		{ target: 'driver_macos', status: 'unavailable', reason: 'source_platform' }];`);
	await page.openTool('export');
	const cell = page.$$('#le-report td')[2];
	assert.ok(cell.textContent.length > 0);
	assert.notEqual(cell.textContent, 'layout_editor.reason.source_platform');
	assert.notEqual(cell.textContent, 'source_platform');
});

test('a row without a reason that cannot be used says the driver cannot', async () => {
	const { host } = app('macos');
	const page = await boot({ host });
	page.run(
		"LayoutSourceIO.capabilities = () => [{ target: 'driver_macos', status: 'unavailable' }];"
	);
	const layout = page.run(
		'LAYOUT_ANALYSIS_PANEL.layoutFromEditorDoc(window.layoutEditor.current())'
	);
	for (const action of ['install', 'emulate']) {
		await page.editor.openLayout(layout, { action });
		await page.settle();
		assert.equal(page.message().text, page.t('layout_editor.export.driver_unavailable'), action);
	}
});

test('a page that cannot install or emulate says so', async () => {
	for (const [action, key] of [
		['install', 'no_install'],
		['emulate', 'no_emulate']
	]) {
		const page = await asked({}, { action });
		assert.deepEqual(page.message(), {
			kind: 'error',
			text: page.t(`layout_editor.export.${key}`)
		});
	}
});

test('a download asked by another tool is made, or its format said unavailable', async () => {
	const page = await asked({}, { action: 'download', format: 'macos_iso' });
	assert.equal(page.downloads.length, 1);
	assert.match(page.downloads[0].name, /\.keylayout$/);
	assert.equal(page.get('#le-export-format').value, 'macos_iso');
	const none = await asked({ saveBinary: undefined }, { action: 'download', format: 'xkb' });
	assert.equal(none.downloads.length, 0);
	assert.equal(
		none.message().text,
		none.t('layout_editor.export.unavailable', { format: 'Linux XKB files (.zip)' })
	);
});

test('an action asked for a layout that cannot be reported runs nothing and says why', async () => {
	const { got, host } = app('macos');
	const page = await boot({ host });
	const layout = page.run(
		'LAYOUT_ANALYSIS_PANEL.layoutFromEditorDoc(window.layoutEditor.current())'
	);
	page.run("LayoutSourceIO.capabilities = () => { throw { code: 'source_platform' }; };");
	await page.editor.openLayout(layout, { action: 'install' });
	await page.settle();
	assert.equal(page.tabs().length, 2);
	assert.equal(page.get('.le-export p').getAttribute('class'), 'le-message error');
	assert.equal(page.question(), null);
	assert.equal(page.message(), null);
	assert.deepEqual(got, []);
});
