// tools/test/browser/shortcut-sequences-editor.playwright.cjs

/**
 * ==============================================================================
 * MODULE: Shortcut Sequence Editor In A Browser
 * DESCRIPTION:
 * Drives the shipped editor page (_shared/ui/shortcut_sequences_editor) in
 * Chromium with a recording host: what is pressed or composed becomes the
 * message the host binds, a conflict is named before the picker opens, a key
 * whose taps belong to a tap-hold is said, and every control works from the
 * keyboard alone, the focus kept across the page's redraws.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const http = require('node:http');
const path = require('node:path');
const { chromium } = require('playwright');
const { shared } = require('../../lib/paths.cjs');
const { fillCatalogue } = require('../../lib/products.cjs');
const { WINDOWS } = require('./app-windows-fixtures.cjs');

const ID = 'shortcut_sequences_editor';
const TYPES = { '.html': 'text/html', '.js': 'text/javascript', '.css': 'text/css' };
const LOCALES = shared('core', 'i18n', 'data', 'locales');
const strings = fillCatalogue(JSON.parse(fs.readFileSync(path.join(LOCALES, 'en.json'), 'utf8')));
const fixture = WINDOWS.find((one) => one.id === ID);

/** Serves the shared pages, and nothing outside their folder. */
function serve() {
	const root = shared('ui');
	const server = http.createServer((request, response) => {
		const file = path.join(root, decodeURIComponent(new URL(request.url, 'http://x').pathname));
		if (!file.startsWith(root + path.sep) || !fs.existsSync(file) || !fs.statSync(file).isFile()) {
			response.writeHead(404).end();
			return;
		}
		response.writeHead(200, { 'content-type': TYPES[path.extname(file)] || 'text/plain' });
		response.end(fs.readFileSync(file));
	});
	return new Promise((resolve) => server.listen(0, '127.0.0.1', () => resolve(server)));
}

/** Opens the page with the fixture's host, its messages recorded. */
async function open(browser, port, changes = {}) {
	const page = await browser.newPage();
	const failures = [];
	page.on('pageerror', (error) => failures.push(error.message));
	await page.addInitScript(
		({ words, host, overrides }) => {
			window._i18n_strings = words;
			window._i18n_locale = 'en';
			window.messages = [];
			const answer = new Function('return ' + host)();
			window.webkit = {
				messageHandlers: {
					shortcut_sequences_bridge: {
						postMessage: (message) => {
							window.messages.push(JSON.parse(JSON.stringify(message)));
							const receive = window.receiveShortcutSequences;
							window.receiveShortcutSequences = (state) => {
								window.hostState = { ...state, ...overrides };
								receive(window.hostState);
							};
							answer(message);
							window.receiveShortcutSequences = receive;
						}
					}
				}
			};
		},
		{ words: strings, host: fixture.host.toString(), overrides: changes }
	);
	await page.goto(`http://127.0.0.1:${port}/${ID}/index.html`);
	await page.waitForSelector('#bindings li');
	return { page, failures, last: () => page.evaluate(() => window.messages.at(-1)) };
}

const text = (page, selector) =>
	page.locator(selector).evaluate((node) => node.textContent.replace(/\s+/g, ' ').trim());

const session = 'shortcut-sequences-1';

/** Each case: its name, what it does with the page, the host state it changes. */
const CASES = [
	[
		'the bindings, their conflicts and the claimed taps are listed',
		async ({ page }) => {
			const rows = await page.locator('#bindings > li').allTextContents();
			assert.equal(rows.length, 4);
			assert.match(rows[0], /Ctrl \+ K, W, V/);
			assert.match(rows[1], /Ctrl \+ K, pressed 2 times/);
			assert.match(rows[1], /clashes with Ctrl \+ K, W, V/);
			assert.match(rows[2], /Shift, pressed 2 times/);
			assert.match(rows[2], /Left Shift already runs “Copy”/);
			assert.doesNotMatch(rows[2], /can never start/);
			assert.match(rows[3], /Left Ctrl \+ Left Shift, released together/);
			assert.match(rows[3], /also switches the keyboard layout with these keys: both/);
			assert.equal(await text(page, '#binding-2-toggle'), 'Switch off');
			assert.equal(await text(page, '#binding-3-toggle'), 'Switch off');
			assert.equal(await text(page, '#binding-0-toggle'), 'Remove');
		}
	],
	[
		'a shortcut whose every key is claimed is said to be dead',
		async ({ page }) =>
			assert.match(await text(page, '#bindings > li:nth-child(3)'), /can never start/),
		{ free_roles: ['alt'] }
	],
	[
		'a layout switch the host stops is said as such',
		async ({ page }) =>
			assert.match(await text(page, '#bindings > li:nth-child(4)'), /they only run its action/),
		{ layout_switch: { pairs: [['left_ctrl', 'left_shift']], stopped: true } }
	],
	[
		'two modifiers let go together are recorded, whichever goes first',
		async ({ page, last }) => {
			await page.focus('#record');
			await page.keyboard.press('Enter');
			await page.keyboard.down('ShiftRight');
			await page.keyboard.down('ControlLeft');
			await page.keyboard.up('ShiftRight');
			await page.keyboard.up('ControlLeft');
			assert.equal(await text(page, '#draft'), 'Left Ctrl + Right Shift, released together');
			await page.click('#choose');
			assert.deepEqual(await last(), {
				session,
				action: 'assign',
				trigger: 'release-left_ctrl-right_shift'
			});
		}
	],
	[
		'the same release is composed from two lists, in any order',
		async ({ page, last }) => {
			await page.click('#compose summary');
			await page.selectOption('#kind', 'release');
			await page.selectOption('#release-0', 'right_shift');
			await page.selectOption('#release-1', 'left_shift');
			assert.equal(await text(page, '#draft'), 'Left Shift + Right Shift, released together');
			await page.click('#choose');
			assert.equal((await last()).trigger, 'release-left_shift-right_shift');
			await page.selectOption('#release-0', 'left_shift');
			assert.equal(await page.isDisabled('#choose'), true, 'one key twice is no release');
		}
	],
	[
		'three quick taps recorded become a trigger to bind',
		async ({ page, last }) => {
			await page.focus('#record');
			await page.keyboard.press('Enter');
			assert.deepEqual(await last(), { session, action: 'recording', on: true });
			await page.keyboard.down('Control');
			for (let tap = 0; tap < 3; tap++) await page.keyboard.press('KeyC');
			await page.keyboard.up('Control');
			await page.waitForFunction(() => !document.getElementById('choose').disabled);
			assert.equal(await text(page, '#draft'), 'Ctrl + C, pressed 3 times');
			assert.deepEqual(await last(), { session, action: 'recording', on: false });
			await page.focus('#choose');
			await page.keyboard.press('Enter');
			assert.deepEqual(await last(), { session, action: 'assign', trigger: 'tap3-primary_c' });
		}
	],
	[
		'Tab leaves the recording: the focus is never trapped',
		async ({ page, last }) => {
			await page.focus('#record');
			await page.keyboard.press('Enter');
			await page.keyboard.press('Tab');
			assert.notEqual(await page.evaluate(() => document.activeElement.id), 'record');
			assert.deepEqual(await last(), { session, action: 'recording', on: false });
		}
	],
	[
		'Escape ends a recording, then closes the window',
		async ({ page, last }) => {
			await page.focus('#record');
			await page.keyboard.press('Enter');
			await page.keyboard.press('Escape');
			assert.deepEqual(await last(), { session, action: 'recording', on: false });
			await page.keyboard.press('Escape');
			assert.deepEqual(await last(), { action: 'cancel', session });
		}
	],
	[
		'a trigger is composed without pressing it',
		async ({ page, last }) => {
			await page.click('#compose summary');
			await page.selectOption('#kind', '5');
			await page.check('#step-0-alt');
			assert.equal(await text(page, '#draft'), 'Alt, pressed 5 times');
			await page.click('#choose');
			assert.deepEqual(await last(), { session, action: 'assign', trigger: 'tap5-alt' });
			await page.selectOption('#kind', 'sequence');
			await page.check('#step-0-primary');
			await page.selectOption('#step-0-key', 'k');
			await page.selectOption('#step-1-key', 'w');
			assert.equal(await text(page, '#draft'), 'Ctrl + K, W');
			assert.equal(await page.isDisabled('#choose'), true, 'a longer sequence starts the same way');
			assert.match(await text(page, '#draft-problems'), /clashes with Ctrl \+ K, W, V/);
		}
	],
	[
		'a taken slot and a bare key are refused with the reason',
		async ({ page }) => {
			await page.click('#compose summary');
			await page.check('#step-0-primary');
			await page.selectOption('#step-0-key', 'm');
			assert.match(
				await text(page, '#draft-problems'),
				/Ctrl \+ M already has a keyboard shortcut/
			);
			await page.uncheck('#step-0-primary');
			assert.match(await text(page, '#draft-problems'), /start with a modifier/);
			assert.equal(await page.isDisabled('#choose'), true);
		}
	],
	[
		'a new trigger says what it displaces',
		async ({ page }) => {
			await page.click('#compose summary');
			await page.selectOption('#kind', 'sequence');
			await page.check('#step-0-shift');
			await page.selectOption('#step-1-key', 's');
			assert.match(await text(page, '#draft-problems'), /Shift, pressed 2 times will stop working/);
			assert.equal(await page.isDisabled('#choose'), false);
		}
	],
	[
		'settings, options and group names are sent as they change',
		async ({ page, last }) => {
			await page.selectOption('#double_tap_window_ms', '500');
			assert.deepEqual(await last(), {
				session,
				action: 'setting',
				key: 'double_tap_window_ms',
				value: 500
			});
			await page.uncheck('#show_hints');
			assert.deepEqual(await last(), {
				session,
				action: 'setting',
				key: 'show_hints',
				value: false
			});
			await page.check('#leader-step-alt');
			assert.deepEqual(await last(), { session, action: 'setting', key: 'leader', value: 'alt' });
			await page.fill('#group-0', 'Panes');
			await page.press('#group-0', 'Tab');
			assert.deepEqual(await last(), {
				session,
				action: 'group',
				prefix: 'seq-primary_k-w',
				label: 'Panes'
			});
			await page.click('#binding-1-options');
			await page.check('#binding-1-swallow');
			await page.selectOption('#binding-1-scope', 'except');
			await page.click('#binding-1-save');
			assert.equal(await text(page, '#status'), 'Name at least one application.');
			await page.fill('#binding-1-apps', 'code,  firefox ,');
			await page.click('#binding-1-save');
			assert.deepEqual(await last(), {
				session,
				action: 'options',
				trigger: 'double-primary_k',
				swallow: true,
				scope: 'except',
				apps: ['code', 'firefox']
			});
		}
	],
	[
		'a redraw keeps the focus and an open panel, and says it',
		async ({ page }) => {
			await page.click('#binding-1-options');
			await page.focus('#binding-1-scope');
			await page.evaluate(() =>
				window.receiveShortcutSequences({ ...window.hostState, notice: 'saved' })
			);
			assert.equal(await page.evaluate(() => document.activeElement.id), 'binding-1-scope');
			assert.equal(await page.locator('#binding-1-details').evaluate((node) => node.open), true);
			assert.equal(await text(page, '#status'), 'Saved.');
			await page.evaluate(() =>
				window.receiveShortcutSequences({ ...window.hostState, notice: 'write_refused' })
			);
			assert.equal(await text(page, '#status'), 'The change could not be saved.');
			await page.evaluate(() =>
				window.receiveShortcutSequences({ ...window.hostState, session: 'stale', bindings: [] })
			);
			assert.equal(await page.locator('#bindings > li').count(), 4, 'another session is ignored');
		}
	]
];

async function main() {
	const server = await serve();
	const { port } = server.address();
	const browser = await chromium.launch({
		headless: true,
		...(process.env.CHROMIUM_EXECUTABLE ? { executablePath: process.env.CHROMIUM_EXECUTABLE } : {}),
		args: ['--no-sandbox']
	});
	let passed = 0;
	const check = async (name, run, changes) => {
		const world = await open(browser, port, changes);
		try {
			await run(world);
			assert.deepEqual(world.failures, [], 'the page raised nothing');
			passed += 1;
		} catch (error) {
			error.message = `${name}: ${error.message}`;
			throw error;
		} finally {
			await world.page.close();
		}
	};
	try {
		for (const [name, run, changes] of CASES) await check(name, run, changes);
	} finally {
		await browser.close();
		server.close();
	}
	console.log(`shortcut sequence editor in a browser: ${passed} passed`);
}

main().catch((error) => {
	console.error(error);
	process.exit(1);
});
