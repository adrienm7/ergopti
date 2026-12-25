// tools/test/browser/home-row.playwright.cjs

/**
 * ==============================================================================
 * MODULE: Home Row Window In A Browser
 * DESCRIPTION:
 * Drives the shipped window of the home row modifiers (_shared/ui/home_row) in
 * Chromium with a recording host: every control becomes the table the host
 * writes, only what differs from the defaults in it, a letter tried says what it
 * became and why, and the keyboard alone reaches every control.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { WINDOWS } = require('./app-windows-fixtures.cjs');
const { englishStrings, runWindowCases, text } = require('./shared-page-server.cjs');

const ID = 'home_row';
const strings = englishStrings();
const fixture = WINDOWS.find((one) => one.id === ID);
const { session, settings, board } = fixture.state;
const ON = { enabled: true, layer_one_shots: true };

const kept = (home_row) => ({ session, action: 'set', home_row });
const sent = (page) => page.evaluate(() => window.messages);
/** The host's answer: the fixture's state with these changes. */
const receive = (page, changes) =>
	page.evaluate((message) => window.receiveHomeRow(message), { ...fixture.state, ...changes });
const key = (page, code) => page.locator(`#board [data-key-id="${code}"]`);

/** Each case: its name and what it does with the page. */
const CASES = [
	[
		'every key says its hand and what it holds, and only one of the home row holds',
		async ({ page }) => {
			const name = (code) => key(page, code).locator('[aria-label]').getAttribute('aria-label');
			assert.match(await name('KeyF'), /^F, Left hand, While it is held: Shift$/);
			assert.match(await name('Semicolon'), /Right hand, While it is held: Super$/);
			assert.match(await name('KeyY'), /^Y, Right hand$/);
			assert.match(await name('Space'), /Both hands$/);
		}
	],
	[
		'the switches, the order and the times are kept, without what is the default',
		async ({ page, last }) => {
			await page.uncheck('#enabled');
			assert.deepEqual(await last(), kept({ layer_one_shots: true }));
			await page.uncheck('#opposite');
			assert.deepEqual(await last(), kept({ ...ON, opposite_hand: false }));
			await page.selectOption('#order', 'cags');
			assert.deepEqual(await last(), kept({ ...ON, preset: 'cags' }));
			await page.selectOption('#layer-hand', 'both');
			assert.deepEqual(await last(), kept({ ...ON, one_shot_hand: 'both' }));
			await page.fill('#hold_ms', '300');
			await page.keyboard.press('Tab');
			assert.deepEqual(await last(), kept({ ...ON, hold_ms: 300 }));
		}
	],
	[
		'a time out of its bounds is brought back within them, and an empty one is put back',
		async ({ page, last }) => {
			await page.fill('#hold_ms', '9999');
			await page.keyboard.press('Tab');
			assert.deepEqual(await last(), kept({ ...ON, hold_ms: board.bounds.hold_ms[1] }));
			const before = (await sent(page)).length;
			await page.fill('#quick_tap_ms', '');
			await page.keyboard.press('Tab');
			assert.equal((await sent(page)).length, before);
			assert.equal(await page.inputValue('#quick_tap_ms'), String(settings.quick_tap_ms));
		}
	],
	[
		'a key of the home row changes its modifier: the order is then the user’s own',
		async ({ page, last }) => {
			await key(page, 'KeyF').click();
			assert.equal(await page.evaluate(() => document.activeElement.id), 'chosen');
			assert.equal(await page.inputValue('#chosen'), 'shift');
			await page.selectOption('#chosen', '');
			const keys = { ...settings.keys, KeyF: '' };
			assert.deepEqual(await last(), kept({ ...ON, keys }));
			delete keys.KeyF;
			await receive(page, { settings: { ...settings, preset: undefined, keys } });
			assert.equal(await text(page, '#order option:checked'), 'My own choice');
		}
	],
	[
		'another key changes its hand, and Space has none to change',
		async ({ page, last }) => {
			await key(page, 'KeyY').click();
			await page.selectOption('#chosen', 'left');
			assert.deepEqual(await last(), kept({ ...ON, hands: { KeyY: 'left' } }));
			await key(page, 'Space').click();
			assert.match(await text(page, '#chosen-label'), /^Y/);
		}
	],
	[
		'the user’s fingering gives the hands, and is offered only when it differs',
		async ({ page, last }) => {
			await page.click('#fingering');
			assert.deepEqual(await last(), kept({ ...ON, hands: { KeyB: 'right' } }));
			await receive(page, {
				settings: { ...settings, hands: { ...settings.hands, KeyB: 'right' } }
			});
			assert.equal(await page.isVisible('#fingering'), false);
			await receive(page, { fingering: undefined });
			assert.equal(await page.isVisible('#fingering'), false);
		}
	],
	[
		'the defaults come back, and what is on stays on',
		async ({ page, last }) => {
			await receive(page, {
				settings: {
					...settings,
					hold_ms: 400,
					opposite_hand: false,
					hands: { ...settings.hands, KeyB: 'right' }
				}
			});
			await page.click('#defaults');
			assert.deepEqual(await last(), kept(ON));
		}
	],
	[
		'the field says what each letter became and why, the last one first',
		async ({ page, last }) => {
			await page.focus('#test');
			assert.deepEqual(await last(), { session, action: 'test', on: true });
			const tell = (decision) =>
				page.evaluate((message) => window.receiveHomeRow(message), { session, decision });
			await tell({ code: 'KeyA', became: 'letter', why: 'typing', waited: 0, modifier: 'super' });
			await tell({
				code: 'KeyF',
				became: 'modifier',
				why: 'delay',
				waited: 250,
				modifier: 'shift'
			});
			assert.deepEqual(await page.locator('#heard li').allTextContents(), [
				'F: ShiftHeld alone for 250 ms',
				'A: the letterStruck right after another key'
			]);
			for (let index = 0; index < 9; index++)
				await tell({ code: 'KeyA', became: 'letter', why: 'typing', waited: 0 });
			assert.equal(await page.locator('#heard li').count(), 6);
			await page.keyboard.press('Tab');
			assert.deepEqual(await last(), { session, action: 'test', on: false });
		}
	],
	[
		'every reason a driver gives has its words',
		async ({ page }) => {
			const engine = require('node:fs').readFileSync(
				require('../../lib/paths.cjs').shared('tap_hold', 'engine', 'home_row.lua'),
				'utf8'
			);
			const reasons = new Set(
				Object.keys(strings)
					.filter((name) => name.startsWith('home_row.why.'))
					.map((name) => name.slice('home_row.why.'.length))
			);
			assert.equal(reasons.size, 11);
			for (const why of reasons) assert.ok(engine.includes(`"${why}"`), `${why} is no reason`);
			assert.equal(await page.isVisible('#heard'), true);
		}
	],
	[
		'its keys go to the host with their time, and a deadline comes back as a tick',
		async ({ page }) => {
			await page.focus('#test');
			await page.keyboard.press('KeyF');
			const keys = (await sent(page)).filter((message) => message.action === 'key');
			assert.deepEqual(
				keys.map(({ code, value }) => [code, value]),
				[
					['KeyF', 1],
					['KeyF', 0]
				]
			);
			assert.ok(keys[1].at >= keys[0].at);
			await page.evaluate(
				(token) => window.receiveHomeRow({ session: token, deadline: performance.now() + 20 }),
				session
			);
			await page.waitForFunction(() => window.messages.at(-1).action === 'tick');
		}
	],
	[
		'a restart is offered only when the driver needs one',
		async ({ page, last }) => {
			assert.equal(await page.isVisible('#restart'), false);
			await receive(page, { platform: 'windows', needs_restart: true, notice: 'saved' });
			assert.equal(await text(page, '#status'), 'Saved.');
			await page.click('#restart');
			assert.deepEqual(await last(), { session, action: 'restart' });
		}
	],
	[
		'the focus stays on the control used when the host answers, and Escape closes',
		async ({ page, last }) => {
			await page.focus('#layer-hand');
			await receive(page, { notice: 'saved' });
			assert.equal(await page.evaluate(() => document.activeElement.id), 'layer-hand');
			await page.keyboard.press('Escape');
			assert.deepEqual(await last(), { session, action: 'cancel' });
		}
	]
];

runWindowCases(fixture, CASES);
