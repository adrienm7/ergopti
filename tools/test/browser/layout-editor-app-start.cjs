// tools/test/browser/layout-editor-app-start.cjs

/**
 * ==============================================================================
 * MODULE: Layout Editor In The App — Start From
 * DESCRIPTION:
 * Opens the app's editor window with a recording host and exercises its
 * « Start from » panel: the sources this editor saved in the app.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');

const { fillCatalogue } = require('../../lib/product/products.cjs');
const { shared } = require('../../lib/paths.cjs');

const SOURCE_FIXTURE = shared('tests', 'corpus', 'layouts', 'source', 'source.toml');

/**
 * A page of the app's editor window, not opened yet: its messages are kept in
 * window.__posted and its errors in the list.
 * @param {import('playwright').Browser} browser
 * @param {Object} strings - The page's language.
 * @returns {Promise<{page: import('playwright').Page, errors: string[]}>}
 */
async function newRecordedPage(browser, strings) {
	const page = await browser.newPage({ viewport: { width: 1280, height: 900 } });
	const errors = [];
	page.on('pageerror', (error) => errors.push(error.message));
	await page.addInitScript((strings) => {
		window._i18n_strings = strings;
		window.__posted = [];
		window.webkit = {
			messageHandlers: {
				layout_editor_window_bridge: { postMessage: (payload) => window.__posted.push(payload) }
			}
		};
	}, strings);
	return { page, errors };
}

/**
 * Opens the app's editor window on an empty start.
 * @param {import('playwright').Browser} browser
 * @param {string} origin
 * @param {Object} strings - The page's language.
 * @param {Object} abilities - What the host offers, beside the platform.
 * @returns {Promise<{page: import('playwright').Page, errors: string[]}>}
 */
async function openAppWindow(browser, origin, strings, abilities) {
	const { page, errors } = await newRecordedPage(browser, strings);
	await page.goto(`${origin}/ui/layout_editor_window/index.html`);
	await page.evaluate(
		(abilities) => window.initData({ strings: {}, state: { platform: 'linux' }, ...abilities }),
		abilities
	);
	await page.evaluate(() => window.sourceData({ text: null, folder: 'layout_sources/' }));
	await page.waitForSelector('#layout-editor #le-board');
	await page.waitForFunction(() => window.__posted.some((p) => p.action === 'composer_open'));
	return { page, errors };
}

/**
 * (saved-in-start-from) In the app, « Start from » lists first the sources
 * this editor saved there and opens one as itself, so the next save updates
 * it; before, only « Open » reached them. A refusal of the host is said and
 * keeps the document.
 * @param {import('playwright').Browser} browser
 * @param {string} origin
 */
async function exerciseStartSavedInApp(browser, origin) {
	const strings = fillCatalogue(
		JSON.parse(fs.readFileSync(shared('core', 'i18n', 'data', 'locales', 'en.json'), 'utf8'))
	);
	const { page, errors } = await openAppWindow(browser, origin, strings, { source_saved: true });
	const settle = async (extra, filename) => {
		await page.waitForFunction(
			(wanted) =>
				window.__posted.some(
					(p) => p.action === 'source_saved' && p.filename === wanted && !p.done
				),
			filename
		);
		await page.evaluate(
			({ extra, wanted }) => {
				const asked = window.__posted.find(
					(p) => p.action === 'source_saved' && p.filename === wanted && !p.done
				);
				asked.done = true;
				window.sourceSaved({ request: asked.request, ...extra });
			},
			{ extra, wanted: filename }
		);
	};
	await page.evaluate(() => window.composerData({ sources: [] }));
	await page.click('#le-new');
	await settle({
		ok: true,
		sources: [
			{ file: 'fixture.toml', name: 'Source Fixture' },
			{ file: 'gone.toml', name: 'Gone' }
		]
	});
	await page.waitForSelector('#le-start-layout optgroup[data-group="saved"] option');
	assert.deepEqual(
		await page.$$eval('#le-start-layout optgroup', (nodes) =>
			nodes.map((node) => [node.dataset.group, node.label])
		),
		[
			['saved', strings['layout_editor.start.group_saved']],
			['library', strings['layout_editor.start.group_library']]
		]
	);
	// This host keeps no Comparer layouts: that refusal is said and hides nothing.
	assert.ok(
		(await page.textContent('#le-start')).includes(
			strings['layout_editor.error.own_layouts_unavailable']
		)
	);
	assert.equal(await page.inputValue('#le-start-layout'), 'saved:gone.toml', 'by name');
	const action = () => page.textContent('#le-start-library-go');
	assert.equal(await action(), strings['layout_editor.start.open_saved']);
	const confirm = async () => {
		await page.click('#le-start-library-go');
		if (await page.locator('#le-confirm-yes').count()) await page.click('#le-confirm-yes');
	};
	await confirm();
	await settle({ ok: false, code: 'saved_layout_unreadable', detail: '' }, 'gone.toml');
	await page.waitForFunction(
		(message) => document.querySelector('#le-message').textContent.includes(message),
		strings['layout_editor.error.saved_layout_unreadable']
	);
	await page.selectOption('#le-start-layout', 'saved:fixture.toml');
	await confirm();
	await settle(
		{ ok: true, filename: 'fixture.toml', text: fs.readFileSync(SOURCE_FIXTURE, 'utf8') },
		'fixture.toml'
	);
	await page.waitForSelector('#le-start', { state: 'detached' });
	await page.click('#le-tools [data-tool="details"]');
	assert.equal(await page.inputValue('#le-name'), 'Source Fixture', 'itself, not a copy');
	await page.click('#le-new');
	await settle({ ok: true, sources: [{ file: 'fixture.toml', name: 'Source Fixture' }] });
	await page.waitForSelector('#le-start-layout optgroup[data-group="saved"] option');
	await page.selectOption('#le-start-layout', 'colemak_dh');
	assert.equal(await action(), strings['layout_editor.start.from_library'], 'any other is copied');
	assert.deepEqual(errors, []);
	await page.close();
}

module.exports = { newRecordedPage, openAppWindow, exerciseStartSavedInApp };
