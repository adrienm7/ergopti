// tools/test/browser/layout-editor-context-keys.cjs

/**
 * ==============================================================================
 * MODULE: Repeat and Magic Keys Browser Cases
 * DESCRIPTION:
 * A layout's own repeat and magic keys in the editor's key panel
 * (packages/layout/format/docs/magic-and-repeat-keys.md, editor-context-keys): the kind
 * choice places a repeat key (last character or skip-repeat) and a magic key
 * on a key, the magic key's table of rules is edited with the keyboard alone,
 * a Kawalyzer « Clever Keys » file fills it and lists the rules it leaves out
 * with their reason, every control is a 44 px target, the saved source holds
 * the keys and the table, and the file opened again shows them. In the 21
 * locales the panel shows no raw locale key.
 * Run by layout-editor.playwright.cjs with its browser, loopback origin and
 * page helpers.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { parse: parseToml } = require('smol-toml');
const { shared } = require('../../lib/paths.cjs');

const FIXTURE = path.resolve(
	__dirname,
	'..',
	'fixtures',
	'layout-formats',
	'kawalyzer-clever-keys.json'
);
const LOCALES = JSON.parse(
	fs.readFileSync(shared('core', 'i18n', 'data', 'locale_order.json'), 'utf8')
).order;
// WCAG 2.5.5: 44 by 44 CSS pixels (tools/test/lib/target-size.cjs).
const { MINIMUM_PX } = require('../lib/target-size.cjs');

/** The legend a key of the board shows. */
function legend(page, code) {
	return page.textContent(`#le-board [data-code="${code}"] .keyviz-legends`);
}

/** The rows of the magic table, as [after, types] pairs. */
function rules(page) {
	return page.$$eval('#le-magic-rules tbody tr', (rows) =>
		rows
			.filter((row) => row.cells.length === 3)
			.map((row) => [row.cells[0].textContent, row.cells[1].textContent])
	);
}

/** Places a magic key naming `table` on a key through the kind choice. */
async function placeMagic(page, code, table) {
	await page.click(`#le-board [data-code="${code}"]`);
	await page.selectOption('#le-kind', 'magic');
	await page.fill('#le-magic-table', table);
	await page.click('#le-apply');
	await page.waitForSelector('#le-magic');
}

/**
 * (editor-context-keys) The key panel places a repeat and a magic key, edits
 * the magic table with the keyboard, reads a Kawalyzer file into it, and the
 * saved source reads back the same.
 * @param {import('playwright').Browser} browser
 * @param {string} origin
 * @param {{open: Function, downloaded: Function}} helpers - The main file's
 *   page opener and download reader.
 */
async function exerciseKeyPanel(browser, origin, { open, downloaded }) {
	const { page, errors } = await open(browser, origin, 'en');
	const labels = await page.evaluate(() => LAYOUT_ANALYSIS_DATA.model.context_keys.labels);

	// A magic key on KeyL, its new table « sfb » created empty.
	await placeMagic(page, 'KeyL', 'sfb');
	assert.equal(await legend(page, 'KeyL'), labels.magic, 'the board labels the magic key');
	assert.deepEqual(await rules(page), [], 'a new table has no rule');

	// A rule typed and added with the keyboard alone: after, types, Add.
	await page.focus('#le-magic-after');
	await page.keyboard.type('e');
	await page.keyboard.press('Tab');
	assert.equal(await page.evaluate(() => document.activeElement.id), 'le-magic-types');
	await page.keyboard.type('d');
	await page.keyboard.press('Tab');
	assert.equal(await page.evaluate(() => document.activeElement.id), 'le-magic-add');
	await page.keyboard.press('Enter');
	await page.waitForFunction(
		() => document.querySelectorAll('#le-magic-rules [data-after]').length === 1
	);
	assert.deepEqual(await rules(page), [['e', 'd']]);
	// A context longer than two characters is refused, the table unchanged.
	await page.fill('#le-magic-after', 'abc');
	await page.fill('#le-magic-types', 'z');
	await page.click('#le-magic-add');
	assert.match(await page.textContent('#le-message'), /two characters/);
	assert.deepEqual(await rules(page), [['e', 'd']]);
	// Another rule, then removed by its button, which names its context.
	await page.fill('#le-magic-after', 'ce');
	await page.fill('#le-magic-types', 's');
	await page.click('#le-magic-add');
	assert.deepEqual(await rules(page), [
		['e', 'd'],
		['ce', 's']
	]);
	await page.click('#le-magic-rules [aria-label="Remove the rule after ce"]');
	assert.deepEqual(await rules(page), [['e', 'd']]);
	await page.fill('#le-magic-fallback', 'x');
	await page.click('#le-magic-fallback-apply');
	assert.equal(await page.inputValue('#le-magic-fallback'), 'x');
	// A rule types a text (up to the registry's types_max, a longer one is refused);
	// the panel says the analysis does not count it, and the rule is removed.
	await page.fill('#le-magic-after', 'ti');
	await page.fill('#le-magic-types', 'x'.repeat(257));
	await page.click('#le-magic-add');
	assert.match(await page.textContent('#le-message'), /too long|longer/);
	await page.fill('#le-magic-after', 'ti');
	await page.fill('#le-magic-types', 'ons');
	await page.click('#le-magic-add');
	assert.deepEqual(await rules(page), [
		['e', 'd'],
		['ti', 'ons']
	]);
	assert.match(await page.textContent('#le-magic-text-rules'), /1 rule\(s\)/);
	await page.click('#le-magic-rules [aria-label="Remove the rule after ti"]');
	assert.equal(await page.locator('#le-magic-text-rules').count(), 0, 'no text rule, no note');

	// A Kawalyzer « Clever Keys » file replaces the rules; the rules a table
	// cannot hold are listed with their reason.
	await page.setInputFiles('#le-magic-file', FIXTURE);
	await page.waitForSelector('#le-magic-imported');
	assert.equal(
		await page.textContent('#le-magic-imported p'),
		'Rules read: 6. Left out: 7.',
		'four rules and the fallback read'
	);
	assert.deepEqual(await rules(page), [
		['é', 'e'],
		['s', 'c'],
		['ea', 'u'],
		['m', 'ent'],
		['c', 'onstitutionnellement']
	]);
	assert.equal(await page.inputValue('#le-magic-fallback'), 'à');
	assert.equal(await page.locator('#le-magic-skipped li').count(), 7);
	assert.equal(
		await page.textContent('#le-magic-skipped li:nth-child(7)'),
		`${'z'.repeat(301)} (z#): the magic key would type a text longer than a rule can hold`
	);
	// Undo takes the whole import back in one step.
	await page.keyboard.press('Control+z');
	await page.waitForFunction(
		() => document.querySelectorAll('#le-magic-rules [data-after]').length === 1
	);
	await page.keyboard.press('Control+y');
	await page.waitForFunction(
		() => document.querySelectorAll('#le-magic-rules [data-after]').length === 5
	);

	// A skip-repeat key on the ISO key left of Z.
	await page.click('#le-board [data-code="IntlBackslash"]');
	await page.selectOption('#le-kind', 'repeat');
	await page.selectOption('#le-repeat', '2');
	// A character of its own, typed where there is nothing to repeat.
	await page.fill('#le-repeat-own-text', '\u00b7');
	await page.click('#le-apply');
	assert.equal(await legend(page, 'IntlBackslash'), labels.repeat_2);
	assert.equal(await page.inputValue('#le-repeat'), '2', 'the panel shows the key it placed');

	// The table is independent of its key: clearing the key leaves it, listed
	// with its own button to remove it, and a table is created without any key.
	await page.click('#le-board [data-code="KeyL"]');
	assert.equal(
		await page.isDisabled('#le-magic-tables-list [data-table="sfb"]'),
		true,
		'a table a key still types cannot be removed'
	);
	await page.selectOption('#le-kind', 'none');
	await page.click('#le-apply');
	await page.click('#le-board [data-code="KeyL"]');
	await page.selectOption('#le-kind', 'magic');
	assert.equal(
		await page.isDisabled('#le-magic-tables-list [data-table="sfb"]'),
		false,
		'the table outlives its key'
	);
	await page.fill('#le-magic-table', 'spare');
	await page.click('#le-magic-table-add');
	await page.click('#le-board [data-code="KeyL"]');
	await page.selectOption('#le-kind', 'magic');
	assert.equal(await page.locator('#le-magic-tables-list li').count(), 2, 'a table without a key');
	await page.click('#le-magic-tables-list [aria-label="Remove the table spare"]');
	await page.selectOption('#le-kind', 'magic');
	assert.equal(await page.locator('#le-magic-tables-list li').count(), 1);
	await page.fill('#le-magic-table', 'sfb');
	// The key also types a character of its own where no rule applies (the ★ key).
	await page.fill('#le-magic-own-text', '\u2605');
	await page.click('#le-apply');
	await page.waitForSelector('#le-magic');
	assert.equal(
		await page.inputValue('#le-magic-own-text'),
		'\u2605',
		'the panel shows its own character'
	);
	assert.deepEqual((await rules(page)).length, 5, 'the key names the table with its rules again');

	// Every control of a repeat or magic key is a 44 px target.
	for (const code of ['IntlBackslash', 'KeyL']) {
		await page.click(`#le-board [data-code="${code}"]`);
		const small = await page.$$eval(
			'.le-context-target',
			(nodes, minimum) =>
				nodes
					.filter((node) => node.offsetParent !== null || node.getClientRects().length > 0)
					.map((node) => [node.id || node.getAttribute('aria-label'), node.getBoundingClientRect()])
					.filter(([, box]) => box.width < minimum || box.height < minimum)
					.map(([id, box]) => `${id} ${box.width}×${box.height}`),
			MINIMUM_PX
		);
		assert.deepEqual(small, [], `${code}: targets below ${MINIMUM_PX} px`);
	}

	// (preview-context-keys) The preview types a magic key after the text typed before.
	await page.click('#le-board [data-code="KeyE"]');
	await page.selectOption('#le-kind', 'text');
	await page.fill('#le-text', 'ea');
	await page.click('#le-apply');
	await page.focus('#le-preview-input');
	for (const code of ['KeyL', 'KeyE', 'KeyL']) await page.keyboard.press(code);
	assert.equal(await page.textContent('#le-preview-output'), '★eau');

	// Saved through the layout source, and opened again.
	const saved = await downloaded(page, () => page.click('#le-save'));
	// smol-toml gives null-prototype tables: compared as plain JSON.
	const source = JSON.parse(JSON.stringify(parseToml(saved.text)));
	const base = source.layers.find((layer) => layer.id === 'base');
	assert.deepEqual(base.keys.KeyL, { magic: 'sfb', text: '\u2605' });
	assert.deepEqual(base.keys.IntlBackslash, { repeat: 2, text: '\u00b7' });
	assert.deepEqual(source.magic, [
		{
			id: 'sfb',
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
	const file = path.join(os.tmpdir(), `layout-context-keys-${process.pid}.toml`);
	fs.writeFileSync(file, saved.text);
	try {
		const reopened = await open(browser, origin, 'en');
		await reopened.page.setInputFiles('#le-open-file', file);
		await reopened.page.waitForFunction(
			(magic) =>
				document.querySelector('#le-board [data-code="KeyL"] .keyviz-legends').textContent ===
				magic,
			labels.magic
		);
		await reopened.page.click('#le-board [data-code="KeyL"]');
		assert.equal(await reopened.page.inputValue('#le-kind'), 'magic');
		assert.equal((await rules(reopened.page)).length, 5);
		assert.deepEqual(reopened.errors, [], 'reopened: page errors');
		await reopened.page.context().close();
	} finally {
		fs.rmSync(file, { force: true });
	}
	assert.deepEqual(errors, [], 'key panel: page errors');
	await page.context().close();
}

/**
 * (editor-context-keys-locales) In each of the 21 locales the panel of a
 * magic key and of a repeat key shows its own words, never a raw locale key.
 */
async function exerciseKeyPanelLocales(browser, origin, { open }) {
	for (const lang of LOCALES) {
		const { page, errors } = await open(browser, origin, lang);
		await placeMagic(page, 'KeyL', 'sfb');
		const magicText = await page.textContent('.le-mapping-fields');
		await page.click('#le-board [data-code="IntlBackslash"]');
		await page.selectOption('#le-kind', 'repeat');
		const repeatText = await page.textContent('.le-mapping-fields');
		for (const text of [magicText, repeatText])
			assert.doesNotMatch(text, /layout_editor\.|edit_history\./, `${lang}: a raw locale key`);
		assert.deepEqual(errors, [], `${lang}: page errors`);
		await page.context().close();
	}
}

/**
 * (nav-board-readable) The navigation layer reads on the drawn keys: a sign over
 * words no letter of which is squeezed, the character each key usually types in
 * its corner, the holding key marked, and this computer's own number row shown
 * from « All systems ». The Esc and F row is hidden until asked for.
 * @param {import('playwright').Page} page - The Studio on its nav layer, held by CapsLock.
 * @param {Object<string, string>} strings
 */
async function navBoardReads(page, strings) {
	const key = (code) => `#le-board [data-code="${code}"]`;
	const texts = (code, part) =>
		page.$$eval(`${key(code)} .keyviz-action-${part}`, (nodes) => nodes.map((n) => n.textContent));
	const words = strings['layer_short.sel_doc_start'].replace(/\u00AD/g, '');
	assert.equal((await texts('KeyQ', 'words')).join(' '), words);
	assert.deepEqual(await texts('KeyQ', 'sign'), ['⬚⤒']);
	assert.equal(
		await page.locator('#le-board .keyviz-legend[textLength]').count(),
		0,
		'none squeezed'
	);
	assert.deepEqual(await texts('KeyA', 'corner'), ['A'], 'the usual letter');
	assert.ok(
		(await page.getAttribute(`${key('KeyQ')} .keyviz-button`, 'aria-label')).startsWith(
			strings['layer_actions.sel_doc_start']
		),
		'a screen reader hears the whole action'
	);
	assert.equal(await page.locator('#le-board .le-held').count(), 1);
	assert.equal(await page.getAttribute('#le-board .le-held', 'data-code'), 'CapsLock');
	assert.deepEqual(await texts('Digit3', 'sign'), ['↻×3'], 'the number row of this system');
	assert.ok(
		(await page.getAttribute(`${key('Digit3')} .keyviz-button`, 'aria-label')).includes(
			strings['layout_editor.scope.linux']
		),
		'named as this system’s'
	);
	assert.equal(await page.locator(key('F5')).count(), 0, 'no F row at first');
	await page.check('#le-function-row');
	assert.equal(await page.locator(key('F5')).count(), 1, 'the F row once asked for');
	await page.uncheck('#le-function-row');
	assert.equal(await page.locator(key('Escape')).count(), 0);
}

/**
 * (nav-board-forms) The layer on Apple's keyboard and on the ErgoDox: their own
 * keys only, and no key of the layer lost: one the board does not draw is a
 * button under it, with what it does.
 * @param {import('playwright').Page} page - The Studio on its nav layer, held by CapsLock.
 * @param {Object<string, string>} strings
 */
async function navBoardForms(page, strings) {
	const key = (code) => `#le-board [data-code="${code}"]`;
	// A key the board only draws (Apple's half-height arrows) is pressed under it.
	const control = (code) => page.locator(`${key(code)} .keyviz-button:not([role="img"])`);
	const chip = (code) => page.locator(`.le-media [data-code="${code}"]`);
	const usual = await page.inputValue('#le-board-form');
	assert.equal(usual, 'iso', 'a PC keyboard on Linux');
	const mapped = await page.$$eval('#le-board .le-mapped, #le-board .le-platform', (keys) =>
		keys.map((node) => node.getAttribute('data-code'))
	);
	for (const [form, drawn, missing] of [
		['apple_iso', ['Fn', 'IntlBackslash', 'ArrowUp'], ['Insert', 'ControlRight']],
		['ergodox', ['Space', 'KeyB'], ['IntlBackslash', 'ArrowUp']]
	]) {
		await page.selectOption('#le-board-form', form);
		for (const code of drawn)
			assert.equal(await page.locator(key(code)).count(), 1, `${form} ${code}`);
		for (const code of missing)
			assert.equal(await page.locator(key(code)).count(), 0, `${form} has no ${code}`);
		const names = await page.$$eval('#le-board svg.keyviz [data-code] .keyviz-button', (keys) =>
			keys.map((node) => node.getAttribute('aria-label'))
		);
		assert.deepEqual(
			names.filter((name) => !/row \d+, key \d+/.test(name)),
			[],
			`${form}: every key says where it is`
		);
		for (const code of mapped)
			assert.equal(
				(await control(code).count()) + (await chip(code).count()),
				1,
				`${form}: ${code} is pressed on the board or under it, once`
			);
	}
	// Apple's Fn belongs to the keyboard: it has a name and a place, and nothing to edit.
	await page.selectOption('#le-board-form', 'apple_iso');
	const label = (code) => page.locator(`${key(code)} .keyviz-button`).getAttribute('aria-label');
	assert.equal(await label('Fn'), `${strings['keyviz.legend.fn']}: row 5, key 1`);
	assert.match(await label('ControlLeft'), /row 5, key 2/, 'the keys after it count it');
	await page.locator(key('KeyB')).click();
	await page.locator(key('Fn')).click();
	assert.deepEqual(
		await page.$$eval('#le-board .le-selected', (keys) =>
			keys.map((node) => node.getAttribute('data-code'))
		),
		['KeyB'],
		'Fn opens nothing'
	);
	for (const arrow of ['ArrowUp', 'ArrowDown']) {
		assert.equal(await control(arrow).count(), 0, `${arrow} is too small to press`);
		await chip(arrow).click();
		assert.equal(await chip(arrow).getAttribute('class'), 'le-chip selected');
		const { width, height } = await chip(arrow).boundingBox();
		assert.ok(Math.min(width, height) >= 44, `${arrow}: a target of 44 px (WCAG 2.5.5)`);
	}
	await page.selectOption('#le-board-form', 'ergodox');
	assert.ok(
		(await chip('IntlBackslash').textContent()).includes(
			strings['layer_actions.duplicate_line_up']
		),
		'the button says what its key does'
	);
	await chip('IntlBackslash').click();
	assert.equal(await page.inputValue('#le-kind'), 'action', 'and opens it');
	// A free thumb key has no code of its own: nothing to edit.
	await page.locator('#le-board [data-key-id="L_T0"]').click();
	assert.equal(await chip('IntlBackslash').getAttribute('class'), 'le-chip selected');
	await page.selectOption('#le-board-form', usual);
}

module.exports = { exerciseKeyPanel, exerciseKeyPanelLocales, navBoardForms, navBoardReads };
