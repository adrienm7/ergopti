// tools/test/browser/site-pressed-keys.cjs

/**
 * ==============================================================================
 * MODULE: Site Pressed Keys Checks
 * DESCRIPTION:
 * The drawn keyboard answers its keys on the pages themselves: either Shift
 * lights both and changes the letters, the same key goes back, a dead key shows
 * what follows it, a keyboard alone reaches all of it, and a phone has buttons a
 * finger can hit. The stripes of a dead key are its own color, bands and gaps
 * alike. site-structure.playwright.cjs runs these.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');

/** WCAG 2.5.5: what a finger can hit, in CSS pixels. */
const TARGET = 44;
/** A page of each kind whose drawing is large enough, on a computer, for its keys to be pressed. */
const PAGES = ['/', '/compare/ergopti-vs-bepo'];
/** An article draws its keyboard small on every screen: buttons as large as a finger do the same. */
const ARTICLE = '/learn/layouts/ergo-l';
const BOARD = 'figure.board[data-source]';

/** What the first keyboard of the page shows. */
function shown(page) {
	return page.evaluate((selector) => {
		const figure = document.querySelector(selector);
		const drawing = [...figure.querySelectorAll('.keyviz-root')].find((box) => box.offsetParent);
		const held = [...drawing.querySelectorAll('.keyviz-pressed, .keyviz-dead-open')];
		const button = (press) => figure.querySelector(`[data-press="${press}"]`);
		return {
			letters: [...drawing.querySelectorAll('.keyviz-kind-text')]
				.map((text) => text.textContent)
				.join(' '),
			held: held.map((key) => key.dataset.modifier ?? key.dataset.deadState),
			said: figure.querySelector('figcaption .chosen').textContent,
			shiftButton: button('shift').getAttribute('aria-pressed'),
			role: drawing.getAttribute('role')
		};
	}, BOARD);
}

/** Do something that changes the layer, and wait for the caption that says it. */
async function after(page, act) {
	const before = await shown(page);
	await act();
	await page.waitForFunction(
		([selector, said]) =>
			document.querySelector(selector).querySelector('figcaption .chosen').textContent !== said,
		[BOARD, before.said]
	);
	return shown(page);
}

/** A mouse: Shift, both, then back; then a dead key. */
async function expectClicks(page) {
	const plain = await shown(page);
	assert.deepEqual(plain.held, []);
	const key = (mark, at = 0) =>
		page.locator(`${BOARD} .keyviz-root:visible [data-${mark}] .keyviz-cap`).nth(at);
	const shift = await after(page, () => key('modifier="shift"', 1).click());
	assert.deepEqual(shift.held, ['shift', 'shift'], 'either Shift lights both');
	assert.notEqual(shift.letters, plain.letters);
	assert.equal(shift.shiftButton, 'true');
	const both = await after(page, () => key('modifier="option"').click());
	assert.deepEqual(new Set(both.held), new Set(['shift', 'option']));
	await after(page, () => key('modifier="shift"').click());
	const back = await after(page, () => key('modifier="option"').click());
	assert.deepEqual([back.held, back.letters], [[], plain.letters], 'the same keys go back');
	const dead = await after(page, () => key('dead-state').click());
	assert.equal(dead.held.length, 1);
	assert.notEqual(dead.letters, plain.letters);
	const closed = await after(page, () => page.locator(`${BOARD} .keyviz-dead-open`).click());
	assert.equal(closed.letters, plain.letters);
}

/** A keyboard: one stop, the arrows between the keys, Space to press, the focus kept. */
async function expectKeyboard(page) {
	const focused = () =>
		page.evaluate(() => {
			const { dataset, attributes } = document.activeElement;
			return {
				press: dataset.modifier ?? dataset.deadState,
				pressed: attributes['aria-pressed']?.value,
				name: attributes['aria-label']?.value
			};
		});
	assert.equal((await shown(page)).role, 'toolbar');
	await page.locator(`${BOARD} .keyviz-root:visible [tabindex="0"]`).first().focus();
	const first = await focused();
	assert.ok(first.name, 'the key has a name');
	await page.keyboard.press('ArrowRight');
	const second = await focused();
	await after(page, () => page.keyboard.press('Space'));
	assert.deepEqual(await focused(), { ...second, pressed: 'true' }, 'the focus stays on the key');
	await after(page, () => page.keyboard.press('Enter'));
	assert.deepEqual(await focused(), second);
}

/** The bands and the gaps of a dead key are of one width, and both of the key's color. */
async function expectStripes(page) {
	const stripe = await page
		.locator(`${BOARD} .keyviz-root:visible .keyviz-dead-hatch`)
		.first()
		.evaluate((path) => {
			const [first, second] = path
				.getAttribute('d')
				.match(/M -?[\d.]+/g)
				.map((start) => Number(start.slice(2)));
			const { stroke, strokeOpacity } = getComputedStyle(path);
			return {
				share: (path.getAttribute('stroke-width') * Math.SQRT2) / (second - first),
				stroke,
				strokeOpacity: Number(strokeOpacity)
			};
		});
	assert.ok(Math.abs(stripe.share - 0.5) < 0.01, `a band is half of the step: ${stripe.share}`);
	assert.ok(stripe.stroke.startsWith('rgb') && stripe.strokeOpacity < 0.5, JSON.stringify(stripe));
}

/** Buttons as large as a finger do what the small keys do. */
async function expectButtons(page) {
	const buttons = page.locator(`${BOARD} .board-keys button`);
	const sizes = await buttons.evaluateAll((all) =>
		all.map((button) => button.getBoundingClientRect()).map(({ width, height }) => [width, height])
	);
	assert.ok(sizes.length >= 4, `${sizes.length} button(s)`);
	for (const size of sizes) assert.ok(Math.min(...size) >= TARGET, `a button of ${size}`);
	const plain = await shown(page);
	assert.equal(plain.role, 'img', 'under its buttons the drawing is a picture');
	const shift = await after(page, () => buttons.first().click());
	assert.deepEqual([shift.held, shift.shiftButton], [['shift', 'shift'], 'true']);
	const back = await after(page, () => buttons.first().click());
	assert.deepEqual([back.letters, back.shiftButton], [plain.letters, 'false']);
}

/** The keys of each page that draws a keyboard, on a computer. */
async function exercisePressedKeys(page, origin, basePath) {
	for (const route of PAGES) {
		await page.goto(origin + basePath + route, { waitUntil: 'networkidle' });
		await expectStripes(page);
		await expectClicks(page);
		await expectKeyboard(page);
	}
	await page.goto(origin + basePath + ARTICLE, { waitUntil: 'networkidle' });
	await expectStripes(page);
	await expectButtons(page);
}

/** On a phone, the buttons are there on every page. */
async function exercisePressedButtons(page, origin, basePath) {
	await page.goto(origin + basePath + PAGES[0], { waitUntil: 'networkidle' });
	await expectButtons(page);
}

module.exports = { exercisePressedKeys, exercisePressedButtons };
