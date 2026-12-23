// apps/ergotype/tests/web/e2e/ergotype.playwright.cjs

/**
 * ==============================================================================
 * MODULE: Typing Trainer Browser Regression
 * DESCRIPTION:
 * Drives the typing trainer ({lab.ui}/ergotype, maintainer 2026-12-20) in
 * Chromium from a loopback server:
 * 1. It renders ready in French, Ergopti selected by default, a text to type
 *    and the keyboard drawn by keyviz in the site's classic look (keyviz's
 *    contrast look under high contrast) with the next key marked.
 * 2. Pressing the physical keys of the expected characters (emulation: the
 *    keys' codes through Ergopti, Shift and AltGr held as needed) advances
 *    the text; a wrong key does not, flashes and counts one error.
 * 3. Finishing the text shows the result in a status line; Enter starts a
 *    new text; Tab leaves the field (WCAG 2.1.2).
 * 4. The exercise settings stand on one line, or two clean lines when narrow.
 *    The field holds the keyboard on open, after a new text and when the
 *    window comes back, unless a control is in use.
 * 5. « My system already uses this layout » takes the system's own text.
 * 6. ?layout=bepo trains bépo.
 * 7. In the app's window the host's layout is trained and the corpus tables
 *    come through the host (a stand-in WebView host); the page reads the
 *    driver's text, so a hotstring's or the repeat key's Backspace and text
 *    give the expected character with no error, and a driver's text without
 *    a physical key is typed as it is.
 * Page errors and requests outside the loopback origin fail the gate.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const http = require('node:http');
const path = require('node:path');
const { chromium } = require('playwright');
const { shared } = require('../integration/repo.cjs');

const TYPES = {
	'.html': 'text/html',
	'.js': 'text/javascript',
	'.css': 'text/css',
	'.json': 'application/json'
};
// The keys the page holds for each level of a stroke (the engine's keys.js levels).
const HELD = {
	base: [],
	shift: ['Shift'],
	altgr: ['AltRight'],
	shift_altgr: ['Shift', 'AltRight']
};

/** Serves the shared tree read-only on loopback. */
function serve() {
	const root = shared();
	const server = http.createServer((request, response) => {
		const pathname = decodeURIComponent(new URL(request.url, 'http://localhost').pathname);
		const file = path.resolve(root, pathname.slice(1));
		if (!file.startsWith(root + path.sep) || !fs.existsSync(file) || !fs.statSync(file).isFile()) {
			response.writeHead(404);
			response.end();
			return;
		}
		response.setHeader('Content-Type', TYPES[path.extname(file)] || 'application/octet-stream');
		fs.createReadStream(file).pipe(response);
	});
	return new Promise((resolve, reject) => {
		server.once('error', reject);
		server.listen(0, '127.0.0.1', () => resolve(server));
	});
}

/** Opens the trainer, waiting for its strings and its ready field. */
async function open(browser, origin, query) {
	const context = await browser.newContext({ viewport: { width: 1200, height: 1000 } });
	const page = await context.newPage();
	const errors = [];
	page.on('pageerror', (error) => errors.push(error.message));
	page.on('request', (request) => {
		if (!request.url().startsWith(origin + '/'))
			errors.push(`unexpected request: ${request.url()}`);
	});
	await page.goto(`${origin}/ui/ergotype/index.html${query}`);
	await page.waitForFunction(() => {
		const title = document.querySelector('.typing-trainer h1');
		return title && title.textContent && !title.textContent.startsWith('typing_trainer.');
	});
	await page
		.locator('#tr-input[data-train-state="ready"]:not(:disabled)')
		.waitFor({ state: 'attached' });
	return { page, errors, context };
}

/** What the page shows as typed (ins), the next character (mark) and the rest. */
async function progress(page) {
	return page.evaluate(() => {
		const text = document.getElementById('tr-text');
		return {
			done: text.querySelector('ins').textContent,
			current: text.querySelector('mark').textContent,
			rest: text.lastChild.nodeType === Node.TEXT_NODE ? text.lastChild.textContent : ''
		};
	});
}

/** The strokes of a character with the selected layout (the page's own index). */
async function strokesOf(page, char) {
	return page.evaluate((wanted) => {
		const select = document.getElementById('tr-layout');
		const layout = window.LAYOUT_ANALYSIS_DATA.layouts.find((entry) => entry.id === select.value);
		return (
			window.TYPING_TRAINER_KEYS.strokeIndex(layout, window.LAYOUT_TRY_TYPING).get(wanted) || null
		);
	}, char);
}

// Physical keys Playwright's key table lacks (the ISO key left of Z), pressed
// through the DevTools protocol with their code, as a real keyboard sends them.
const CDP_ONLY = new Set(['IntlBackslash']);
// The DevTools protocol's modifier bits.
const SHIFT_BIT = 8;

/** Presses one physical key, through Playwright or, for a key it lacks, the protocol. */
async function pressCode(page, code, shift) {
	if (!CDP_ONLY.has(code)) {
		await page.keyboard.press(code);
		return;
	}
	const session = await page.context().newCDPSession(page);
	const modifiers = shift ? SHIFT_BIT : 0;
	for (const type of ['rawKeyDown', 'keyUp'])
		await session.send('Input.dispatchKeyEvent', { type, code, key: 'Unidentified', modifiers });
	await session.detach();
}

/** Presses the physical keys of a character, its modifiers held. */
async function typeChar(page, char) {
	const strokes = await strokesOf(page, char);
	assert.ok(strokes, `the layout types « ${char} »`);
	for (const stroke of strokes) {
		for (const key of HELD[stroke.level]) await page.keyboard.down(key);
		await pressCode(page, stroke.code, HELD[stroke.level].includes('Shift'));
		for (const key of [...HELD[stroke.level]].reverse()) await page.keyboard.up(key);
	}
}

/**
 * The exercise settings (layout, import, drill, language) stand in clean
 * lines: the controls of a line share their top and foot, as their labels do.
 */
async function settingsAligned(page, what, lines) {
	const fields = await page.evaluate(() =>
		[...document.querySelectorAll('.tr-settings > fieldset > .tr-field')]
			.filter((field) => !field.hidden)
			.map((field) => {
				const control = field.querySelector('select, .tr-file').getBoundingClientRect();
				const label = field.querySelector('label:not(.tr-file)');
				return {
					top: Math.round(control.top),
					bottom: Math.round(control.bottom),
					label: label ? Math.round(label.getBoundingClientRect().top) : null
				};
			})
	);
	assert.equal(fields.length, 4, 'layout, import, drill and language');
	const rows = new Map();
	for (const field of fields) rows.set(field.bottom, [...(rows.get(field.bottom) || []), field]);
	assert.equal(rows.size, lines, `${what}: ${JSON.stringify(fields)}`);
	for (const row of rows.values()) {
		assert.equal(new Set(row.map((field) => field.top)).size, 1, `${what}: the controls align`);
		const labels = new Set(row.map((field) => field.label).filter((top) => top !== null));
		assert.ok(labels.size <= 1, `${what}: the labels align`);
	}
}

/** The id of the element that holds the keyboard. */
const activeId = (page) => page.evaluate(() => document.activeElement && document.activeElement.id);

const stat = (page, index) => page.locator('#tr-stats .tr-stat dd').nth(index).textContent();

async function ergopti(browser, origin) {
	const { page, errors, context } = await open(browser, origin, '?lang=fr');
	assert.equal(await page.inputValue('#tr-layout'), 'ergopti', 'Ergopti by default');
	assert.equal(
		await page.inputValue('#tr-drill'),
		'words_100',
		'the 100 most frequent words by default'
	);
	assert.equal(await page.locator('label[for="tr-input"]').count(), 1, 'the field has a label');
	assert.equal(await activeId(page), 'tr-input', 'the field takes the keyboard on open');
	await settingsAligned(page, 'one line at 1200 px', 1);
	await page.setViewportSize({ width: 560, height: 1000 });
	await settingsAligned(page, 'two lines at 560 px', 2);
	await page.setViewportSize({ width: 1200, height: 1000 });
	await page.locator('#tr-board .keyviz-board svg').waitFor();
	// The board's marks are redrawn after the text paints: wait for them.
	await page.locator('#tr-board .tr-next-key').waitFor();
	assert.equal(await page.locator('#tr-board .tr-next-key').count(), 1, 'the next key is marked');
	// The site's keyboard: keyviz's classic look, keycaps, the layout's name on Space.
	const look = () => page.getAttribute('#tr-board .keyviz-root', 'data-look');
	assert.equal(await look(), 'classic', "the keyboard has the site's classic look");
	assert.match(
		await page.locator('#tr-board [data-key-id="Space"]').textContent(),
		/Ergopti/,
		'the space bar names the layout'
	);
	await page.evaluate(() => (document.documentElement.dataset.a11yContrast = 'high'));
	await page.waitForFunction(
		() => document.querySelector('#tr-board .keyviz-root').dataset.look === 'contrast'
	);
	await page.evaluate(() => delete document.documentElement.dataset.a11yContrast);
	await page.waitForFunction(
		() => document.querySelector('#tr-board .keyviz-root').dataset.look === 'classic'
	);
	await page.focus('#tr-input');

	// Ergopti types e on the physical D key, whatever the system layout.
	const strokes = await strokesOf(page, 'e');
	assert.deepEqual(strokes, [{ code: 'KeyD', level: 'base' }], 'Ergopti e is on D');

	const before = await progress(page);
	await typeChar(page, before.current);
	const after = await progress(page);
	assert.equal(after.done, before.current, 'the expected character advances the text');
	assert.equal(
		await page.getAttribute('.typing-trainer', 'data-keyboard'),
		'below',
		'keyboard below by default'
	);
	const [stageTop, boardTop] = await page.evaluate(() => [
		document.querySelector('.tr-stage').getBoundingClientRect().top,
		document.querySelector('.tr-keyboard').getBoundingClientRect().top
	]);
	assert.ok(stageTop < boardTop, 'the text is above the keyboard');

	// A wrong key: the physical key of a character that is not expected.
	// It is held while the board is read: the board lights a key until shortly after its release.
	const wrongChar = [...'zwxkjq'].find((char) => char !== after.current);
	const [wrongStroke] = await strokesOf(page, wrongChar);
	assert.equal(wrongStroke.level, 'base', `« ${wrongChar} » is a key without a modifier`);
	await page.keyboard.down(wrongStroke.code);
	await page.locator('#tr-board .tr-key-wrong').waitFor();
	assert.deepEqual(await progress(page), after, 'a wrong key does not advance the text');
	assert.equal(await stat(page, 3), '1', 'the error counts');
	await page.locator('#tr-text.tr-flash').waitFor();
	await page.waitForFunction(() =>
		/Mauvaise touche/.test(document.getElementById('tr-announce').textContent)
	);
	await page.keyboard.up(wrongStroke.code);

	// The rest of the text, then the result.
	for (let state = await progress(page); state.current !== ''; state = await progress(page))
		await typeChar(page, state.current);
	await page.locator('#tr-results .tr-summary').waitFor();
	assert.match(await page.textContent('#tr-results'), /mots par minute/, 'the result is said');
	assert.equal(await page.getAttribute('#tr-results', 'role'), 'status');
	assert.ok(Number(await stat(page, 0)) > 0, 'a speed is measured');
	const finished = (await progress(page)).done;
	await page.keyboard.press('Enter');
	await page.waitForFunction(
		(old) =>
			document.querySelector('#tr-text ins').textContent === '' &&
			document.getElementById('tr-text').lastChild.textContent !== old,
		finished
	);
	assert.equal(await page.textContent('#tr-results'), '', 'Enter starts a new text');

	assert.equal(await activeId(page), 'tr-input', 'the new text keeps the keyboard in the field');

	// A driver's text without a physical key (a Windows packet) is typed as it is.
	const packet = await progress(page);
	assert.equal(
		(await driverTypes(page, [packet.current])).done,
		packet.current,
		'text without a key is taken as typed'
	);
	assert.equal(await page.isDisabled('#tr-native'), false, 'outside the app the toggle is free');

	// « New text »: the field takes the keyboard back once the text is ready.
	await page.click('#tr-new');
	await page.locator('#tr-input[data-train-state="ready"]:not(:disabled)').waitFor({
		state: 'attached'
	});
	await page.waitForFunction(() => document.activeElement.id === 'tr-input');
	// The window back in front gives the field the keyboard, not a control in use.
	await page.evaluate(() => {
		document.activeElement.blur();
		window.dispatchEvent(new FocusEvent('focus'));
	});
	assert.equal(await activeId(page), 'tr-input', 'the window coming back focuses the field');
	await page.focus('#tr-drill');
	await page.evaluate(() => window.dispatchEvent(new FocusEvent('focus')));
	assert.equal(await activeId(page), 'tr-drill', 'a control in use keeps the keyboard');

	// Tab leaves the field.
	await page.focus('#tr-input');
	await page.keyboard.press('Tab');
	assert.notEqual(
		await page.evaluate(() => document.activeElement.id),
		'tr-input',
		'Tab leaves the field'
	);

	// The system's own layout: the input's text is taken as it is.
	// The system toggle sits in « More options ».
	await page.click('.tr-more summary');
	await page.check('#tr-native');
	await page.focus('#tr-input');
	const native = await progress(page);
	await page.keyboard.type(native.current);
	assert.equal((await progress(page)).done, native.current, 'the system text advances the text');
	assert.deepEqual(errors, [], errors.join('\n'));
	await context.close();
}

async function bepo(browser, origin) {
	const { page, errors, context } = await open(browser, origin, '?lang=en&layout=bepo');
	assert.equal(await page.inputValue('#tr-layout'), 'bepo', '?layout= names the layout');
	assert.equal(await page.isChecked('#tr-native'), false, 'emulation by default');
	await page.focus('#tr-input');
	const before = await progress(page);
	await typeChar(page, before.current);
	assert.equal((await progress(page)).done, before.current, 'bépo types its own keys');
	assert.deepEqual(errors, [], errors.join('\n'));
	await context.close();
}

/**
 * Framed as the site frames it: once the page is loaded the field takes the
 * keyboard if nobody has it (maintainer, 2026-12-22), and leaves it to a
 * control of the page around that the visitor is using. A new text asked for
 * inside puts the keyboard in the field.
 */
async function framed(browser, origin) {
	const context = await browser.newContext({ viewport: { width: 1200, height: 1000 } });
	const host = `${origin}/framing-page`;
	const frame =
		'<iframe id="trainer" src="/ui/ergotype/index.html?lang=en" width="1000" height="900"></iframe>';
	const visit = async (body) => {
		const page = await context.newPage();
		await page.route(host, (route) => route.fulfill({ contentType: 'text/html', body }));
		await page.goto(host);
		const trainer = page.frameLocator('#trainer');
		await trainer
			.locator('#tr-input[data-train-state="ready"]:not(:disabled)')
			.waitFor({ state: 'attached' });
		return { page, trainer };
	};

	const free = await visit(frame);
	await free.trainer.locator('#tr-input:focus').waitFor({ state: 'attached' });

	const taken = await visit(`<input id="search" autofocus />${frame}`);
	// The field looks at the focus when its text is ready: let that turn end.
	await taken.trainer
		.locator('body')
		.evaluate(() => new Promise((done) => requestAnimationFrame(() => setTimeout(done))));
	assert.equal(
		await taken.page.evaluate(() => document.activeElement.id),
		'search',
		'a framed trainer leaves the focus to the control the visitor uses'
	);
	await taken.trainer.locator('#tr-new').click();
	await taken.trainer.locator('#tr-input:focus').waitFor({ state: 'attached' });
	await context.close();
}

/**
 * The app's window: a stand-in WebView host that answers the page as the
 * drivers do (initData with the layout in use after ready, the corpus tables
 * run in the page on studio_corpus), from a page served without its corpus
 * folder, so the tables can only come through the host.
 */
async function hosted(browser, origin) {
	const context = await browser.newContext({ viewport: { width: 1200, height: 1000 } });
	const page = await context.newPage();
	const errors = [];
	page.on('pageerror', (error) => errors.push(error.message));
	await page.route('**/layout_analysis/_generated/corpus_*.js', (route) => route.abort());
	const corpusDir = path.join(shared(), 'ui', 'layout_analysis', '_generated');
	await page.exposeFunction('__hostCorpus', (id) =>
		fs.readFileSync(path.join(corpusDir, `corpus_${id}.js`), 'utf8')
	);
	await page.addInitScript(() => {
		window.__posted = [];
		window.chrome = window.chrome || {};
		window.chrome.webview = {
			postMessage(raw) {
				const message = raw === 'ready' ? 'ready' : JSON.parse(raw);
				window.__posted.push(message);
				if (message === 'ready')
					setTimeout(() => window.initData({ layout: 'bepo', corpus_text: true }), 0);
				else if (message.action === 'studio_corpus')
					window.__hostCorpus(message.id).then((text) => {
						(0, eval)(text);
						window.studioCorpus({ request: message.request, ok: true });
					});
			}
		};
	});
	await page.goto(`${origin}/ui/ergotype/index.html?lang=fr`);
	await page.locator('#tr-input[data-train-state="ready"]:not(:disabled)').waitFor({
		state: 'attached'
	});
	assert.equal(await page.inputValue('#tr-layout'), 'bepo', 'the host names the layout in use');
	const posted = await page.evaluate(() => window.__posted);
	assert.equal(posted[0], 'ready', 'the page says ready to its host');
	assert.ok(
		posted.some((message) => message.action === 'studio_corpus'),
		'the corpus tables come through the host'
	);
	assert.notEqual((await progress(page)).current, '', 'a text is ready to type');

	// The driver types the trained layout: the page reads its text, said and locked.
	assert.equal(await page.isChecked('#tr-native'), true, 'the system text is read');
	assert.equal(await page.isDisabled('#tr-native'), true, 'while the driver types the layout');
	assert.equal(await page.isVisible('#tr-native-note'), false, 'its reason sits in the options');
	await page.click('.tr-more summary');
	assert.match(await page.textContent('#tr-native-note'), /hotstrings/, 'the reason is said');
	// The repeat key or a hotstring as the drivers deliver it: a character the
	// text does not hold, the driver's Backspace at once, then the right text.
	const before = await progress(page);
	const after = await driverTypes(page, ['★', '⌫', before.current]);
	assert.equal(after.done, before.current, 'the replacement types the expected character');
	assert.equal(await stat(page, 3), '0', 'a replacement is no error');
	await page.waitForTimeout(150);
	assert.equal(
		await page.locator('#tr-text.tr-flash').count(),
		0,
		'a replaced character never flashes'
	);
	// A wrong character the driver does not replace stays an error.
	const wrong = await driverTypes(page, ['★']);
	assert.equal(wrong.done, before.current, 'the wrong character does not advance');
	await page.locator('#tr-text.tr-flash').waitFor();
	assert.equal(await stat(page, 3), '1', 'it counts once nothing replaces it');
	assert.deepEqual(errors, [], errors.join('\n'));
	await context.close();
}

/**
 * Delivers, in one task as a driver does, text without a physical key (a
 * Windows packet: no code) and Backspaces (« ⌫ »); returns the progress.
 */
async function driverTypes(page, events) {
	await page.evaluate((list) => {
		const field = document.getElementById('tr-input');
		for (const what of list) {
			const key = what === '⌫' ? 'Backspace' : what;
			const code = what === '⌫' ? 'Backspace' : '';
			const down = new KeyboardEvent('keydown', { key, code, bubbles: true, cancelable: true });
			if (field.dispatchEvent(down) && what !== '⌫')
				field.dispatchEvent(
					new InputEvent('beforeinput', {
						inputType: 'insertText',
						data: what,
						bubbles: true,
						cancelable: true
					})
				);
			field.dispatchEvent(new KeyboardEvent('keyup', { key, code, bubbles: true }));
		}
	}, events);
	return progress(page);
}

(async () => {
	const server = await serve();
	const origin = `http://127.0.0.1:${server.address().port}`;
	const browser = await chromium.launch();
	try {
		await ergopti(browser, origin);
		await bepo(browser, origin);
		await framed(browser, origin);
		await hosted(browser, origin);
	} finally {
		await browser.close();
		server.close();
	}
	console.log(
		'[OK] typing trainer: Ergopti by default, the expected keys advance, a wrong key does not, the result is said.'
	);
})().catch((error) => {
	console.error(error);
	process.exitCode = 1;
});
