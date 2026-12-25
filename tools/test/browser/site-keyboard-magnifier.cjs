// tools/test/browser/site-keyboard-magnifier.cjs

/**
 * ==============================================================================
 * MODULE: Keyboard Magnifier
 * DESCRIPTION:
 * The magnifier of the site's keyboards never covers the key it magnifies, and
 * a dead key opened with the mouse stays under the pointer that closes it.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');

/** The page with a live keyboard, and that keyboard. */
const BOARD_ROUTE = '/developers/keyviz';
const BOARD = '[data-live-board]';
/** The frames a key stays in place before the pointer goes to it. */
const STILL_FRAMES = 5;

/** Where the magnifier and its key are; the key must be free, or it could not be clicked. */
async function expectKeyFree(page, id) {
	const [magnifier, key] = await page.evaluate(
		([root, keyId]) =>
			[`${root} .keyviz-magnifier`, `${root} [data-key-id="${keyId}"] > .keyviz-button`].map(
				(selector) => {
					const { top, bottom } = document.querySelector(selector).getBoundingClientRect();
					return { top, bottom };
				}
			),
		[BOARD, id]
	);
	assert.ok(
		magnifier.bottom <= key.top || magnifier.top >= key.bottom,
		`The magnifier leaves ${id} free: ${JSON.stringify({ magnifier, key })}`
	);
}

/**
 * In the page: puts an element in view and waits until it stays where it is. A
 * page opened again glides back to where it was left (scroll-behavior: smooth):
 * the pointer sent to a key then lands on the key of the next row.
 * @param {Element} element
 * @param {number} frames - How many frames in a row it must not move.
 */
function standStill(element, frames) {
	// An instant scroll ends the glide.
	element.scrollIntoView({ block: 'center', behavior: 'instant' });
	return new Promise((resolve) => {
		let still = 0;
		let last = null;
		const look = () => {
			const { top } = element.getBoundingClientRect();
			still = top === last ? still + 1 : 0;
			last = top;
			if (still >= frames) resolve();
			else requestAnimationFrame(look);
		};
		look();
	});
}

/** Sends the pointer to a key that stands still. */
async function pointAt(key) {
	await key.evaluate(standStill, STILL_FRAMES);
	await key.hover();
}

/** The magnifier never covers its key, even when it comes from the far edge of the board. */
async function exerciseMagnifierPlace(page, origin, basePath, visit) {
	const magnifier = page.locator(`${BOARD} .keyviz-magnifier`);
	await visit(page, origin, basePath, BOARD_ROUTE);
	await page.locator(BOARD).scrollIntoViewIfNeeded();
	await page.locator(`${BOARD} [data-key-id="KeyA"]`).waitFor({ state: 'attached' });
	await pointAt(page.locator(`${BOARD} [data-key-id="Backslash"]`));
	await magnifier.waitFor({ state: 'visible' });
	await expectKeyFree(page, 'Backslash');
	// Every key, both ways, in the page: two hundred moves of the mouse would take a minute.
	// The mouse goes away first, or the key under it would take the magnifier back.
	await page.mouse.move(0, 0);
	const { keys, covered } = await page.evaluate((root) => {
		const buttons = [...document.querySelectorAll(`${root} [data-key-id] > .keyviz-button`)];
		const shown = document.querySelector(`${root} .keyviz-magnifier`);
		const found = [];
		for (const button of [...buttons, ...buttons.toReversed()]) {
			button.dispatchEvent(new PointerEvent('pointerover', { bubbles: true }));
			const [over, under] = [shown, button].map((element) => element.getBoundingClientRect());
			const magnified = button.parentElement.classList.contains('keyviz-magnified');
			if (!magnified || (over.bottom > under.top && over.top < under.bottom))
				found.push(button.parentElement.dataset.keyId);
		}
		return { keys: buttons.length, covered: found };
	}, BOARD);
	assert.ok(keys > 0, 'The board has keys to magnify');
	assert.deepEqual(covered, [], 'The magnifier covers none of the keys it magnifies');

	// The caption of a dead key moves no key: the pointer stays on the one it closes.
	await page.mouse.move(0, 0);
	const caption = page.locator(`${BOARD} .keyviz-dead-panel`);
	const { x, y } = await page
		.locator(`${BOARD} [data-key-id="Backslash"] > .keyviz-button`)
		.evaluate((key) => {
			const { x: left, y: top, width, height } = key.getBoundingClientRect();
			return { x: left + width / 2, y: top + height / 2 };
		});
	await page.mouse.click(x, y);
	await caption.waitFor({ state: 'visible' });
	assert.equal(
		await page.evaluate(
			([left, top]) => document.elementFromPoint(left, top).closest('[data-key-id]')?.dataset.keyId,
			[x, y]
		),
		'Backslash',
		'The caption leaves the key under the pointer'
	);
	// A font that finishes loading redraws the board: the press under way keeps its key.
	await page.mouse.down();
	await page.evaluate(() => document.fonts.dispatchEvent(new Event('loadingdone')));
	await page.mouse.up();
	await caption.waitFor({ state: 'hidden' });
	await page.mouse.move(0, 0);
}

module.exports = { BOARD, BOARD_ROUTE, exerciseMagnifierPlace };
