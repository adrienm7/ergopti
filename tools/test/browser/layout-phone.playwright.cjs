// tools/test/browser/layout-phone.playwright.cjs

/**
 * ==============================================================================
 * MODULE: The Lab's Page In The Phone Applications, Browser Test
 * DESCRIPTION:
 * Opens the built page as the applications do and walks it with a finger and with
 * a keyboard: a file read, refused, previewed and added; a key changed, swapped,
 * taken back; the dead keys, the try, the export; what the system closed found
 * again. Then every language at 320 px, both themes, a wide screen.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const repoPaths = require('#paths');
const AXE = require('axe-core').source;
const { PAGES } = require('../../build/phone-pages.cjs');
const { host } = require('../lib/phone-page-host.cjs');
const { desk, samples } = require('../lib/layout-phone.cjs');

const EN = JSON.parse(fs.readFileSync(repoPaths.abs('i18n.package', 'locales', 'en.json'), 'utf8'));
const LEAST = 20;
const TARGET_PX = 44;
const OPEN = {
	view: 'import',
	language: 'fr',
	languages: [
		['fr', 'Français'],
		['en', 'English']
	],
	names: { Bépo: 'own-bepo' },
	least: LEAST
};
const sample = (name) => samples().find((one) => one.name === name);
const base64 = ({ bytes }) => Buffer.from(bytes).toString('base64');

/** The page opened, in English unless said, with what the application says first. */
async function opened(phone, open = {}, options = {}) {
	const page = await phone.open({ lang: 'en', ...options });
	await page.heard('ready');
	await page.say('open', { ...OPEN, ...open });
	const { view } = page;
	return Object.assign(page, {
		click: (name) => view.getByRole('button', { name, exact: true }).click(),
		key: (code) => view.locator(`[data-code="${code}"]`),
		status: (text) =>
			view.waitForFunction(
				(wanted) => document.getElementById('lp-status').textContent.includes(wanted),
				text
			)
	});
}

async function closed(page) {
	assert.deepEqual([page.refused, page.errors], [[], []]);
	await page.view.close();
}

/** From a file to the layout the application gets. */
async function imports(phone) {
	const page = await opened(phone);
	await page.click('Open a file…');
	await page.heard('pick');
	await page.say('picked', { name: 'x.kbe', base64: 'AAAA' });
	await page.status('layout');
	const buggy = sample('libdof.buggy.dof');
	await page.say('picked', { name: buggy.name, base64: base64(buggy) });
	await page.status('which the Lab cannot place on its keys');

	const small = sample('libdof.aptmak.dof');
	await page.say('picked', { name: small.name, base64: base64(small) });
	await page.view.getByRole('heading', { name: 'Aptmak' }).waitFor();
	assert.match(await page.view.locator('.lp-losses').textContent(), /key 3:4/);

	const partial = sample('xkeyboard-config.epo.xkb_symbols');
	await page.say('picked', { name: partial.name, base64: base64(partial) });
	await page.view.getByRole('heading', { name: 'Esperanto' }).waitFor();
	assert.equal(await page.view.getByRole('button', { name: 'Add', exact: true }).count(), 0);
	await page.view.getByText(`needs at least ${LEAST}`).waitFor();

	// Back goes to the import, not out of the page.
	await page.say('back');
	const paste = page.view.locator('textarea');
	await paste.fill('nothing');
	await page.click('Read this text');
	await page.status('not a layout the Lab recognizes');
	const bepo = sample('bepo.klc');
	await page.say('picked', { name: bepo.name, base64: base64(bepo) });
	await page.view.getByText('Bépo is already in your layouts').waitFor();
	await page.view.locator('select').selectOption('en');
	await page.click('Use');
	const added = await page.heard('add');
	const { LAYOUT_PHONE: Desk } = desk();
	const [read] = await Desk.read(bepo);
	assert.deepEqual(added, {
		v: 1,
		do: 'add',
		layout: JSON.parse(JSON.stringify({ ...Desk.phone(read.state), language: 'en' })),
		held: {},
		id: 'own-bepo',
		use: true
	});
	await page.say('refused', { why: 'No room.' });
	await page.status('No room.');
	await closed(page);
}

const LAYOUT = {
	name: 'Mine',
	language: 'fr',
	rows: Object.fromEntries(
		[...'ABCDEFGHIJKLMNOPQRSTUVWXYZ'].map((letter) => [
			`Key${letter}`,
			[letter.toLowerCase(), letter, null, null]
		])
	),
	dead: {}
};
const editing = { view: 'edit', layout: LAYOUT, held: { KeyE: 'é è' }, id: 'own-mine' };

/** One key after the other, with undo; each change is kept for the application. */
async function edits(phone) {
	const page = await opened(phone, editing);
	const { view } = page;
	await page.key('KeyE').click();
	const sheet = view.getByRole('dialog', { name: 'Key E' });
	assert.equal(await sheet.getByLabel('Long press').inputValue(), 'é è');
	const altgr = sheet.getByRole('textbox', { name: 'AltGr: Text', exact: true });
	await altgr.fill('€');
	await altgr.press('Tab');
	await sheet.getByRole('button', { name: 'Next key' }).click();
	await view.getByRole('dialog', { name: 'Key R' }).waitFor();
	await page.say('back');
	assert.equal(await page.key('KeyR').evaluate((node) => node === document.activeElement), true);

	await view.getByRole('radio', { name: 'AltGr', exact: true }).check();
	assert.equal(await page.key('KeyE').locator('.lp-sign').textContent(), '€');
	assert.equal(await page.key('KeyE').locator('.lp-corner').textContent(), 'e');
	await view.getByRole('button', { name: 'Undo: change key E' }).click();
	assert.equal(await page.key('KeyE').getAttribute('aria-label'), 'E: None');
	await view.keyboard.press('Control+y');
	assert.equal(await page.key('KeyE').getAttribute('aria-label'), 'E: €');

	// The swap: with the button of the sheet, then with a finger that holds and slides.
	await view.getByRole('radio', { name: 'Base' }).check();
	await page.key('KeyA').click();
	await page.click('Swap');
	await page.status('changes places with A');
	await page.key('KeyQ').click();
	assert.equal(await page.key('KeyA').locator('.lp-sign').textContent(), 'q');
	const [from, to] = [await page.key('KeyS').boundingBox(), await page.key('KeyD').boundingBox()];
	await view.mouse.move(from.x + 10, from.y + 10);
	await view.mouse.down();
	await view.locator('.lp-lifted').waitFor();
	await view.mouse.move(to.x + 10, to.y + 10);
	await view.mouse.up();
	assert.equal(await page.key('KeyD').locator('.lp-sign').textContent(), 's');
	assert.equal(await view.locator('dialog').count(), 0);

	// The arrows cross the board, whose one key is in the tab order.
	await page.key('KeyD').focus();
	await view.keyboard.press('ArrowRight');
	await view.keyboard.press('ArrowUp');
	assert.equal(await view.locator('.lp-key[tabindex="0"]').count(), 1);
	assert.match(await view.evaluate(() => document.activeElement.dataset.code), /^Key[ERT]$/);

	await view.getByText('The layout as a table').click();
	await view.locator('.lp-table').waitFor();
	assert.ok((await view.locator('.lp-table tbody tr').count()) >= 26);
	await view.getByLabel('Name').fill('Bépo');
	await view.getByLabel('Name').press('Tab');
	await page.click('Save');
	await view.getByRole('dialog').getByRole('button', { name: 'Save' }).click();
	const { layout, id, use } = await page.heard('add');
	assert.deepEqual(
		[layout.name, layout.rows.KeyA[0], layout.rows.KeyE[2], id, use],
		['Bépo', 'q', '€', 'own-bepo', false]
	);

	await page.say('back');
	await view.getByText('Discard the unsaved changes?').waitFor();
	await page.click('Cancel');
	await page.say('back');
	await page.click('Leave without saving');
	await page.heard('close');
	await closed(page);
}

/** The dead keys, the try with the keyboard itself, the export, and the work the system interrupted. */
async function rest(phone) {
	const page = await opened(phone, editing);
	const { view } = page;
	await page.click('Dead keys');
	await view.getByLabel('Accent of the new dead key').selectOption('circumflex');
	await page.click('Add');
	const rule = view.getByRole('textbox', { name: 'e', exact: true });
	assert.equal(await rule.inputValue(), 'ê');
	await rule.fill('ë');
	await rule.press('Tab');
	await page.click('Close');
	await page.key('BracketLeft').click();
	await view
		.getByRole('dialog')
		.getByLabel('Base', { exact: true })
		.selectOption('dead:circumflex');
	await page.click('Close');
	assert.equal(await page.key('BracketLeft').locator('.lp-dead').textContent(), '^');

	await page.click('Try it');
	const tried = await page.heard('try');
	assert.equal(tried.layout.dead.circumflex.e, 'ë');
	await page.say('trying', { ours: true });
	await view.getByLabel('Type here').waitFor();
	await page.click('Close');
	await page.heard('tried');
	// iOS cannot say which keyboard is shown: the page tells how to reach this one.
	await page.click('Try it');
	await page.heard('try');
	await page.say('trying', { ours: null });
	await view.getByText(/the globe key leads to/).waitFor();
	await page.click('Close');
	await page.heard('tried');
	await page.click('Export');
	await page.click('Ergopti source (.toml)');
	const saved = await page.heard('save');
	assert.equal(saved.name, 'Mine.toml');
	assert.match(saved.text, /format = "ergopti-layout"/);
	await page.say('saved');
	await page.status('Saved');

	let kept;
	const last = await view.evaluate(() =>
		window.testHeard.filter((message) => message.do === 'keep').pop()
	);
	({ state: kept } = last);
	assert.equal(kept.changed, true);
	await closed(page);
	const again = await opened(phone, { ...editing, kept });
	assert.equal(await again.key('BracketLeft').locator('.lp-dead').textContent(), '^');
	await again.say('back');
	await again.view.getByText('Discard the unsaved changes?').waitFor();
	await closed(again);
}

/** No side scroll and no key under 44 px, in a language, on the narrowest screen; nothing an audit finds. */
async function fits(phone, lang, context) {
	const page = await opened(phone, editing, { lang, context });
	const { view } = page;
	await view.locator('.lp-board').waitFor();
	const wide = await view.evaluate(() => {
		const root = document.documentElement;
		return root.scrollWidth - root.clientWidth;
	});
	assert.equal(wide, 0, `${lang}: the page scrolls to the side by ${wide} px`);
	for (const box of await view
		.locator('.lp-key, .lp-button')
		.evaluateAll((all) => all.map((node) => node.getBoundingClientRect().toJSON())))
		assert.ok(
			box.width >= TARGET_PX && box.height >= TARGET_PX,
			`${lang}: a target of ${box.width} by ${box.height}`
		);
	if (lang === 'en') {
		await page.key('KeyE').click();
		await view.evaluate(AXE);
		const { violations } = await view.evaluate(() =>
			window.axe.run(document, {
				runOnly: {
					type: 'tag',
					values: [
						'wcag2a',
						'wcag2aa',
						'wcag2aaa',
						'wcag21a',
						'wcag21aa',
						'wcag22aa',
						'best-practice'
					]
				}
			})
		);
		assert.deepEqual(
			violations.map(({ id, nodes }) => [id, nodes.map(({ html }) => html)]),
			[]
		);
	}
	await closed(page);
}

(async () => {
	assert.equal(EN['layout_editor.export.option.toml'], '{@layout} source (.toml)');
	const phone = await host(PAGES.layout);
	try {
		await Promise.all([imports(phone), edits(phone), rest(phone)]);
		const narrow = { viewport: { width: 320, height: 640 } };
		const languages = fs
			.readdirSync(path.join(phone.folder, 'texts'))
			.map((name) => name.slice(0, -'.json'.length));
		assert.equal(languages.length, 21);
		for (const lang of languages) await fits(phone, lang, narrow);
		for (const colorScheme of ['light', 'dark'])
			for (const viewport of [
				narrow.viewport,
				{ width: 844, height: 390 },
				{ width: 884, height: 1104 }
			])
				await fits(phone, 'en', { colorScheme, viewport });
	} finally {
		await phone.close();
	}
	console.log('the Lab page of the phones: read, changed, tried and kept, in 21 languages.');
})();
