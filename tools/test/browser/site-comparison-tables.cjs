// tools/test/browser/site-comparison-tables.cjs

/**
 * ==============================================================================
 * MODULE: Site Comparison Table Checks
 * DESCRIPTION:
 * In every comparison our own row comes first and stays in sight, under the titles of
 * the columns, while the others scroll; it hides neither a third of the screen nor the
 * name that takes the focus; a name stands on the line of its row; and « Partly » opens,
 * from the keyboard, a note that says why, on the screen and without moving the table. On a low screen,
 * zoomed to 400 %, in very large text and on paper, nothing is stuck.
 * site-structure.playwright.cjs runs these.
 *
 * ROOT CAUSE ENCODED:
 * The maintainer saw, on 2026-12-29, a table without our app, whose names stood lower
 * than the rest of their row. On 2026-12-31 the names that took the focus went under the
 * head on the CI machines: their browsers ignored the margin of the name in a focus. The
 * room is the padding of the box since then. On 2027-01-01 WebKit was still red, because it
 * was measured before it scrolled, and a note left the screen of a phone in Chromium 145.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');

const PAGES = ['/compare/apps', '/compare/trainers', '/compare/remappers', '/compare'];
const PHONE = { width: 390, height: 844 };
const DESKTOP = { width: 1280, height: 720 };
/** What a visitor sees of a phone zoomed to 400 %, and of a phone held sideways. */
const LOW = [
	{ width: 320, height: 256 },
	{ width: 844, height: 390 }
];
/** The most of a screen the header and the head of a table may cover together. */
const COVERED = 1 / 3;
/** How far two first lines of one row may stand apart, in pixels: a rounding. */
const LEVEL = 1;
const BOX = '.stuck';
/** Words that take more lines, as with another font of the system or the spacing a visitor sets. */
const WIDE_WORDS = '* { letter-spacing: 0.3em !important; }';

/** Scrolls the box under the header, then its rows, and measures what stays. */
const measure = (page) =>
	page.locator(BOX).evaluateAll((boxes) =>
		boxes.map((box) => {
			const header = document.querySelector('header.top').getBoundingClientRect();
			const firstLine = (cell) => {
				const words = document.createTreeWalker(cell, NodeFilter.SHOW_TEXT);
				while (words.nextNode() && !words.currentNode.data.trim());
				const range = document.createRange();
				range.selectNodeContents(words.currentNode);
				return range.getClientRects()[0].bottom;
			};
			box.scrollIntoView();
			window.scrollBy(0, -header.height);
			box.scrollTop = box.scrollHeight;
			const head = box.querySelector('thead');
			const ours = head.rows[1];
			const rows = [ours, ...box.querySelectorAll('tbody tr')];
			return {
				name: box.getAttribute('aria-label'),
				ours: ours.classList.contains('ours'),
				scrolled: box.scrollTop,
				apart: Math.abs(head.getBoundingClientRect().top - box.getBoundingClientRect().top),
				covered: (header.height + head.offsetHeight) / window.innerHeight,
				uneven: rows
					.filter((row) => row.cells[1].textContent.trim() !== '')
					.map((row) => [
						row.cells[0].textContent.trim(),
						firstLine(row.cells[0]) - firstLine(row.cells[1])
					])
			};
		})
	);

/**
 * The names that end up under the head when the keyboard goes back up to them. Each is read
 * two frames after its focus: WebKit scrolls to a name as it draws, not as it takes the focus.
 */
const hiddenNames = (page) =>
	page.locator(BOX).evaluateAll(async (boxes) => {
		const drawn = () =>
			new Promise((done) => requestAnimationFrame(() => requestAnimationFrame(done)));
		const hidden = [];
		for (const box of boxes)
			for (const name of [...box.querySelectorAll('tbody th a')].reverse()) {
				name.focus();
				await drawn();
				const under = box.querySelector('thead').getBoundingClientRect().bottom;
				if (name.getBoundingClientRect().top < under - 1) hidden.push(name.textContent);
			}
		return hidden;
	});

/** How the head of each table is placed. */
const placed = (page) =>
	page
		.locator(`${BOX} thead, ${BOX} thead th:first-child`)
		.evaluateAll((parts) => [...new Set(parts.map((part) => getComputedStyle(part).position))]);

/** Our row, always in sight, on one screen. */
async function exerciseStuck(page, route) {
	const tables = await measure(page);
	assert.ok(tables.length > 0, `${route} has a table that keeps its head`);
	for (const table of tables) {
		const said = `${route} « ${table.name} »: ${JSON.stringify(table)}`;
		assert.ok(table.ours, `our row is the first: ${said}`);
		assert.ok(table.scrolled > 0, `the rows scroll: ${said}`);
		assert.ok(table.apart <= 2 * LEVEL, `the head stays at the top: ${said}`);
		assert.ok(table.covered <= COVERED, `a third of the screen at most: ${said}`);
		for (const [name, gap] of table.uneven)
			assert.ok(Math.abs(gap) <= LEVEL, `${name} stands ${gap} px off its row on ${route}`);
	}
	assert.deepEqual(await hiddenNames(page), [], `no name under the head on ${route}`);
}

/** A head made taller by its words still hides no name that takes the focus. */
async function exerciseWideWords(page, route) {
	const style = await page.addStyleTag({ content: WIDE_WORDS });
	await measure(page);
	assert.deepEqual(await hiddenNames(page), [], `no name under a taller head on ${route}`);
	await style.evaluate((element) => element.remove());
}

/** Two frames: before the first one, Chromium 143 still places a note without the scroll. */
const drawn = () => new Promise((done) => requestAnimationFrame(() => requestAnimationFrame(done)));

/** Every « Partly » of ours says why, in a note that fits the screen and closes with Escape. */
async function exerciseReasons(page, route) {
	const asks = page.locator(`${BOX} .ours .ask`);
	const head = page.locator(`${BOX} thead`).first();
	const height = () => head.evaluate((element) => element.offsetHeight);
	const before = await height();
	for (const ask of await asks.all()) {
		const note = page.locator(`[id="${await ask.getAttribute('popovertarget')}"]`);
		assert.equal(await note.isVisible(), false, `${route}: the note waits`);
		await ask.focus();
		await page.keyboard.press('Enter');
		assert.match((await note.innerText()).trim(), /\w/, `${route}: the note says why`);
		await page.evaluate(drawn);
		const box = await note.evaluate((element) => {
			const { left, top, right, bottom } = element.getBoundingClientRect();
			return { left, top, right: innerWidth - right, bottom: innerHeight - bottom };
		});
		const said = `${route}: the note stands on the screen ${JSON.stringify(box)}`;
		assert.ok(Math.min(...Object.values(box)) >= 0, said);
		assert.equal(await height(), before, `${route}: the head keeps its height`);
		await page.keyboard.press('Escape');
		assert.equal(await note.isVisible(), false, `${route}: Escape closes the note`);
	}
	return asks.count();
}

/** Nothing stuck where it would hide too much, nor on paper. */
async function exerciseFree(page, route) {
	for (const size of LOW) {
		await page.setViewportSize(size);
		assert.deepEqual(await placed(page), ['static'], `${route} at ${JSON.stringify(size)}`);
	}
	await page.setViewportSize(PHONE);
	await page.emulateMedia({ media: 'print' });
	assert.deepEqual(await placed(page), ['static'], `${route} on paper`);
	for (const note of await page.locator(`${BOX} .reasons`).all())
		assert.ok(await note.isVisible(), `${route}: paper shows why`);
	await page.emulateMedia({ media: null });
	for (const size of ['150', '200']) {
		await page.evaluate((value) => (document.documentElement.dataset.a11yText = value), size);
		assert.deepEqual(await placed(page), ['static'], `${route} with text at ${size} %`);
	}
}

/** Every comparison, on a computer and on a phone, in the two languages of the site. */
async function exerciseComparisonTables(page, origin, basePath) {
	const before = page.viewportSize();
	let reasons = 0;
	try {
		for (const route of PAGES.flatMap((path) => [path, `/fr${path}`])) {
			await page.goto(origin + basePath + route, { waitUntil: 'load' });
			for (const size of [DESKTOP, PHONE]) {
				await page.setViewportSize(size);
				await exerciseStuck(page, route);
				reasons += await exerciseReasons(page, route);
			}
			await exerciseWideWords(page, route);
			await exerciseFree(page, route);
		}
		assert.ok(reasons > 0, 'an answer of ours says why it is partly');
	} finally {
		await page.setViewportSize(before);
	}
}

module.exports = Object.freeze({ exerciseComparisonTables });
