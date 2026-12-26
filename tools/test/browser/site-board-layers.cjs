// tools/test/browser/site-board-layers.cjs

/**
 * ==============================================================================
 * MODULE: Site Keyboard Layers Checks
 * DESCRIPTION:
 * The list under the layout's drawing: a phone starts on the key alone and a
 * computer on the whole drawing, the list holds every layer and dead key of
 * the layout's file, the one chosen is drawn as the file types it and said by
 * the caption, and a drawing that does not come leaves the last one in place.
 * site-structure.playwright.cjs runs these.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const repoPaths = require('../../lib/repo-paths.cjs');
const products = require('../../lib/product/products.cjs');

const ROUTE = `/${products.name('layout', 'route')}`;
const LAYOUT_FILE = ['layouts.registry', 'ergopti', 'ergopti.keylayout'];

/** The drawing on the screen, its characters, its list and its caption. */
function shown(page) {
	return page.evaluate(() => {
		const visible = (element) => element.offsetParent !== null;
		const drawings = [...document.querySelectorAll('.layered .keyviz-root')].filter(visible);
		return {
			drawings: drawings.length,
			legends: [...drawings[0].querySelectorAll('.keyviz-key')]
				.map((key) => [...key.querySelectorAll('.keyviz-legend')].map((text) => text.textContent))
				.filter((texts) => texts.length > 0),
			chosen: document.querySelector('.layered select').value,
			captions: [...document.querySelectorAll('.layered figcaption p')]
				.filter(visible)
				.map((text) => text.textContent),
			sizes: [...document.querySelectorAll('.layered figcaption, .layered figcaption p')]
				.filter(visible)
				.map((text) => getComputedStyle(text).fontSize),
			offset: Math.round(
				drawings[0].getBoundingClientRect().left +
					drawings[0].getBoundingClientRect().right -
					document.documentElement.clientWidth
			)
		};
	});
}

/** Choose a layer and wait for its caption. */
async function choose(page, id) {
	const list = page.locator('.layered select');
	const caption = await list.locator(`option[value="${id}"]`).getAttribute('data-caption');
	await list.selectOption(id);
	await page.locator('.layered figcaption [role=status]', { hasText: caption }).waitFor();
	return shown(page);
}

/** A layer that does not come: the last drawing and its name in the list stay, and the caption says it. */
async function expectKeptDrawing(page, address) {
	// A context of its own: the failed request is no failure of the site.
	const context = await page.context().browser().newContext();
	try {
		const visitor = await context.newPage();
		await visitor.goto(address, { waitUntil: 'networkidle' });
		const before = await choose(visitor, 'option');
		await visitor.route('**/layers/shift.svg', (route) => route.abort());
		await visitor.locator('.layered select').selectOption('shift');
		await visitor.waitForFunction(
			(caption) =>
				document.querySelector('.layered figcaption [role=status]').textContent !== caption,
			before.captions[0]
		);
		const after = await shown(visitor);
		assert.deepEqual([after.chosen, after.legends], [before.chosen, before.legends]);
	} finally {
		await context.close();
	}
}

/**
 * @param {object} page The page, at the viewport to check.
 * @param {string} start The layer that width starts on.
 */
async function exerciseBoardLayers(page, origin, basePath, start) {
	const { parseKeylayout, visibleText } = await import('@ergopti/keyviz');
	const model = parseKeylayout(fs.readFileSync(repoPaths.abs(...LAYOUT_FILE), 'utf8'), {
		convention: 'iso'
	});
	await page.goto(origin + basePath + ROUTE, { waitUntil: 'networkidle' });
	const first = await shown(page);
	assert.equal(first.drawings, 1, 'One drawing is shown');
	assert.equal(first.chosen, start, 'The list names the drawing of this width');
	assert.equal(first.captions.length, 1, 'One caption explains it');
	assert.equal(new Set(first.sizes).size, 1, `The caption has one size: ${first.sizes}`);
	assert.ok(Math.abs(first.offset) <= 1, `The drawing is centred: ${first.offset} px off`);

	const dead = await page
		.locator('.layered optgroup[label="Dead keys"]')
		.locator('option')
		.evaluateAll((options) => options.map((option) => option.value));
	assert.equal(dead.length, Object.keys(model.deadKeys).length, 'Every dead key is offered');

	const letters = await choose(page, 'option');
	const { option } = model.keys.KeyQ;
	assert.equal(letters.drawings, 1, 'The chosen drawing takes the place of the first');
	assert.ok(
		letters.legends.some((texts) => texts.length === 1 && texts[0] === visibleText(option.text)),
		`The layer draws ${option.text}`
	);
	for (const id of dead) {
		const { drawings, chosen } = await choose(page, id);
		assert.deepEqual([drawings, chosen], [1, id]);
	}
	assert.ok(
		(await page.locator('.layered .chosen .keyviz-dead-open').count()) > 0,
		'The key that starts the dead key is marked'
	);

	await expectKeptDrawing(page, origin + basePath + ROUTE);
}

module.exports = { exerciseBoardLayers };
