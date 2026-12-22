// tools/test/browser/keyviz-partial-drawing.cjs

/**
 * ==============================================================================
 * MODULE: Keyboard Drawn Again Only Where It Changed
 * DESCRIPTION:
 * Types on the « Essayer » page and holds its keyviz board to two rules. Run by
 * studio-try.playwright.cjs.
 *
 * ROOT CAUSE:
 * Each key typed replaced the board's whole SVG to light one key, so the
 * browser styled, laid out and painted sixty: in the typing trainer, most of
 * the time between a key and its character on a slow processor (2026-12-22).
 *
 * WHAT IT PROVES, without a clock:
 * 1. a key typed replaces a few keys of the board, never all of them;
 * 2. the board is then exactly the one a whole drawing gives;
 * 3. a key the page or the board altered since the last drawing is drawn
 *    again, so no mark outlives the drawing that should erase it;
 * 4. a drawing keeps the focused key focused, and its magnifier.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');

// A key typed lights one key and puts out another.
const KEYS_PER_STROKE = 2;

/**
 * @param {import('playwright').Page} page - The « Essayer » page, ready to type.
 */
async function exercisePartialDrawing(page) {
	await page.evaluate(() => {
		const holder = document.getElementById('lt-board');
		window.__board = window.LAYOUT_KEYVIZ.controllerOf(holder);
		window.__svg = () => holder.querySelector('svg.keyviz');
	});
	await page.focus('#input-text');
	for (const stroke of ['KeyD', 'KeyF', 'Shift+KeyJ', 'KeyJ', 'KeyJ', 'Space']) {
		await page.evaluate(() => {
			window.__nodes = new Set(window.__svg().children);
		});
		await page.keyboard.press(stroke);
		const drawn = await page.evaluate(() => {
			const svg = window.__svg();
			const partial = svg.outerHTML;
			const fresh = [...svg.children].filter((node) => !window.__nodes.has(node)).length;
			// A board altered outside its keys is drawn whole again.
			svg.setAttribute('data-altered', '');
			window.__board.update({});
			const whole = window.__svg();
			return { fresh, same: partial === whole.outerHTML, replaced: whole !== svg };
		});
		assert.ok(drawn.replaced, `${stroke}: an altered board is drawn whole`);
		assert.ok(drawn.same, `${stroke}: the board is the one a whole drawing gives`);
		// Shift shows another level: the letters of every key may change.
		if (!stroke.startsWith('Shift'))
			assert.ok(drawn.fresh <= KEYS_PER_STROKE, `${stroke}: ${drawn.fresh} keys drawn again`);
	}
	const marks = await page.evaluate(() => {
		const keyOf = (id) => window.__svg().querySelector(`[data-key-id="${id}"]`);
		const kept = keyOf('KeyS');
		keyOf('KeyA').classList.add('page-mark');
		window.__board.update({});
		return { mark: keyOf('KeyA').classList.contains('page-mark'), kept: keyOf('KeyS') === kept };
	});
	assert.deepEqual(marks, { mark: false, kept: true }, 'a mark on a key ends with the drawing');
	const focus = await page.evaluate(() => {
		const controller = window.__board;
		const button = () => window.__svg().querySelector('.keyviz-button[tabindex="0"]');
		button().focus();
		const before = button().parentElement.dataset.keyId;
		const root = controller.element;
		const magnified = () => !root.querySelector('.keyviz-magnifier').hidden;
		const shown = magnified();
		controller.update({});
		return {
			kept: document.activeElement === button() && button().parentElement.dataset.keyId === before,
			magnifier: magnified() === shown
		};
	});
	assert.deepEqual(focus, { kept: true, magnifier: true }, 'the focused key keeps the focus');
}

module.exports = { exercisePartialDrawing };
