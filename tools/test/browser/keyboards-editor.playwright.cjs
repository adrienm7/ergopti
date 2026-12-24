// tools/test/browser/keyboards-editor.playwright.cjs

/**
 * ==============================================================================
 * MODULE: Keyboards Editor In A Browser
 * DESCRIPTION:
 * Drives the shipped editor page (_shared/ui/keyboards_editor) in Chromium with
 * a recording host: a key chosen on the drawing, in the list or by pressing it
 * becomes the message the host writes, a shortcut is spelled as the file spells
 * it, and the keyboard alone reaches every control and is never trapped.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { chromium } = require('playwright');
const { WINDOWS } = require('./app-windows-fixtures.cjs');
const { englishStrings, serve, text } = require('./shared-page-server.cjs');

const ID = 'keyboards_editor';
const PAD = '046d_c31c';
const SESSION = 'keyboards-1';
const strings = englishStrings();
const fixture = WINDOWS.find((one) => one.id === ID);

/** Opens the page with the fixture's host, its messages recorded. */
async function open(browser, port) {
	const page = await browser.newPage();
	const failures = [];
	page.on('pageerror', (error) => failures.push(error.message));
	await page.addInitScript(
		({ words, host, bridge }) => {
			window._i18n_strings = words;
			window._i18n_locale = 'en';
			window.messages = [];
			const answer = new Function('return ' + host)();
			const postMessage = (message) => {
				window.messages.push(JSON.parse(JSON.stringify(message)));
				answer(message);
			};
			window.webkit = { messageHandlers: { [bridge]: { postMessage } } };
		},
		{ words: strings, host: fixture.host.toString(), bridge: fixture.bridge }
	);
	await page.goto(`http://127.0.0.1:${port}/${ID}/index.html`);
	await page.waitForSelector('#list li');
	return { page, failures, last: () => page.evaluate(() => window.messages.at(-1)) };
}

const asked = (action, rest) => ({ session: SESSION, action, keyboard: PAD, ...rest });
const key = (page, code) => page.locator(`#board [data-key-id="${code}"]`);

/** Each case: its name and what it does with the page. */
const CASES = [
	[
		'lists what is set, as the keyboard’s layout names the keys',
		async ({ page }) => {
			const lines = await page
				.locator('#list li > button:first-child')
				.evaluateAll((buttons) => buttons.map((button) => button.getAttribute('aria-label')));
			assert.equal(lines.length, 4);
			assert.match(lines[0], /^A: Copy, Hold: Ctrl$/);
			assert.match(lines[1], /^S: The key itself$/);
			assert.match(lines[2], /^F13: Paste$/);
			assert.match(lines[3], /^Ctrl \+ Shift \+ A: Cut$/);
		}
	],
	[
		'a key of the drawing is chosen, then its action, hold and return are asked for',
		async ({ page, last }) => {
			await key(page, 'KeyD').click();
			assert.equal(await text(page, '#chosen-title'), 'D');
			assert.equal(await text(page, '#chosen-tap'), 'The same as on the other keyboards');
			assert.equal(await page.isVisible('#clear'), false);
			await page.click('#choose');
			assert.deepEqual(await last(), asked('assign', { key: 'KeyD' }));
			await page.selectOption('#hold', 'layer:nav');
			assert.deepEqual(await last(), asked('hold', { key: 'KeyD', kind: 'layer', id: 'nav' }));
			await page.click('#plain');
			assert.deepEqual(await last(), asked('native', { key: 'KeyD' }));
			await key(page, 'KeyA').click();
			assert.equal(await page.inputValue('#hold'), 'modifier:ctrl');
			await page.click('#clear');
			assert.deepEqual(await last(), asked('clear', { key: 'KeyA' }));
		}
	],
	[
		'a line shows the key, its tap and its hold, and takes the setting away',
		async ({ page, last }) => {
			const line = page.locator('#list li').first();
			assert.deepEqual(await line.locator('button, span').allTextContents(), [
				'A',
				'Copy',
				'Ctrl',
				'×'
			]);
			await line.locator('.remove').click();
			assert.deepEqual(await last(), asked('clear', { key: 'KeyA' }));
			assert.equal(await page.isVisible('#chosen'), false, 'taking away is not choosing');
			await page.focus('#remove-KeyA');
			await page.evaluate(() => {
				const [pad, ...others] = window.lastState.keyboards;
				const keys = pad.keys.filter((one) => one.code !== 'KeyA');
				window.receiveKeyboards({ ...window.lastState, keyboards: [{ ...pad, keys }, ...others] });
			});
			assert.equal(await page.evaluate(() => document.activeElement.id), 'set-KeyS');
			await line.locator('.tap').click();
			assert.equal(await text(page, '#chosen-title'), 'S');
		}
	],
	[
		'a shortcut is spelled in the file’s order and has no hold',
		async ({ page, last }) => {
			await page.check('#modifier-shift');
			await page.check('#modifier-ctrl');
			await key(page, 'KeyA').click();
			assert.equal(await text(page, '#chosen-title'), 'Ctrl + Shift + A');
			assert.equal(await text(page, '#chosen-tap'), 'Cut');
			assert.equal(await page.isVisible('#hold'), false);
			await page.click('#choose');
			assert.deepEqual(await last(), asked('assign', { key: 'ctrl_shift_KeyA' }));
			await page.uncheck('#modifier-ctrl');
			assert.equal(await text(page, '#chosen-title'), 'Shift + A');
		}
	],
	[
		'a key pressed is chosen by its place, with the modifiers held',
		async ({ page }) => {
			await page.focus('#press');
			await page.keyboard.press('Enter');
			assert.equal(await page.getAttribute('#press', 'aria-pressed'), 'true');
			await page.keyboard.down('Control');
			await page.keyboard.press('KeyD');
			await page.keyboard.up('Control');
			assert.equal(await text(page, '#chosen-title'), 'Ctrl + D');
			assert.equal(await page.getAttribute('#press', 'aria-pressed'), 'false');
		}
	],
	[
		'a modifier key let go alone is itself, and a key no drawing has can be pressed',
		async ({ page }) => {
			await page.click('#press');
			await page.keyboard.press('ShiftLeft');
			assert.equal(await text(page, '#chosen-title'), 'Left Shift');
			await page.click('#press');
			// Playwright has no F13: the event a keyboard that has one sends.
			await page.dispatchEvent('#press', 'keydown', { code: 'F13', key: 'F13' });
			assert.equal(await text(page, '#chosen-title'), 'F13');
			assert.equal(await text(page, '#chosen-tap'), 'Paste');
		}
	],
	[
		'listening never traps the keyboard: Tab leaves, Escape stops, then closes',
		async ({ page, last }) => {
			await page.focus('#press');
			await page.keyboard.press('Enter');
			await page.keyboard.press('Tab');
			assert.equal(await page.getAttribute('#press', 'aria-pressed'), 'false');
			await page.focus('#press');
			await page.keyboard.press('Enter');
			await page.keyboard.press('Escape');
			assert.equal(await page.getAttribute('#press', 'aria-pressed'), 'false');
			assert.notEqual((await last()).action, 'cancel');
			await page.keyboard.press('Escape');
			assert.deepEqual(await last(), { action: 'cancel', session: SESSION });
		}
	],
	[
		'a key with no name is chosen by its number, and a wrong number says so',
		async ({ page, last }) => {
			await page.click('.numbered summary');
			await page.fill('#number', '01:0081');
			await page.keyboard.press('Enter');
			assert.equal(await page.getAttribute('#number', 'aria-invalid'), 'true');
			assert.match(await text(page, '#number-refused'), /^No key has this number/);
			assert.equal(await page.isVisible('#chosen'), false);
			for (const written of ['0C:0184', '0x000c 0x0184', 'c:184', 'c0184']) {
				await page.fill('#number', written);
				await page.click('#take-number');
				assert.equal(await text(page, '#chosen-title'), 'Key 0C:0184', written);
			}
			assert.equal(await page.isVisible('#number-refused'), false);
			await page.click('#choose');
			assert.deepEqual(await last(), asked('assign', { key: 'usage_000c_0184' }));
			await page.check('#modifier-ctrl');
			assert.equal(await text(page, '#chosen-title'), 'Ctrl + Key 0C:0184');
			await page.click('#choose');
			assert.deepEqual(await last(), asked('assign', { key: 'ctrl_usage_000c_0184' }));
		}
	],
	[
		'a key no window hears is named by the host, only while it is waited for',
		async ({ page, last }) => {
			const heard = (name) =>
				page.evaluate((key) => window.receiveKeyboards({ ...window.lastState, heard: key }), name);
			await heard('usage_000c_0184');
			assert.equal(await page.isVisible('#chosen'), false);
			await page.click('#press');
			assert.deepEqual(await last(), { session: SESSION, action: 'listen', on: true });
			await heard('ctrl_usage_000c_0184');
			assert.equal(await text(page, '#chosen-title'), 'Ctrl + Key 0C:0184');
			assert.equal(await page.getAttribute('#press', 'aria-pressed'), 'false');
			assert.deepEqual(await last(), { session: SESSION, action: 'listen', on: false });
		}
	],
	[
		'a keyboard is added, renamed and forgotten, and one not connected says so',
		async ({ page, last }) => {
			assert.match(await text(page, '#keyboard'), /This computer’s keyboard \(not connected\)/);
			await page.click('#add');
			assert.deepEqual(await last(), {
				session: SESSION,
				action: 'add',
				keyboard: '1a2b_3c4d'
			});
			await page.fill('#name', 'Shortcut pad');
			await page.keyboard.press('Tab');
			assert.deepEqual(await last(), asked('rename', { name: 'Shortcut pad' }));
			await page.click('#forget');
			assert.deepEqual(await last(), asked('remove'));
		}
	],
	[
		'the focus stays on the control used when the host answers',
		async ({ page }) => {
			await page.click('#set-F13');
			await page.evaluate(() => window.receiveKeyboards({ ...window.lastState, notice: 'saved' }));
			assert.equal(await page.evaluate(() => document.activeElement.id), 'set-F13');
			assert.equal(await text(page, '#status'), 'Saved.');
		}
	]
];

async function main() {
	const server = await serve();
	const browser = await chromium.launch();
	try {
		for (const [name, run] of CASES) {
			const opened = await open(browser, server.address().port);
			await opened.page.evaluate((state) => {
				window.lastState = state;
			}, fixture.state);
			await run(opened);
			assert.deepEqual(opened.failures, [], name);
			await opened.page.close();
			console.log(`[OK] ${name}`);
		}
	} finally {
		await browser.close();
		server.close();
	}
}

main().catch((error) => {
	console.error(error);
	process.exit(1);
});
