// tools/test/browser/site-keyboard-board.cjs

/**
 * ==============================================================================
 * MODULE: Site Keyboard Board Interactions
 * DESCRIPTION:
 * The site's keyboard drawings act like the display they replaced: a click on
 * a dead key shows what it gives and a second click (or Escape) goes back; a
 * click on Shift, AltGr or Command latches it, Shift and AltGr combine; the
 * board and the controls under it stay in step both ways, with the mouse and
 * with the keyboard alone. Hovering a key magnifies it with its characters'
 * code points and Unicode names, a legend explains the key and the colours,
 * the board downloads as SVG and PNG, and a drawing without the site's
 * controls offers its own layer and keyboard selectors. The boards keep the
 * look of Ergopti's first site (keyviz's classic look: finger hues, light
 * white type, black function keys, Option spelled out) on an Apple keyboard, with the
 * download buttons in a bar above the frame unless a page turns them off;
 * the accessibility menu's high contrast gives keyviz's contrast look. A
 * drawing left on a dead key another layout or version lacks goes back to
 * its keycap view when the header switches, without an error.
 *
 * FEATURES & RATIONALE:
 * 1. Expected characters come from the same .keylayout read by the same
 *    package, never from typed characters.
 * 2. Runs inside the site structure walk (site-structure.playwright.cjs), on
 *    the built site in Chromium and WebKit.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const repoPaths = require('../../lib/repo-paths.cjs');
const { exerciseMagnifierPlace } = require('./site-keyboard-magnifier.cjs');

const ERGOPTI_FILE = 'ergopti/ergopti.keylayout';
// The height of the legend and table disclosures' line under a site board.
const DISCLOSURE_LINE = 48;
// The longest walk the arrows may need from one key to another on an ISO board.
const MAX_ARROW_STEPS = 40;

/** The Ergopti model the presentation drawing shows. */
async function ergoptiModel() {
	const { parseKeylayout } = await import('@ergopti/keyviz');
	const text = fs.readFileSync(repoPaths.abs('layouts.registry', ERGOPTI_FILE), 'utf8');
	return parseKeylayout(text, { convention: 'iso' });
}

/**
 * The plus variant's hotstring overlays the site draws, derived by the site's
 * own module from the plus .keylayout and the extension's hotstring files.
 */
async function plusOverlays() {
	const path = require('node:path');
	const { pathToFileURL } = require('node:url');
	const { parseKeylayout } = await import('@ergopti/keyviz');
	const overlays = await import(
		pathToFileURL(repoPaths.abs('site.lib', 'keyboard', 'hotstringOverlays.js')).href
	);
	const registry = repoPaths.abs('layouts.registry');
	const index = JSON.parse(fs.readFileSync(path.join(registry, 'index.json'), 'utf8'));
	const ergopti = index.layouts.find((entry) => entry.id === 'ergopti');
	const plus = index.layouts.find(
		(entry) => ergopti.variants.includes(entry.id) && entry.geometry === ergopti.geometry
	);
	const model = parseKeylayout(fs.readFileSync(path.join(registry, plus.file), 'utf8'), {
		convention: plus.keycode_convention
	});
	const extension = path.join(registry, path.dirname(ergopti.file));
	const bindings = overlays.extensionBindings(
		fs.readFileSync(path.join(extension, 'manifest.toml'), 'utf8')
	);
	const files = Object.fromEntries(
		bindings.map((id) => [
			id,
			fs.readFileSync(path.join(extension, 'hotstrings', `${id}.toml`), 'utf8')
		])
	);
	return overlays.hotstringOverlayKeys(model, files);
}

/** Waits until the layer select of a drawing holds a value. */
async function expectLayer(page, id, value, why) {
	await page.waitForFunction(
		([selectId, expected]) => document.getElementById(selectId)?.value === expected,
		['keyboard-layer-' + id, value],
		{ timeout: 10000 }
	);
	assert.equal(await page.locator('#keyboard-layer-' + id).inputValue(), value, why);
}

/** Waits until a key's first legend reads a text. */
async function expectLegend(page, board, keyId, text, why) {
	await page.waitForFunction(
		([root, key, expected]) =>
			document.querySelector(`${root} [data-key-id="${key}"] .keyviz-legend`)?.textContent ===
			expected,
		[board, keyId, text],
		{ timeout: 10000 }
	);
	assert.ok(true, why);
}

/** The aria-pressed value of a key's button. */
function pressed(page, board, keyId) {
	return page
		.locator(`${board} [data-key-id="${keyId}"] > .keyviz-button`)
		.getAttribute('aria-pressed');
}

/** Moves the board's focus to a key with the arrow keys alone. */
async function walkTo(page, board, keyId) {
	for (let step = 0; step < MAX_ARROW_STEPS; step += 1) {
		const where = await page.evaluate(
			([root, target]) => {
				const focused = document.activeElement?.closest('[data-key-id]');
				const goal = document.querySelector(`${root} [data-key-id="${target}"] > .keyviz-button`);
				const centre = (element) => {
					const box = element.getBoundingClientRect();
					return { x: box.x + box.width / 2, y: box.y + box.height / 2 };
				};
				if (!focused) return null;
				const from = centre(focused.querySelector('.keyviz-button'));
				const to = centre(goal);
				return { at: focused.dataset.keyId, dx: to.x - from.x, dy: to.y - from.y };
			},
			[board, keyId]
		);
		assert.ok(where, 'The board has the focus');
		if (where.at === keyId) return;
		const horizontal = Math.abs(where.dx) > Math.abs(where.dy);
		const key = horizontal
			? where.dx > 0
				? 'ArrowRight'
				: 'ArrowLeft'
			: where.dy > 0
				? 'ArrowDown'
				: 'ArrowUp';
		await page.keyboard.press(key);
	}
	assert.fail(`The arrows reach ${keyId}`);
}

/**
 * The plus variant on the presentation drawing: its tap-hold keys (from the
 * drivers' defaults) and its « Virgule » and « Suffixes (À) » layers (from the
 * extension's hotstrings) are offered and drawn, and turning the variant off
 * takes the board back to its keycap view.
 */
async function exercisePlusLayers(page) {
	const board = '#keyboard_presentation';
	const layer = page.locator('#keyboard-layer-presentation');
	const plus = page.locator('#controls_presentation .keyboard-control-plus button');
	const tapHold = page.locator(`${board} [data-key-id="CapsLock"].keyviz-tap-hold`);
	const derived = await plusOverlays();
	await layer.selectOption('Visuel');
	await plus.click();
	await tapHold.waitFor({ state: 'attached' });
	for (const id of Object.keys(derived)) {
		await layer.selectOption(id);
		await expectLayer(page, 'presentation', id, `The ${id} layer is offered with the plus variant`);
		for (const [code, entry] of Object.entries(derived[id]).slice(0, 3))
			await expectLegend(page, board, code, entry.symbol, `${code} shows its ${id} hotstring`);
	}
	await plus.click();
	await expectLayer(page, 'presentation', 'Visuel', 'Without the plus variant its layers close');
	await tapHold.waitFor({ state: 'detached' });
	assert.equal(
		await layer.locator(`option[value="${Object.keys(derived)[0]}"]`).count(),
		0,
		'The standard layout offers no hotstring layer'
	);
}

/**
 * The presentation drawing and its controls: dead keys, latched modifiers,
 * their combination and the two-way sync, by mouse then by keyboard.
 */
async function exerciseBoardClicks(page, model) {
	const board = '#keyboard_presentation';
	const layer = page.locator('#keyboard-layer-presentation');
	await page.locator(`${board} [data-key-id="KeyA"]`).waitFor({ state: 'attached' });
	await layer.selectOption('Visuel');

	// A dead key opens, shows its outputs and its caption; a second click closes it.
	const [deadId, deadCells] = Object.entries(model.keys).find(
		([, cells]) => cells.base?.kind === 'dead' && cells.base.terminator === '^'
	);
	const state = deadCells.base.state;
	const outputs = model.deadKeys[state].keys;
	await page.locator(`${board} [data-key-id="${deadId}"]`).click();
	await expectLayer(page, 'presentation', 'dead:' + state, 'A dead key click moves the select');
	// Printed as the keycap view prints them: a letter whose Shift output is its capital shows the capital.
	const { base, shift } = outputs.KeyA;
	const keycap = shift && shift.text !== base.text && shift.text === base.text.toUpperCase();
	await expectLegend(
		page,
		board,
		'KeyA',
		keycap ? shift.text : base.text,
		'The board shows its outputs'
	);
	assert.equal(await pressed(page, board, deadId), 'true', 'The open dead key is pressed');
	assert.ok(await page.locator(`${board} .keyviz-dead-panel`).isVisible(), 'Its caption shows');
	await page.locator(`${board} [data-key-id="${deadId}"]`).click();
	await expectLayer(page, 'presentation', 'Visuel', 'A second click closes it');
	assert.ok(!(await page.locator(`${board} .keyviz-dead-panel`).isVisible()), 'The caption goes');

	// Shift latches, AltGr joins it, each releases on its own.
	await page.locator(`${board} [data-key-id="ShiftLeft"]`).click();
	await expectLayer(page, 'presentation', 'Shift', 'Shift latches');
	assert.equal(await pressed(page, board, 'ShiftLeft'), 'true');
	assert.equal(await pressed(page, board, 'ShiftRight'), 'true', 'Both Shift keys show it');
	await expectLegend(page, board, 'KeyA', model.keys.KeyA.shift.text, 'The Shift layer shows');
	await page.locator(`${board} [data-key-id="AltRight"]`).click();
	await expectLayer(page, 'presentation', 'ShiftAltGr', 'Shift then AltGr is Shift AltGr');
	assert.equal(await pressed(page, board, 'AltRight'), 'true');
	await page.locator(`${board} [data-key-id="ShiftLeft"]`).click();
	await expectLayer(page, 'presentation', 'AltGr', 'Releasing Shift keeps AltGr');
	await page.locator(`${board} [data-key-id="AltRight"]`).click();
	await expectLayer(page, 'presentation', 'Visuel', 'Releasing AltGr comes back');
	// The store keeps the first site's name of the shortcut layer; a Mac opens it with Command.
	await page.locator(`${board} [data-key-id="MetaLeft"]`).click();
	await expectLayer(page, 'presentation', 'Ctrl', 'Command latches alone');
	await page.locator(`${board} [data-key-id="MetaLeft"]`).click();
	await expectLayer(page, 'presentation', 'Visuel');

	// The controls move the board.
	await layer.selectOption('ShiftAltGr');
	await page.waitForFunction(
		(root) =>
			document
				.querySelector(`${root} [data-key-id="AltRight"] > .keyviz-button`)
				?.getAttribute('aria-pressed') === 'true',
		board
	);
	assert.equal(await pressed(page, board, 'ShiftLeft'), 'true', 'The select latches the board');
	await layer.selectOption('dead:' + state);
	await page.waitForFunction(
		([root, key]) =>
			document
				.querySelector(`${root} [data-key-id="${key}"] > .keyviz-button`)
				?.getAttribute('aria-pressed') === 'true',
		[board, deadId]
	);
	await layer.selectOption('Visuel');

	// The keyboard alone: arrows, Enter, Space and Escape.
	await page.locator(`${board} .keyviz-button[tabindex="0"]`).focus();
	await walkTo(page, board, 'ShiftLeft');
	await page.keyboard.press('Enter');
	await expectLayer(page, 'presentation', 'Shift', 'Enter latches Shift');
	await walkTo(page, board, 'AltRight');
	await page.keyboard.press(' ');
	await expectLayer(page, 'presentation', 'ShiftAltGr', 'Space latches AltGr with it');
	await page.keyboard.press('Escape');
	await expectLayer(page, 'presentation', 'Visuel', 'Escape releases every modifier');
	await walkTo(page, board, deadId);
	await page.keyboard.press('Enter');
	await expectLayer(page, 'presentation', 'dead:' + state, 'Enter opens the dead key');
	await page.keyboard.press('Escape');
	await expectLayer(page, 'presentation', 'Visuel', 'Escape closes it');
}

/** Hovering magnifies a key; the legend explains; the board downloads. */
async function exerciseBoardTools(page) {
	const board = '#keyboard_presentation';
	await page.locator(`${board} [data-key-id="KeyA"]`).hover();
	const magnifier = page.locator(`${board} .keyviz-magnifier`);
	await magnifier.waitFor({ state: 'visible' });
	assert.match(await magnifier.textContent(), /U\+00[0-9A-F]{2}/, 'Code points are shown');
	await page.waitForFunction(
		(root) =>
			/LATIN (SMALL|CAPITAL) LETTER/.test(
				document.querySelector(`${root} .keyviz-magnifier`)?.textContent ?? ''
			),
		board,
		{ timeout: 30000 }
	);
	const legend = page.locator(`${board} details.keyviz-key-legend`);
	assert.equal(await legend.evaluate((node) => node.open), false, 'The legend starts folded');
	await legend.locator('summary').click();
	assert.equal(await legend.evaluate((node) => node.open), true, 'Its summary unfolds it');
	await page.locator('#keyboard-layer-presentation').selectOption('Primary');
	await page.waitForFunction(
		(root) => document.querySelector(`${root} details.keyviz-key-legend`)?.open === true,
		board
	);
	await page.locator('#keyboard-layer-presentation').selectOption('Visuel');
	assert.ok(
		(await legend.locator('.keyviz-legend-colors .keyviz-swatch').count()) >= 10,
		'The finger colours are explained'
	);
	for (const [button, extension] of [
		['.keyviz-export-svg', '.svg'],
		['.keyviz-export-png', '.png']
	]) {
		const [download] = await Promise.all([
			page.waitForEvent('download'),
			page.locator(`${board} ${button}`).click()
		]);
		assert.ok(download.suggestedFilename().endsWith(extension), 'Downloads a ' + extension);
		const file = await download.path();
		const bytes = fs.readFileSync(file);
		if (extension === '.svg')
			assert.match(bytes.toString('utf8'), /^<svg[^>]*xmlns=/, 'A standalone SVG');
		else assert.equal(bytes.subarray(1, 4).toString('latin1'), 'PNG', 'A PNG image');
	}
}

/** A drawing without the site's controls has its own selectors, in step with its store. */
async function exerciseBoardSelectors(page, model) {
	const board = '#keyboard_roulements';
	const select = page.locator(`${board} .keyviz-layer-control select`);
	await select.waitFor({ state: 'attached' });
	await select.selectOption('shift');
	await expectLegend(
		page,
		board,
		'KeyA',
		model.keys.KeyA.shift.text,
		'The built-in selector shows Shift'
	);
	await page.locator(`${board} [data-key-id="ShiftLeft"]`).click();
	await page.waitForFunction(
		(root) => document.querySelector(`${root} .keyviz-layer-control select`)?.value === 'all',
		board
	);
	const { platformGeometry } = await import('@ergopti/keyviz');
	const siteGeometry = platformGeometry('macos');
	const geometry = page.locator(`${board} .keyviz-geometry-control select`);
	assert.equal(await geometry.inputValue(), siteGeometry, 'The boards start as a Mac keyboard');
	await geometry.selectOption('ergodox');
	await page.locator(`${board} svg.keyviz-geometry-ergodox`).waitFor({ state: 'attached' });
	await geometry.selectOption(siteGeometry);
	await page.locator(`${board} svg.keyviz-geometry-${siteGeometry}`).waitFor({ state: 'attached' });
}

/** The computed value of a CSS property of the first element a selector matches. */
function computed(page, selector, property) {
	return page.evaluate(
		([target, name]) => {
			const element = document.querySelector(target);
			return element ? getComputedStyle(element).getPropertyValue(name) : null;
		},
		[selector, property]
	);
}

/** The board is a compact Mac keyboard (maintainer, 2026-12-23): its bottom row, and no function row. */
async function exerciseMacBottomRow(page, board) {
	for (const [key, word] of [
		['ControlLeft', 'Ctrl'],
		['AltLeft', 'Option'],
		['MetaLeft', '⌘'],
		['MetaRight', '⌘'],
		['AltRight', 'Option']
	])
		await expectLegend(page, board, key, word, `The bottom row reads ${word}`);
	for (const absent of ['ControlRight', 'ContextMenu', 'Escape', 'F1'])
		assert.equal(
			await page.locator(`${board} [data-key-id="${absent}"]`).count(),
			0,
			`A compact Mac keyboard drawn without its function row has no ${absent}`
		);
	for (const half of ['ArrowUp', 'ArrowDown'])
		assert.equal(
			await page.locator(`${board} [data-key-id="${half}"] > .keyviz-button`).getAttribute('role'),
			'img',
			`${half} is too small to be a button`
		);
	const spaceUnits = await page.evaluate((root) => {
		const width = (id) =>
			document.querySelector(`${root} [data-key-id="${id}"] .keyviz-cap`).getBoundingClientRect()
				.width;
		return width('Space') / width('KeyA');
	}, board);
	// Five keys and the four gaps between them, a gap being 0.1 of a unit.
	assert.ok(Math.abs(spaceUnits - 4.9 / 0.9) < 0.05, `A space bar of five keys: ${spaceUnits}`);
}

/**
 * The presentation board has the first site's look, its downloads in a bar
 * above the frame; high contrast switches it to the contrast look and back.
 */
async function exerciseBoardLook(page) {
	const board = '#keyboard_presentation';
	await page.locator(`${board} [data-key-id="KeyA"]`).waitFor({ state: 'attached' });
	assert.equal(
		await page.locator(`${board} .keyviz-root`).getAttribute('data-look'),
		'classic',
		'The site draws the classic look'
	);
	// hsla(0, 100%, 70%, 35%): the left index finger's red, translucent.
	assert.equal(
		await computed(page, `${board} [data-key-id="KeyR"] .keyviz-cap`, 'fill'),
		'rgba(255, 102, 102, 0.35)',
		'A left index key is the first site red'
	);
	assert.equal(
		await computed(page, `${board} [data-key-id="ShiftLeft"] .keyviz-cap`, 'fill'),
		'rgb(10, 10, 10)',
		'Function keys are black'
	);
	assert.equal(
		await computed(page, `${board} [data-key-id="KeyA"] .keyviz-legend`, 'font-weight'),
		'300'
	);
	assert.match(
		await computed(page, `${board} [data-key-id="KeyA"] .keyviz-legend`, 'font-family'),
		/^"?Noto Sans"?/,
		'The light type is Noto Sans'
	);
	await exerciseMacBottomRow(page, board);

	// The downloads show by default, in a bar above the frame and outside it.
	const toolbar = page.locator(`${board} .keyviz-toolbar`);
	assert.ok(await toolbar.isVisible(), 'The download bar shows by default');
	assert.equal(await toolbar.locator('.keyviz-export').count(), 2, 'SVG and PNG');
	const [bar, frame] = await Promise.all([
		toolbar.boundingBox(),
		page.locator(`${board} .keyviz-board`).boundingBox()
	]);
	assert.ok(bar.y + bar.height <= frame.y, 'The bar sits above the frame');

	// High contrast draws the contrast look, and leaving it the classic look again.
	const look = () => page.locator(`${board} .keyviz-root`).getAttribute('data-look');
	await page.evaluate(() => document.documentElement.setAttribute('data-a11y-contrast', 'high'));
	await page.waitForFunction(
		(root) => document.querySelector(`${root} .keyviz-root`)?.dataset.look === 'contrast',
		board
	);
	assert.equal(await look(), 'contrast');
	await page.evaluate(() => document.documentElement.removeAttribute('data-a11y-contrast'));
	await page.waitForFunction(
		(root) => document.querySelector(`${root} .keyviz-root`)?.dataset.look === 'classic',
		board
	);
}

/**
 * The presentation board's metrics are the first site's (a2dea9b9fb), in
 * its key unit, a sixteenth of 40vw + 25vh: keys 0.9 of it with corners of
 * 0.064, Noto Sans 300 at 0.4, the label centred 0.434 below the key's
 * top (its middle, raised as the first site's line box), the frame the Mac board's 14.5 units plus a padding of 0.32 on each side and a 1 px
 * border, the option bar 5vh under the frame. The tolerance is the pixel
 * rounding of the first site's own drawing.
 */
async function exerciseBoardMetrics(page) {
	const board = '#keyboard_presentation';
	await page.locator(`${board} [data-key-id="Backquote"]`).waitFor({ state: 'attached' });
	await page.mouse.move(0, 0);
	const m = await page.evaluate((root) => {
		const box = (element) => element.getBoundingClientRect();
		const host = document.querySelector(root);
		const frame = box(host.querySelector('.keyviz-board'));
		const cap = host.querySelector('[data-key-id="Backquote"] .keyviz-cap');
		const svg = host.querySelector('svg.keyviz');
		const scale = box(svg).width / svg.viewBox.baseVal.width;
		const legend = host.querySelector('[data-key-id="KeyA"] .keyviz-slot-single');
		const style = getComputedStyle(legend);
		const bar = host.nextElementSibling;
		return {
			vw: innerWidth,
			vh: innerHeight,
			frame: { x: frame.x, y: frame.y, w: frame.width, bottom: frame.bottom },
			cap: { x: box(cap).x, y: box(cap).y, w: box(cap).width, h: box(cap).height },
			radius: Number(cap.getAttribute('rx')) * scale,
			// The text's anchor, not its glyph box: a served copy without the web
			// font (an offline run) draws another font's line box.
			legendCentre: Number(legend.getAttribute('y')) * scale,
			font: style.fontFamily,
			weight: style.fontWeight,
			size: parseFloat(style.fontSize) * scale,
			barTop: bar?.matches('.keyboard-controls') ? box(bar).y : null,
			// The key typing « . » and, with Shift, « : »: stacked as the first site drew it.
			stack: [...host.querySelectorAll('.keyviz-key')]
				.map((element) => [...element.querySelectorAll('.keyviz-stacked')])
				.filter((texts) => texts.map((text) => text.textContent).join('') === '.:')
				.map(([bottom, top]) => ({
					top: Number(top.getAttribute('y')) * scale,
					bottom: Number(bottom.getAttribute('y')) * scale,
					size: Number(top.getAttribute('font-size')) * scale,
					weight: getComputedStyle(top).fontWeight
				}))[0],
			corners: host.querySelectorAll('.keyviz-corner').length
		};
	}, board);
	// The first site's unit: 40vw + 25vh (vw counts the scroll bar, as innerWidth does).
	const unit = (0.4 * m.vw + 0.25 * m.vh) / 16;
	const near = (actual, expected, what, tolerance = 0.75) =>
		assert.ok(
			Math.abs(actual - expected) <= tolerance,
			`${what}: ${actual.toFixed(2)} px, the first site ${expected.toFixed(2)} px`
		);
	const key = m.cap.w / 0.9;
	near(key, unit, 'Key unit', 0.2);
	near(m.cap.h, 0.9 * key, 'Key height');
	near(m.radius, 0.064 * key, 'Key corner radius', 0.3);
	near(m.size, 0.4 * key, 'Character size', 0.3);
	assert.equal(m.weight, '300', 'Light characters');
	assert.match(m.font, /^"?Noto Sans"?/, 'Noto Sans characters');
	// The key's middle, raised 0.04 of the character size (the first site's line box).
	near(m.legendCentre, 0.45 * key - 0.04 * 0.4 * key, 'Character centre under the key top', 0.3);
	near(m.cap.x - m.frame.x, 1 + 0.32 * key + 0.05 * key, 'First key inside the frame');
	near(m.frame.w, 14.5 * key + 2 * 0.32 * key + 2, 'Frame width', 1.5);
	// A Shift output stacked over its base: 0.7 of a character, medium, its
	// glyphs centred 0.329 and 0.639 down the key; no Shift corner anywhere.
	assert.ok(m.stack, 'The « : » over « . » key is stacked');
	near(m.stack.size, 0.7 * 0.4 * key, 'Stacked character size', 0.3);
	assert.equal(m.stack.weight, '500', 'Medium stacked characters');
	near(m.stack.top, 0.329 * 0.9 * key, 'Stacked Shift centre', 0.3);
	near(m.stack.bottom, 0.639 * 0.9 * key, 'Stacked base centre', 0.3);
	assert.equal(m.corners, 0, 'No Shift corner legend');
	assert.ok(m.barTop !== null, 'The option bar follows the board');
	// 5vh, or the line of disclosures under the frame when it is taller (a 44 px
	// target and its 4 px margin, siteKeyboard.css).
	near(
		m.barTop - m.frame.bottom,
		Math.max(0.05 * m.vh, DISCLOSURE_LINE),
		'Option bar under the frame',
		1.5
	);
}

/** The linear light of one sRGB channel, 0 to 255. */
function linearLight(value) {
	const v = value / 255;
	return v <= 0.04045 ? v / 12.92 : ((v + 0.055) / 1.055) ** 2.4;
}

/** The contrast of white type on an sRGB colour (WCAG 2.2). */
function whiteTypeContrast(colour) {
	const [r, g, b] = colour.map(linearLight);
	return 1.05 / (0.2126 * r + 0.7152 * g + 0.0722 * b + 0.05);
}

/** OKLab lightness of an sRGB colour, channels 0 to 255. */
function oklabLightness(colour) {
	const [r, g, b] = colour.map(linearLight);
	const l = Math.cbrt(0.4122214708 * r + 0.5363325363 * g + 0.0514459929 * b);
	const m = Math.cbrt(0.2119034982 * r + 0.6806995451 * g + 0.1073969566 * b);
	const s = Math.cbrt(0.0883024619 * r + 0.2817188376 * g + 0.6299787005 * b);
	return 0.2104542553 * l + 0.793617785 * m - 0.0040720468 * s;
}

/**
 * Every coloured key's rim is its face as it shows over the board, raised by
 * the first site's light-blue step (OKLab lightness +0.09, keyviz.css): the
 * maintainer found the blue, purple and red rims as dark as their faces.
 */
async function exerciseBoardRims(page) {
	const board = '#keyboard_presentation';
	await page.locator(`${board} [data-key-id="KeyA"]`).waitFor({ state: 'attached' });
	const keys = await page.evaluate(async (root) => {
		const host = document.querySelector(root);
		// The key the pointer just left still fades back to its own colour.
		await Promise.allSettled(
			host.getAnimations({ subtree: true }).map((animation) => animation.finished)
		);
		// The custom property keeps its source spelling, which the build shortens
		// (#091734 for rgb(9, 23, 52)): the browser reads it as a colour.
		const probe = document.body.appendChild(document.createElement('span'));
		const resolved = (color) => {
			probe.style.color = '';
			probe.style.color = color;
			return probe.style.color && getComputedStyle(probe).color;
		};
		const rows = [...host.querySelectorAll('.keyviz-key')]
			.filter((key) => !/keyviz-(function|dead|blank)\b/.test(key.getAttribute('class')))
			.map((key) => {
				const style = getComputedStyle(key);
				return {
					id: key.dataset.keyId,
					face: getComputedStyle(key.querySelector('.keyviz-cap')).fill,
					rim: getComputedStyle(key.querySelector('.keyviz-shadow')).fill,
					backdrop: resolved(style.getPropertyValue('--keyviz-classic-backdrop').trim()),
					ground: getComputedStyle(key.closest('.keyviz-board')).backgroundColor,
					lift: Number(style.getPropertyValue('--keyviz-classic-rim-lift'))
				};
			});
		probe.remove();
		return rows;
	}, board);
	assert.ok(keys.length > 40, 'The coloured keys of the board');
	const numbers = (text) => text.match(/[\d.]+/g).map(Number);
	for (const key of keys) {
		const [r, g, b, alpha] = numbers(key.face);
		const backdrop = numbers(key.backdrop);
		const shown = [r, g, b].map(
			(channel, index) => alpha * channel + (1 - alpha) * backdrop[index]
		);
		// An opaque ground: over the page's still gradient, a face changed as the board scrolled.
		assert.equal(key.ground, key.backdrop, `${key.id}: the board paints the ground of its keys`);
		const contrast = whiteTypeContrast(shown);
		assert.ok(contrast >= 7, `${key.id}: white type at ${contrast.toFixed(2)}:1 on its face`);
		assert.match(key.rim, /^oklch\(/, `${key.id}: the rim is the OKLCH rule`);
		const lift = numbers(key.rim)[0] - oklabLightness(shown);
		assert.ok(
			Math.abs(lift - key.lift) <= 0.01 && key.lift === 0.09,
			`${key.id}: the rim is ${lift.toFixed(3)} lighter than the face, the rule 0.09`
		);
	}
}

/**
 * Every stacked pair of a drawing, its two inks measured in the page's own
 * font: they keep 0.04 of a key between them and stay inside the key.
 * @returns {Promise<string[]>} One message per pair that breaks it.
 */
function stackedInkProblems(page, board) {
	return page.evaluate((root) => {
		const host = document.querySelector(root);
		const svg = host.querySelector('svg.keyviz');
		const scale = svg.getBoundingClientRect().width / svg.viewBox.baseVal.width;
		const unit = 60 * scale;
		const context = document.createElement('canvas').getContext('2d');
		const problems = [];
		for (const key of host.querySelectorAll('.keyviz-key')) {
			const texts = [...key.querySelectorAll('.keyviz-stacked')];
			if (texts.length !== 2) continue;
			const cap = key.querySelector('.keyviz-cap');
			const height = Number(cap.getAttribute('height')) * scale;
			const inks = texts.map((text) => {
				const style = getComputedStyle(text);
				const size = Number(text.getAttribute('font-size')) * scale;
				// Measured at 100 px and scaled: a small size rounds the ink box to whole pixels.
				context.font = `${style.fontWeight} 100px ${style.fontFamily}`;
				context.textBaseline = 'middle';
				const metrics = context.measureText(text.textContent);
				const y = Number(text.getAttribute('y')) * scale;
				return {
					text: text.textContent,
					top: y - (metrics.actualBoundingBoxAscent * size) / 100,
					bottom: y + (metrics.actualBoundingBoxDescent * size) / 100
				};
			});
			const [upper, lower] = inks.sort((a, b) => a.top - b.top);
			const where = `${key.dataset.keyId} « ${upper.text} » over « ${lower.text} »`;
			if (lower.top - upper.bottom < 0.04 * unit - 0.05)
				problems.push(`${where}: ${(lower.top - upper.bottom).toFixed(1)} px apart`);
			if (upper.top < -0.5 || lower.bottom > height + 0.5)
				problems.push(`${where}: outside the key`);
		}
		return problems;
	}, board);
}

/**
 * The stacked pairs of Ergopti and Bépo, in the keycap view and every dead
 * key's view: the maintainer found « _ » over « ¨ » squeezed into the middle
 * of its key, their inks touching.
 */
async function exerciseStackedInk(page) {
	const board = '#keyboard_presentation';
	const layer = page.locator('#keyboard-layer-presentation');
	const layout = page.locator('#layout-selection');
	const problems = [];
	let pairs = 0;
	await page.evaluate(() => document.fonts.ready);
	for (const id of ['ergopti', 'bepo']) {
		await layout.selectOption(id);
		await layer.selectOption('Visuel');
		await page.locator(`${board} [data-key-id="KeyA"]`).waitFor({ state: 'attached' });
		const views = [
			'Visuel',
			...(await layer
				.locator('option')
				.evaluateAll((options) =>
					options.map((option) => option.value).filter((value) => value.startsWith('dead:'))
				))
		];
		for (const value of views) {
			await layer.selectOption(value);
			await expectLayer(page, 'presentation', value, `The ${id} ${value} view`);
			pairs += await page.locator(`${board} .keyviz-stack-top`).count();
			for (const problem of await stackedInkProblems(page, board))
				problems.push(`${id} ${value}: ${problem}`);
		}
	}
	await layout.selectOption('ergopti');
	await layer.selectOption('Visuel');
	assert.ok(pairs > 50, `Stacked pairs measured: ${pairs}`);
	assert.deepEqual(problems, [], 'Every stacked pair keeps its gap, inside its key');
}

/**
 * The part of each key its dead outputs hatch (maintainer, 2026-12-20), from
 * the dead flags its name says: in the keycap view the lower half for a dead
 * base, the upper half for a dead Shift, the whole face for both; in a view of
 * one layer the whole face of a key dead in it. Ergopti and Bépo.
 */
async function exerciseDeadHatch(page) {
	const board = '#keyboard_presentation';
	const layer = page.locator('#keyboard-layer-presentation');
	const layout = page.locator('#layout-selection');
	const problems = [];
	const parts = new Map();
	for (const id of ['ergopti', 'bepo']) {
		await layout.selectOption(id);
		await layer.selectOption('Visuel');
		await page.locator(`${board} [data-key-id="KeyA"]`).waitFor({ state: 'attached' });
		const shiftWord = (await layer.locator('option[value="Shift"]').textContent()).trim();
		for (const value of ['Visuel', 'Primary', 'Shift']) {
			await layer.selectOption(value);
			await expectLayer(page, 'presentation', value, `The ${id} ${value} view`);
			const keys = await page.locator(`${board} .keyviz-key`).evaluateAll((nodes) =>
				nodes.map((node) => ({
					id: node.dataset.keyId,
					name: node.querySelector('.keyviz-button').getAttribute('aria-label'),
					part: /keyviz-dead-(whole|upper|lower)/.exec(node.getAttribute('class'))?.[1] ?? null,
					drawn: node.querySelector('.keyviz-dead-hatch') !== null
				}))
			);
			for (const key of keys) {
				const segments = key.name.split(', ').filter((segment) => segment.includes('touche morte'));
				const base = segments.some((segment) => segment.startsWith('touche morte'));
				const shift = segments.some((segment) => segment.startsWith(`${shiftWord} touche morte`));
				const expected =
					value !== 'Visuel'
						? segments.length
							? 'whole'
							: null
						: base && shift
							? 'whole'
							: base
								? 'lower'
								: shift
									? 'upper'
									: null;
				if (key.part !== expected || key.drawn !== (expected !== null))
					problems.push(`${id} ${value} ${key.id} « ${key.name} »: ${key.part} for ${expected}`);
				if (expected)
					parts.set(`${value} ${expected}`, (parts.get(`${value} ${expected}`) ?? 0) + 1);
			}
		}
	}
	await layout.selectOption('ergopti');
	await layer.selectOption('Visuel');
	assert.deepEqual(problems, [], 'Each key hatches the part its dead outputs sit on');
	assert.ok(parts.get('Visuel lower') > 0, `Half-hatched keys: ${JSON.stringify([...parts])}`);
	assert.ok(parts.get('Primary whole') > 0, `Wholly hatched keys: ${JSON.stringify([...parts])}`);
}

/** A page can turn a board's downloads off: the home row figure has none. */
async function exerciseBoardWithoutDownloads(page) {
	const board = '#keyboard_rangee_milieu';
	await page.locator(`${board} [data-key-id="KeyA"]`).waitFor({ state: 'attached' });
	assert.equal(await page.locator(`${board} .keyviz-export`).count(), 0, 'No download button');
	assert.ok(!(await page.locator(`${board} .keyviz-toolbar`).isVisible()), 'No download bar');
}

/** The AZERTY home row prints the letters of the generated layout file, on its eight keys alone. */
async function exerciseReferenceHomeRow(page) {
	const board = '#keyboard_rangee_milieu_azerty';
	await page.locator(`${board} [data-key-id="KeyA"]`).waitFor({ state: 'attached' });
	const shown = await page
		.locator(`${board} [data-key-id]`)
		.evaluateAll((keys) =>
			keys.map((key) =>
				[...key.querySelectorAll('text')].map((text) => text.textContent.trim()).join('')
			)
		);
	assert.equal(shown.join(' '), 'Q S D F J K L M', 'The AZERTY home row');
}

/**
 * A drawing on a dead key of the current Ergopti goes back to its keycap view
 * when the header switches to a version that lacks that dead key: the layer
 * select once labelled the stale layer against the new model and threw
 * (« reading 'terminator' »), so the layout never loaded.
 */
async function exerciseDeadKeyAcrossVersions(page) {
	const errors = [];
	const onError = (error) => errors.push(String(error));
	const onConsole = (message) => {
		if (message.type() === 'error') errors.push(message.text());
	};
	page.on('pageerror', onError);
	page.on('console', onConsole);
	try {
		const layer = page.locator('#keyboard-layer-presentation');
		const version = page.locator('#version-selection');
		await page
			.locator('#keyboard_presentation [data-key-id="KeyA"]')
			.waitFor({ state: 'attached' });
		const latest = await version.inputValue();
		const archived = (
			await version.locator('option').evaluateAll((options) => options.map((o) => o.value))
		).filter((value) => value !== latest);
		const deadLayers = (
			await layer.locator('option').evaluateAll((options) => options.map((o) => o.value))
		).filter((value) => value.startsWith('dead:'));
		assert.ok(
			archived.length > 0 && deadLayers.length > 0,
			'Versions and dead keys to switch between'
		);
		let exercised = false;
		for (const older of archived) {
			for (const dead of deadLayers) {
				await version.selectOption(latest);
				await expectLayer(
					page,
					'presentation',
					await layer.inputValue(),
					'The latest version shows'
				);
				await layer.selectOption(dead);
				await expectLayer(page, 'presentation', dead, 'The dead key layer shows');
				await version.selectOption(older);
				// The bug threw as the header published the older layout.
				await page.waitForTimeout(500);
				if (errors.length) break;
				// The older version either has this dead key (the layer stays) or not (the keycap view).
				await page.waitForFunction(
					([id, value]) => {
						const select = document.getElementById(id);
						return (
							select &&
							[...select.options].some((option) => option.value === select.value) &&
							(select.value === value || select.value === 'Visuel')
						);
					},
					['keyboard-layer-presentation', dead],
					{ timeout: 10000 }
				);
				if ((await layer.inputValue()) === 'Visuel') {
					exercised = true;
					break;
				}
			}
			if (exercised || errors.length) break;
		}
		assert.deepEqual(errors, [], 'No error when the layout switches under a dead key');
		await page
			.locator('#keyboard_presentation [data-key-id="KeyA"]')
			.waitFor({ state: 'attached' });
		assert.ok(exercised, 'Some older version lacks a dead key of the latest one');
		await version.selectOption(latest);
		await layer.selectOption('Visuel');
		await expectLayer(page, 'presentation', 'Visuel');
	} finally {
		page.off('pageerror', onError);
		page.off('console', onConsole);
	}
}

/**
 * Every board interaction of the site's keyboards.
 * @param {import('playwright').Page} page
 * @param {string} origin - The served site's origin.
 * @param {string} basePath - "" or "/dev".
 * @param {(page: object, origin: string, basePath: string, route: string) => Promise<void>} visit
 */
async function exerciseKeyboardBoard(page, origin, basePath, visit) {
	const model = await ergoptiModel();
	// A key under the pointer an earlier check left there would be measured hovered.
	await page.mouse.move(0, 0);
	await visit(page, origin, basePath, '/ergopti/presentation');
	await exerciseBoardLook(page);
	await exerciseBoardMetrics(page);
	await exerciseBoardRims(page);
	await exerciseStackedInk(page);
	await exerciseDeadHatch(page);
	await exerciseBoardClicks(page, model);
	await exercisePlusLayers(page);
	await exerciseBoardTools(page);
	await exerciseDeadKeyAcrossVersions(page);
	await visit(page, origin, basePath, '/ergopti/presentation');
	await exerciseBoardSelectors(page, model);
	await exerciseBoardWithoutDownloads(page);
	await exerciseReferenceHomeRow(page);
	await exerciseMagnifierPlace(page, origin, basePath, visit);
}

module.exports = { exerciseKeyboardBoard, walkTo };
