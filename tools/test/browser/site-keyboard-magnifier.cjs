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

/** The names of the characters, which the magnifier asks for once it shows. */
const CHARACTER_NAMES = '**/unicode_names.js*';
/** The frames a key stays in place before the pointer goes to it. */
const STILL_FRAMES = 5;
/** The turns of the promise queue the names of a key take, once their file is loaded; a few to spare. */
const NAME_TURNS = 20;

/** Where the magnifier and its key are; the key must be free, or it could not be clicked. */
async function expectKeyFree(page, board, id, when) {
	const [magnifier, key] = await page.evaluate(
		([root, keyId]) =>
			[`${root} .keyviz-magnifier`, `${root} [data-key-id="${keyId}"] > .keyviz-button`].map(
				(selector) => {
					const { top, bottom } = document.querySelector(selector).getBoundingClientRect();
					return { top, bottom };
				}
			),
		[board, id]
	);
	assert.ok(
		magnifier.bottom <= key.top || magnifier.top >= key.bottom,
		`The magnifier leaves ${id} free ${when}: ${JSON.stringify({ magnifier, key })}`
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

/**
 * The magnifier never covers its key: neither when it comes from the far edge
 * of the board, where it was narrower and so taller, nor when the names of the
 * characters arrive after it and give it more lines.
 */
async function exerciseMagnifierPlace(page, origin, basePath, visit) {
	const board = '#keyboard_presentation';
	const magnifier = page.locator(`${board} .keyviz-magnifier`);
	let release;
	const held = new Promise((resolve) => (release = resolve));
	// Dropping the route answers what is still held, and does not wait for this
	// handler: its own answers must be over by then.
	const answers = [];
	const hold = (route) => {
		const answer = held.then(() => route.continue());
		answers.push(answer);
		return answer;
	};
	await visit(page, origin, basePath, '/ergopti/presentation');
	await page.locator(`${board} [data-key-id="KeyA"]`).waitFor({ state: 'attached' });
	await page.route(CHARACTER_NAMES, hold);
	try {
		await pointAt(page.locator(`${board} [data-key-id="Backslash"]`));
		await magnifier.waitFor({ state: 'visible' });
		await expectKeyFree(page, board, 'Backslash', 'before its names');
		release();
		await magnifier.locator('.keyviz-mag-name', { hasText: 'CIRCUMFLEX' }).first().waitFor();
		await expectKeyFree(page, board, 'Backslash', 'with its names');
		// Every key, both ways, in the page: two hundred moves of the mouse would take a minute.
		// The mouse goes away first, or the key under it would take the magnifier back.
		await page.mouse.move(0, 0);
		const { keys, covered } = await page.evaluate(
			async ([root, turns]) => {
				const buttons = [...document.querySelectorAll(`${root} [data-key-id] > .keyviz-button`)];
				const shown = document.querySelector(`${root} .keyviz-magnifier`);
				const found = [];
				for (const button of [...buttons, ...buttons.toReversed()]) {
					button.dispatchEvent(new PointerEvent('pointerover', { bubbles: true }));
					// Its names come some turns later, before any drawing, and make the magnifier taller.
					for (let turn = 0; turn < turns; turn++) await null;
					const [over, under] = [shown, button].map((element) => element.getBoundingClientRect());
					const magnified = button.parentElement.classList.contains('keyviz-magnified');
					if (!magnified || (over.bottom > under.top && over.top < under.bottom))
						found.push(button.parentElement.dataset.keyId);
				}
				return { keys: buttons.length, covered: found };
			},
			[board, NAME_TURNS]
		);
		assert.ok(keys > 0, 'The board has keys to magnify');
		assert.deepEqual(covered, [], 'The magnifier covers none of the keys it magnifies');

		// The caption of a dead key moves no key: the pointer stays on the one it closes.
		await page.mouse.move(0, 0);
		const caption = page.locator(`${board} .keyviz-dead-panel`);
		const { x, y } = await page
			.locator(`${board} [data-key-id="Backslash"] > .keyviz-button`)
			.evaluate((key) => {
				const { x: left, y: top, width, height } = key.getBoundingClientRect();
				return { x: left + width / 2, y: top + height / 2 };
			});
		await page.mouse.click(x, y);
		await caption.waitFor({ state: 'visible' });
		assert.equal(
			await page.evaluate(
				([left, top]) =>
					document.elementFromPoint(left, top).closest('[data-key-id]')?.dataset.keyId,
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
	} finally {
		release();
		await Promise.allSettled(answers);
		await page.unroute(CHARACTER_NAMES, hold);
		await page.mouse.move(0, 0);
	}
}

module.exports = { exerciseMagnifierPlace };
