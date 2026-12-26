// tools/test/browser/site-keyboard-board.cjs

/**
 * ==============================================================================
 * MODULE: Site Live Keyboard Interactions
 * DESCRIPTION:
 * The live keyboard on the page of keyviz: a click on a dead key shows what it
 * gives and a second click (or Escape) goes back; a click on Shift, AltGr or
 * Command latches it, Shift and AltGr combine; the board and its layer
 * selector stay in step both ways, with the mouse and with the keyboard alone.
 * Hovering a key magnifies it with its characters' code points, a
 * legend explains the key and the colours, and the board downloads as SVG and PNG.
 *
 * FEATURES & RATIONALE:
 * 1. Expected characters come from the same .keylayout read by the same
 *    package, never from typed characters.
 * 2. Runs inside the site structure walk (site-structure.playwright.cjs), on
 *    the built site in Chromium and WebKit.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const { BOARD, BOARD_ROUTE, exerciseMagnifierPlace } = require('./site-keyboard-magnifier.cjs');
const { siteLayoutModel } = require('./site-new-pages.cjs');

const SELECT = `${BOARD} .keyviz-layer-control select`;
// The view the board begins with, and comes back to.
const ALL = 'all';
// The longest walk the arrows may need from one key to another on an ISO board.
const MAX_ARROW_STEPS = 40;

/** Waits until the board shows a view. */
async function expectLayer(page, value, why) {
	await page.waitForFunction(
		([select, expected]) => document.querySelector(select)?.value === expected,
		[SELECT, value],
		{ timeout: 60000 }
	);
	assert.equal(await page.locator(SELECT).inputValue(), value, why);
}

/** Waits until a key's first legend reads a text. */
async function expectLegend(page, id, text) {
	await page.waitForFunction(
		([root, key, expected]) =>
			document.querySelector(`${root} [data-key-id="${key}"] .keyviz-legend`)?.textContent ===
			expected,
		[BOARD, id, text],
		{ timeout: 60000 }
	);
}

/** The aria-pressed value of a key's button. */
const pressed = (page, id) =>
	page.locator(`${BOARD} [data-key-id="${id}"] > .keyviz-button`).getAttribute('aria-pressed');

/** Moves the board's focus to a key with the arrow keys alone. */
async function walkTo(page, id) {
	for (let step = 0; step < MAX_ARROW_STEPS; step += 1) {
		const where = await page.evaluate(
			([root, target]) => {
				const focused = document.activeElement?.closest('[data-key-id]');
				const goal = document.querySelector(`${root} [data-key-id="${target}"] > .keyviz-button`);
				const centre = (element) => {
					const box = element.getBoundingClientRect();
					return { x: box.x + box.width / 2, y: box.y + box.height / 2 };
				};
				if (!focused) return null;
				const from = centre(focused.querySelector('.keyviz-button'));
				const to = centre(goal);
				return { at: focused.dataset.keyId, dx: to.x - from.x, dy: to.y - from.y };
			},
			[BOARD, id]
		);
		assert.ok(where, 'The board has the focus');
		if (where.at === id) return;
		const sideways = where.dx > 0 ? 'ArrowRight' : 'ArrowLeft';
		const upright = where.dy > 0 ? 'ArrowDown' : 'ArrowUp';
		await page.keyboard.press(Math.abs(where.dx) > Math.abs(where.dy) ? sideways : upright);
	}
	assert.fail(`The arrows reach ${id}`);
}

/** The circumflex of the layout: its key, the layer it opens and what the keys then give. */
function circumflexOf(model) {
	const [id, { base }] = Object.entries(model.keys).find(
		([, cells]) => cells.base?.kind === 'dead' && cells.base.terminator === '^'
	);
	return { id, layer: `dead:${base.state}`, outputs: model.deadKeys[base.state].keys };
}

/** Dead keys and latched modifiers with the mouse, the selector following. */
async function exerciseClicks(page, model) {
	const dead = circumflexOf(model);
	const click = (id) => page.locator(`${BOARD} [data-key-id="${id}"]`).click();
	const caption = page.locator(`${BOARD} .keyviz-dead-panel`);
	await expectLayer(page, ALL, 'The board begins with every layer');

	await click(dead.id);
	await expectLayer(page, dead.layer, 'A click on a dead key opens its view');
	await expectLegend(page, 'KeyA', dead.outputs.KeyA.base.text);
	assert.equal(await pressed(page, dead.id), 'true', 'The open dead key is pressed');
	assert.ok(await caption.isVisible(), 'Its caption shows');
	await click(dead.id);
	await expectLayer(page, ALL, 'A second click closes it');
	assert.ok(!(await caption.isVisible()), 'The caption goes');

	await click('ShiftLeft');
	await expectLayer(page, 'shift', 'Shift latches');
	assert.equal(await pressed(page, 'ShiftRight'), 'true', 'Both Shift keys show it');
	await expectLegend(page, 'KeyA', model.keys.KeyA.shift.text);
	await click('AltRight');
	await expectLayer(page, 'shift_option', 'Shift then AltGr is both');
	await click('ShiftLeft');
	await expectLayer(page, 'option', 'Releasing Shift keeps AltGr');
	await click('AltRight');
	await expectLayer(page, ALL, 'Releasing AltGr comes back');
	await click('MetaLeft');
	await expectLayer(page, 'command', 'Command latches alone');
	await click('MetaLeft');
	await expectLayer(page, ALL, 'And goes');
}

/** The selector moves the board, whose keys say so. */
async function exerciseSelector(page, model) {
	const dead = circumflexOf(model);
	const select = page.locator(SELECT);
	const expectPressed = (id) =>
		page
			.locator(`${BOARD} [data-key-id="${id}"] > .keyviz-button[aria-pressed="true"]`)
			.waitFor({ state: 'attached' });
	await select.selectOption('shift_option');
	await expectPressed('AltRight');
	await expectPressed('ShiftLeft');
	await select.selectOption(dead.layer);
	await expectPressed(dead.id);
	await select.selectOption(ALL);
}

/** The keyboard alone: arrows, Enter, Space and Escape. */
async function exerciseKeys(page, model) {
	const dead = circumflexOf(model);
	await page.locator(`${BOARD} .keyviz-button[tabindex="0"]`).focus();
	await walkTo(page, 'ShiftLeft');
	await page.keyboard.press('Enter');
	await expectLayer(page, 'shift', 'Enter latches Shift');
	await walkTo(page, 'AltRight');
	await page.keyboard.press(' ');
	await expectLayer(page, 'shift_option', 'Space latches AltGr with it');
	await page.keyboard.press('Escape');
	await expectLayer(page, ALL, 'Escape releases every modifier');
	await walkTo(page, dead.id);
	await page.keyboard.press('Enter');
	await expectLayer(page, dead.layer, 'Enter opens the dead key');
	await page.keyboard.press('Escape');
	await expectLayer(page, ALL, 'Escape closes it');
}

/** A key dead in the layer shown is hatched whole and named as one, and no other is. */
async function exerciseDeadKeys(page, model) {
	for (const layer of ['base', 'shift_option']) {
		await page.locator(SELECT).selectOption(layer);
		await expectLayer(page, layer, `The ${layer} view`);
		const keys = await page.locator(`${BOARD} .keyviz-key`).evaluateAll((nodes) =>
			nodes.map((node) => ({
				id: node.dataset.keyId,
				name: node.querySelector('.keyviz-button').getAttribute('aria-label'),
				whole: node.classList.contains('keyviz-dead-whole'),
				drawn: node.querySelector('.keyviz-dead-hatch') !== null
			}))
		);
		const wrong = keys.filter(({ id, name, whole, drawn }) => {
			const expected = model.keys[id]?.[layer]?.kind === 'dead';
			return whole !== expected || drawn !== expected || /dead key/.test(name) !== expected;
		});
		assert.deepEqual(wrong, [], `The ${layer} view hatches and names its dead keys`);
		assert.ok(
			keys.some(({ whole }) => whole),
			`The ${layer} view has dead keys`
		);
	}
	await page.locator(SELECT).selectOption(ALL);
}

/** Hovering magnifies a key, the legend explains. */
async function exerciseHelp(page) {
	await page.locator(`${BOARD} [data-key-id="KeyA"]`).hover();
	const magnifier = page.locator(`${BOARD} .keyviz-magnifier`);
	await magnifier.waitFor({ state: 'visible' });
	assert.match(await magnifier.textContent(), /U\+00[0-9A-F]{2}/, 'Code points are shown');
	const legend = page.locator(`${BOARD} details.keyviz-key-legend`);
	const isOpen = () => legend.evaluate((node) => node.open);
	assert.equal(await isOpen(), false, 'The legend starts folded');
	await legend.locator('summary').click();
	assert.equal(await isOpen(), true, 'Its summary unfolds it');
	await page.locator(SELECT).selectOption('base');
	await expectLayer(page, 'base', 'The base view');
	assert.equal(await isOpen(), true, 'Another view leaves it open');
	await page.locator(SELECT).selectOption(ALL);
	assert.ok(
		(await legend.locator('.keyviz-legend-colors .keyviz-swatch').count()) >= 10,
		'The finger colours are explained'
	);
}

/** The board downloads, as a picture of each kind. */
async function exerciseDownloads(page) {
	const download = async (kind) => {
		const [file] = await Promise.all([
			page.waitForEvent('download'),
			page.locator(`${BOARD} .keyviz-export-${kind}`).click()
		]);
		assert.ok(file.suggestedFilename().endsWith(`.${kind}`), `Downloads a .${kind}`);
		return fs.readFileSync(await file.path());
	};
	assert.match((await download('svg')).toString('utf8'), /^<svg[^>]*xmlns=/, 'A standalone SVG');
	assert.equal((await download('png')).subarray(1, 4).toString('latin1'), 'PNG', 'A PNG image');
}

/**
 * Every interaction of the live keyboard.
 * @param {import('playwright').Page} page
 * @param {string} origin - The served site's origin.
 * @param {string} basePath - "" or "/dev".
 * @param {(page: object, origin: string, basePath: string, route: string) => Promise<void>} visit
 */
async function exerciseKeyboardBoard(page, origin, basePath, visit) {
	const model = await siteLayoutModel('ergopti/ergopti.keylayout');
	// A key under the pointer an earlier check left there would be magnified.
	await page.mouse.move(0, 0);
	await visit(page, origin, basePath, BOARD_ROUTE);
	await page.locator(BOARD).scrollIntoViewIfNeeded();
	await page.locator(SELECT).waitFor({ state: 'visible' });
	await exerciseClicks(page, model);
	await exerciseSelector(page, model);
	await exerciseKeys(page, model);
	await exerciseDeadKeys(page, model);
	await exerciseHelp(page);
	await exerciseDownloads(page);
	await exerciseMagnifierPlace(page, origin, basePath, visit);
}

module.exports = { exerciseKeyboardBoard };
