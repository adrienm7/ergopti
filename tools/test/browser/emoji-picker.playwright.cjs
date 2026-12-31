// tools/test/browser/emoji-picker.playwright.cjs

/**
 * ==============================================================================
 * MODULE: Emoji Picker Window Behavior
 * DESCRIPTION:
 * Drives the shared emoji picker (common/ui/emoji_picker/) in Chromium as the
 * macOS and Linux hosts do, through the WebKit bridge emoji_picker_bridge:
 * 1. it opens on the recent emojis with the focus in the search, and draws no
 *    more of them than the host keeps;
 * 2. the keyboard alone reaches everything: a search and Enter, the arrows, the
 *    edges of a row and of the list, the groups, the skin tones, Escape;
 * 3. each message holds what the host needs: the emoji as written, the recent
 *    ones with it first, the skin tone chosen for all;
 * 4. a refusal is told and the window takes the next emoji.
 *
 * ROOT CAUSE ENCODED:
 * The picker is a grid whose rows follow the width of the window: counted
 * columns would send the down arrow to a neighbor on another screen. Two
 * thousand buttons drawn at once would delay each opening.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { WINDOWS } = require('./app-windows-fixtures.cjs');
const { englishStrings, runWindowCases, text } = require('./shared-page-server.cjs');

const fixture = WINDOWS.find(({ id }) => id === 'emoji_picker');
const EN = englishStrings();
/** What the fixture's host answers. */
const RECENTS = ['👍🏽', '🎉'];
const MOST = 24;
const SESSION = 'emoji-picker-1';

/** The emojis shown, as written. */
const shown = (page) => page.locator('#emojis button').allTextContents();

/** The emoji that has the focus, or the id of what has it. */
const focused = (page) =>
	page.evaluate(() => document.activeElement.dataset.emoji ?? document.activeElement.id);

/** How many emojis the first row holds, from where they are drawn. */
const columns = (page) =>
	page
		.locator('#emojis button')
		.evaluateAll((all) => all.filter((one) => one.offsetTop === all[0].offsetTop).length);

/** Presses keys one after the other. */
async function press(page, ...keys) {
	for (const key of keys) await page.keyboard.press(key);
}

runWindowCases(fixture, [
	[
		'opens on the recent emojis, the search focused, and draws no more than the host keeps',
		async ({ page }) => {
			const emojis = await shown(page);
			assert.deepEqual(emojis.slice(0, RECENTS.length), RECENTS);
			assert.equal(emojis.length, MOST, 'the usual emojis complete the recent ones');
			assert.equal(new Set(emojis).size, MOST, 'none comes twice');
			assert.equal(await page.locator('button.emoji').count(), MOST, 'nothing hidden is drawn');
			assert.equal(await focused(page), 'search');
			assert.equal(await page.title(), EN['emoji_picker.title']);
		}
	],
	[
		'types the first emoji a search finds, in the skin tone chosen for all',
		async ({ page, last }) => {
			await page.keyboard.type('waving hand');
			assert.equal((await shown(page))[0], '👋🏽');
			await page.waitForFunction(() => !SearchStatus.isWaiting());
			assert.match(await text(page, '#status'), /waving hand/);
			await press(page, 'Enter');
			assert.deepEqual(await last(), {
				action: 'pick',
				session: SESSION,
				emoji: '👋🏽',
				recents: ['👋🏽', ...RECENTS]
			});
			await press(page, 'Enter');
			const picks = await page.evaluate(
				() => window.messages.filter(({ action }) => action === 'pick').length
			);
			assert.equal(picks, 1, 'a second Enter before the answer types nothing');
		}
	],
	[
		'Enter types nothing before a search, nor when it finds nothing',
		async ({ page, last }) => {
			await press(page, 'Enter');
			await page.keyboard.type('qxqx');
			await press(page, 'Enter');
			assert.equal(await last(), 'ready');
			await page.waitForFunction(() => !SearchStatus.isWaiting());
			assert.equal(await text(page, '#status'), EN['emoji_picker.no_match']);
		}
	],
	[
		'moves by the rows as they are drawn, and comes back to the search',
		async ({ page, last }) => {
			await page.click('#group-1');
			const emojis = await shown(page);
			const wide = await columns(page);
			await page.focus('#search');
			await press(page, 'ArrowDown', 'ArrowRight', 'ArrowDown');
			assert.equal(await focused(page), emojis[wide + 1]);
			await press(page, 'End');
			assert.equal(await focused(page), emojis[2 * wide - 1]);
			await press(page, 'Home', 'ArrowLeft');
			assert.equal(
				await focused(page),
				emojis[wide - 1],
				'the left arrow goes on on the row above'
			);
			await press(page, 'Control+End', 'ArrowDown');
			assert.equal(await focused(page), emojis.at(-1), 'nothing is below the last row');
			await press(page, 'Control+Home', 'ArrowUp');
			assert.equal(await focused(page), 'search');
			await press(page, 'ArrowDown', 'Space');
			assert.equal((await last()).emoji, emojis[0]);
		}
	],
	[
		'the down arrow from above a shorter last row goes to the last emoji',
		async ({ page }) => {
			await page.keyboard.type('cat');
			const emojis = await shown(page);
			const wide = await columns(page);
			const left = emojis.length % wide;
			assert.ok(emojis.length > wide && left > 0 && left < wide, 'the last row is shorter');
			await press(page, 'ArrowDown');
			for (let row = 2; row < Math.ceil(emojis.length / wide); row += 1)
				await press(page, 'ArrowDown');
			await press(page, 'End', 'ArrowDown');
			assert.equal(await focused(page), emojis.at(-1));
		}
	],
	[
		'a letter typed on an emoji goes on in the search',
		async ({ page }) => {
			await page.keyboard.type('ca');
			await press(page, 'ArrowDown', 't');
			assert.equal(await page.inputValue('#search'), 'cat');
			await press(page, 'ArrowDown', 'Backspace');
			assert.equal(await page.inputValue('#search'), 'ca');
			assert.equal(await focused(page), 'search');
		}
	],
	[
		'the arrows change the group',
		async ({ page }) => {
			await page.focus('#group-0');
			await press(page, 'ArrowRight');
			assert.equal(await focused(page), 'group-1');
			assert.equal(await text(page, '#panel-title'), EN['emoji_picker.group.smileys']);
			assert.equal(await page.getAttribute('#group-1', 'aria-selected'), 'true');
			await press(page, 'End');
			assert.equal(await text(page, '#panel-title'), EN['emoji_picker.group.flags']);
			await press(page, 'ArrowRight');
			assert.equal(await text(page, '#panel-title'), EN['emoji_picker.recent']);
		}
	],
	[
		'opens the skin tones of an emoji, types one and steps back with Escape',
		async ({ page, last }) => {
			await page.keyboard.type('waving hand');
			await press(page, 'ArrowDown', 'Shift+Enter');
			assert.deepEqual(await page.locator('#tone-list button').allTextContents(), [
				'👋',
				'👋🏻',
				'👋🏼',
				'👋🏽',
				'👋🏾',
				'👋🏿'
			]);
			await press(page, 'Escape');
			assert.equal(await focused(page), '👋🏽', 'the focus comes back to the emoji');
			await press(page, 'Escape');
			assert.equal(await page.inputValue('#search'), '');
			assert.equal(await last(), 'ready', 'neither closed the window');
			await page.keyboard.type('waving hand');
			await press(page, 'ArrowDown', 'Shift+Enter', 'End', 'Enter');
			assert.equal((await last()).emoji, '👋🏿');
		}
	],
	[
		'the right button opens the skin tones, and an emoji without any keeps the list',
		async ({ page }) => {
			await page.click('#emojis button >> nth=0', { button: 'right' });
			assert.equal(await page.isVisible('#tones'), true);
			await press(page, 'Escape');
			await page.click('#emojis button >> nth=1', { button: 'right' });
			assert.equal(await page.isVisible('#tones'), false);
			assert.equal(await page.isVisible('#emojis'), true);
		}
	],
	[
		'keeps the skin tone chosen for all and draws the emojis with it',
		async ({ page, last }) => {
			await page.click('#group-2');
			assert.equal((await shown(page))[0], '👋🏽');
			await page.focus('#default-tone input:checked');
			await press(page, 'ArrowRight');
			assert.deepEqual(await last(), { action: 'tone', session: SESSION, tone: 4 });
			assert.equal((await shown(page))[0], '👋🏾');
		}
	],
	[
		'tells a refusal and takes the next emoji',
		async ({ page, last }) => {
			await page.click('#emojis button >> nth=1');
			await page.evaluate((state) => window.receiveEmojiPicker(state), {
				session: SESSION,
				recents: RECENTS,
				tone: 0,
				most: MOST,
				notice: 'emoji_picker.refused'
			});
			assert.equal(await text(page, '#status'), EN['emoji_picker.refused']);
			await page.click('#emojis button >> nth=0');
			assert.equal((await last()).emoji, RECENTS[0]);
		}
	],
	[
		'Escape and leaving the window close it',
		async ({ page, last }) => {
			await press(page, 'Escape');
			assert.deepEqual(await last(), { action: 'close', session: SESSION });
			await page.evaluate(() => {
				window.messages.length = 0;
				window.dispatchEvent(new Event('blur'));
			});
			assert.deepEqual(await last(), { action: 'close', session: SESSION });
		}
	]
]);
