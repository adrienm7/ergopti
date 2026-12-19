// tools/test/browser/app-windows-reading.playwright.cjs

/**
 * ==============================================================================
 * MODULE: App Windows Reading Preferences
 * DESCRIPTION:
 * Renders the app's own windows in headless Chromium with each reading font
 * and text spacing (`script.reading_font`, `script.reading_spacing`, set in
 * the Configuration menu and the setup wizard), the way each host delivers
 * them:
 *   linked — Windows: the seed window.__ergopti_reading before the page's
 *            scripts, a11y_prefs.js linking the font beside it;
 *   inline — macOS and Linux: the page inline with a11y_prefs.js inside it,
 *            the seed and the font's faces as data: URLs right after <head>
 *            (core/ui/engine/webview/reading_preferences.lua).
 * Each rendering must:
 * 1. draw every text in the chosen font, its faces loaded;
 * 2. keep the page's own spacing with « Par défaut », whatever the font: the
 *    OpenDyslexic faces are so wide that, set as is, a title read
 *    « M é t r i q u e s » and the metrics toolbar wrapped (field report,
 *    macOS, 2026-11-24), so a line of text stays within a ratio of the
 *    default font's width and the toolbar on one row at the window's size;
 * 3. add the WCAG 1.4.12 spacing with « Aéré »: letter spacing 0.12 em and
 *    word spacing 0.16 em more than « Par défaut », line height 1.5 and
 *    paragraph spacing 2 em;
 * 4. follow a choice pushed into the open window (receiveHost), the way the
 *    hosts apply a menu change at once, the inline font included;
 * 5. in the setup wizard, restyle the page as soon as the reader picks a font
 *    or a spacing beside the languages, and ask the host to save it;
 * 6. in every window and fixture state (app-windows-fixtures.cjs), with the
 *    dyslexia font and the wide spacing (WCAG 1.4.8, 1.4.12), linked, and in
 *    every window's filled state inline too: draw every visible text in OpenDyslexic (FONT_EXEMPT lists
 *    the elements that may keep another face, each with its reason), its
 *    faces loaded for every weight and style the page uses and really drawn
 *    (a probe set in OpenDyslexic must measure wider or narrower than the
 *    same probe in the fallback faces, so a face the browser silently
 *    replaced is caught), give every text the 1.4.12 increments over the
 *    font's own base (letter spacing 0.12 em, word spacing 0.16 em, line
 *    height 1.5, paragraphs 2 em apart), and clip or overlap no text
 *    (measureReading of site-reading.cjs). Font, faces and spacing fail at
 *    once; clipped and overlapping text is counted per window, state,
 *    delivery and check against app-windows-reading-baseline.json.
 *    --shots=<dir> writes a full-page screenshot of each window and state
 *    (linked delivery) with an index.md naming the window, the state, the
 *    font, the spacing and the findings, for a reviewer to look at; the
 *    assertions above remain the gate.
 * ==============================================================================
 */

'use strict';

const { fillCatalogue } = require('../../lib/products.cjs');

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const { chromium } = require('playwright');
const { serveStatic, installFakeHost } = require('../lib/app-window-host.cjs');
const { WINDOWS } = require('./app-windows-fixtures.cjs');
const reading = require('./site-reading.cjs');

const STATIC_ROOT = path.resolve(__dirname, '..', '..', '..', 'static');
const SHARED_UI = path.join(STATIC_ROOT, 'ergopti_plus', '_shared', 'ui');
const UI = '/ergopti_plus/_shared/ui/';
const MANIFEST = JSON.parse(fs.readFileSync(path.join(SHARED_UI, 'apps.manifest.json'), 'utf8'));
// The wizard runs in French here; its labels are read from the catalogue so a
// reworded label does not break the check that the wizard's language is used.
const FRENCH = fillCatalogue(
	JSON.parse(
		fs.readFileSync(
			path.join(
				STATIC_ROOT,
				'ergopti_plus',
				'_shared',
				'core',
				'i18n',
				'data',
				'locales',
				'fr.json'
			),
			'utf8'
		)
	)
);
const FONT_FOLDERS = { hyperlegible: 'atkinson-hyperlegible', dyslexic: 'opendyslexic' };
const FAMILIES = { default: null, hyperlegible: 'Atkinson Hyperlegible', dyslexic: 'OpenDyslexic' };
const DELIVERIES = Object.freeze(['linked', 'inline']);
// A line set in a reading font with the default spacing stays within this
// ratio of the default font's width: OpenDyslexic set as is measured 1.6.
const MAX_WIDTH_RATIO = 1.35;
// The text whose width is compared, set in the window's title style.
const PROBE_TEXT = 'Métriques de frappe — Purger les données';
const BASELINE_PATH = path.join(__dirname, 'app-windows-reading-baseline.json');
// The layout checks counted in the baseline, with the dyslexia font and the
// wide spacing on.
const LAYOUT_CHECKS = Object.freeze(['text-clipped', 'text-overlap']);
// Elements that may keep another face than OpenDyslexic, each with its
// reason: none, since theme.css sets the reading font on every element of
// the body with !important, code and key names included (a reader who picks
// the font picks it for every text).
const FONT_EXEMPT = Object.freeze({});
// Tolerances: the spacing in em, and a probe's width difference in px under
// which the font drawn is the fallback.
const SPACING_TOLERANCE_EM = 0.01;
const FACE_MIN_DIFFERENCE_PX = 1;
// Windows opened at once in the every-window pass, each in its own context.
const CONCURRENCY = 4;
let checks = 0;

/** Counts and runs one assertion. */
function check(condition, label) {
	checks++;
	assert.ok(condition, label);
}

/**
 * The chosen font's stylesheet with each face inlined, as font_style() in
 * reading_preferences.lua writes it for an inline page.
 */
function inlineFontCss(font) {
	if (font === 'default') return '';
	const folder = path.join(SHARED_UI, 'fonts', FONT_FOLDERS[font]);
	return fs
		.readFileSync(path.join(folder, 'font.css'), 'utf8')
		.replace(
			/url\('([^']+)'\)/g,
			(_, file) =>
				"url('data:font/woff2;base64," +
				fs.readFileSync(path.join(folder, file)).toString('base64') +
				"')"
		);
}

/** The seed a host writes: only the non-default choices. */
function seedOf(preferences) {
	const seed = {};
	for (const [name, value] of Object.entries(preferences))
		if (value !== 'default') seed[name] = value;
	return seed;
}

/**
 * Opens one window with its fake host and the given choices delivered as one
 * host family delivers them, and fills it.
 */
async function openWindow(browser, origin, target, preferences, delivery) {
	// A pane with no window of its own (the release notes) states its size.
	const app = target.size || MANIFEST.apps[target.id];
	const context = await browser.newContext({
		viewport: { width: app.width, height: app.height },
		reducedMotion: 'reduce'
	});
	context.setDefaultTimeout(30000);
	await context.route(
		(url) => !url.href.startsWith(origin + '/'),
		(route) => route.abort()
	);
	if (delivery === 'inline') {
		// The page as the macOS and Linux builders hand it over: a11y_prefs.js
		// inline (so it has no address to link a font from), the seed and the
		// inlined faces right after <head>.
		await context.route(origin + UI + target.id + '/index.html', async (route) => {
			const response = await route.fetch();
			const prefs = fs.readFileSync(path.join(SHARED_UI, 'a11y_prefs.js'), 'utf8');
			const head =
				'<script>window.__ergopti_reading=' +
				JSON.stringify(seedOf(preferences)) +
				';</script>' +
				(preferences.font === 'default'
					? ''
					: '<style>' + inlineFontCss(preferences.font) + '</style>');
			// The source policy, written for linked scripts, goes as the inline
			// builders remove it (core/ui/engine/webview/document_csp.lua): kept,
			// it would block the inlined scripts and the reading seed.
			const html = (await response.text())
				.replace(/<meta\s+[^>]*http-equiv\s*=\s*["']Content-Security-Policy["'][^>]*>\s*/gi, '')
				.replace('<script src="../a11y_prefs.js"></script>', () => '<script>' + prefs + '</script>')
				.replace(/(<head[^>]*>)/, (tag) => tag + head);
			await route.fulfill({ response, body: html });
		});
	}
	const page = await context.newPage();
	const errors = [];
	page.on('pageerror', (error) => errors.push(error.message));
	await page.addInitScript(installFakeHost, {
		bridge: target.bridge,
		family: delivery === 'linked' ? 'windows' : 'webkit',
		locale: 'fr',
		host: target.host ? target.host.toString() : null
	});
	if (delivery === 'linked')
		await page.addInitScript((seed) => {
			window.__ergopti_reading = seed;
		}, seedOf(preferences));
	if (target.seed) await page.addInitScript(target.seed.script, target.seed.arg);
	await page.goto(origin + UI + target.id + '/index.html');
	if (target.fill) await target.fill(page);
	await page.locator(target.ready).first().waitFor({ state: 'visible' });
	await page.waitForFunction(() => !document.querySelector('[aria-busy="true"]'));
	await page.evaluate(() => document.fonts.ready);
	return { context, page, errors };
}

/**
 * Reads the look of one element and of a probe line in its style: font
 * family, spacing, the probe's width and whether the font's faces loaded.
 */
function readLook({ selector, probeText }) {
	const element = document.querySelector(selector);
	const style = getComputedStyle(element);
	const probe = document.createElement('span');
	probe.textContent = probeText;
	probe.style.whiteSpace = 'nowrap';
	element.appendChild(probe);
	const width = probe.getBoundingClientRect().width;
	probe.remove();
	const paragraph = document.querySelector('p');
	const family = style.fontFamily.split(',')[0].trim().replace(/['"]/g, '');
	return {
		family,
		loaded: [...document.fonts].some(
			(face) => face.family.replace(/['"]/g, '') === family && face.status === 'loaded'
		),
		fontSize: parseFloat(style.fontSize),
		letterSpacing: style.letterSpacing === 'normal' ? 0 : parseFloat(style.letterSpacing),
		wordSpacing: parseFloat(style.wordSpacing) || 0,
		lineHeight: style.lineHeight,
		paragraphFontSize: paragraph ? parseFloat(getComputedStyle(paragraph).fontSize) : 0,
		paragraphMargin: paragraph ? parseFloat(getComputedStyle(paragraph).marginBottom) : 0,
		width
	};
}

/**
 * The rows of the metrics toolbar: its controls grouped by where their row
 * starts. The page lays it out on two rows; a wider font must not add one.
 */
function toolbarRows() {
	const controls = [...document.querySelectorAll('.filters-bar :is(button, select, input)')].filter(
		(control) => control.checkVisibility()
	);
	const tops = [];
	for (const control of controls) {
		const box = control.getBoundingClientRect();
		if (!tops.some((top) => Math.abs(top - box.top) < box.height / 2)) tops.push(box.top);
	}
	return tops.length;
}

/** Checks one window in every font and spacing, delivered both ways. */
async function checkWindow(browser, origin, target, selector) {
	for (const delivery of DELIVERIES) {
		const looks = {};
		for (const font of Object.keys(FAMILIES))
			for (const spacing of ['default', 'wide']) {
				const { context, page, errors } = await openWindow(
					browser,
					origin,
					target,
					{ font, spacing },
					delivery
				);
				try {
					const look = await page.evaluate(readLook, { selector, probeText: PROBE_TEXT });
					const where = `${target.id} (${delivery}, font ${font}, spacing ${spacing})`;
					looks[font + '/' + spacing] = look;
					if (FAMILIES[font]) {
						check(
							look.family === FAMILIES[font],
							`${where}: drawn in ${FAMILIES[font]}, not ${look.family}`
						);
						check(look.loaded, `${where}: the ${FAMILIES[font]} faces are loaded`);
					} else
						check(
							!Object.values(FAMILIES).includes(look.family),
							`${where}: drawn in the page's font`
						);
					if (target.id === 'metrics_typing' && spacing === 'default')
						look.rows = await page.evaluate(toolbarRows);
					if (spacing === 'wide') {
						check(
							Math.abs(parseFloat(look.lineHeight) - 1.5 * look.fontSize) < 0.5,
							`${where}: line height 1.5, not ${look.lineHeight}`
						);
						if (look.paragraphFontSize)
							check(
								Math.abs(look.paragraphMargin - 2 * look.paragraphFontSize) < 0.5,
								`${where}: paragraph spacing 2 em, not ${look.paragraphMargin}px`
							);
					}
					check(errors.length === 0, `${where}: no page error (${errors.join('; ')})`);
				} finally {
					await context.close();
				}
			}
		const base = looks['default/default'];
		for (const font of Object.keys(FAMILIES)) {
			const plain = looks[font + '/default'];
			const wide = looks[font + '/wide'];
			const where = `${target.id} (${delivery}, font ${font})`;
			if (base.rows !== undefined)
				check(
					plain.rows === base.rows,
					`${where}: the toolbar keeps its ${base.rows} rows, not ${plain.rows}`
				);
			check(
				plain.width / base.width <= MAX_WIDTH_RATIO,
				`${where}: « Par défaut » keeps the page's spacing (width ratio ${(plain.width / base.width).toFixed(2)})`
			);
			check(
				Math.abs(wide.letterSpacing - plain.letterSpacing - 0.12 * wide.fontSize) < 0.1,
				`${where}: « Aéré » adds 0.12 em of letter spacing (${plain.letterSpacing} → ${wide.letterSpacing})`
			);
			check(
				Math.abs(wide.wordSpacing - plain.wordSpacing - 0.16 * wide.fontSize) < 0.1,
				`${where}: « Aéré » adds 0.16 em of word spacing (${plain.wordSpacing} → ${wide.wordSpacing})`
			);
		}
		check(
			base.letterSpacing === 0,
			`${target.id} (${delivery}): the default look adds no letter spacing`
		);
	}
}

/**
 * In the page, with the dyslexia font and the wide spacing on: every
 * visible text element drawn in another face than OpenDyslexic, the weight
 * and style pairs the texts use with whether a loaded face serves each and
 * whether a probe drawn in it differs from the fallback faces, and every
 * element whose spacing misses its 1.4.12 value. Self-contained.
 * @param {{family: string, exempt: string[], letterEm: number, wordEm: number,
 *   tolerance: number, minDifference: number, probeText: string}} options
 */
function readDyslexicPage(options) {
	const describe = (element) => {
		const parts = [];
		for (
			let node = element;
			node && node !== document.body && parts.length < 3;
			node = node.parentElement
		) {
			let part = node.tagName.toLowerCase();
			if (node.id) part += '#' + node.id;
			else if (typeof node.className === 'string' && node.className.trim())
				part += '.' + node.className.trim().split(/\s+/).slice(0, 2).join('.');
			parts.unshift(part);
		}
		return parts.join(' > ') + ' « ' + (element.textContent || '').trim().slice(0, 30) + ' »';
	};
	const elements = new Set();
	const walker = document.createTreeWalker(document.body, NodeFilter.SHOW_TEXT);
	for (let node = walker.nextNode(); node; node = walker.nextNode()) {
		const parent = node.parentElement;
		if (!parent || !node.data.trim() || parent.closest('script, style, template, noscript'))
			continue;
		if (!parent.checkVisibility({ opacityProperty: true, visibilityProperty: true })) continue;
		if (!parent.getClientRects().length) continue;
		elements.add(parent);
	}
	const first = (stack) => stack.split(',')[0].trim().replace(/['"]/g, '');
	const wrongFont = [];
	const spacing = [];
	const pairs = new Map();
	for (const element of elements) {
		const style = getComputedStyle(element);
		const exempt = options.exempt.some((selector) => element.closest(selector));
		if (!exempt && first(style.fontFamily) !== options.family)
			wrongFont.push(describe(element) + ' in ' + style.fontFamily);
		if (!exempt) pairs.set(style.fontWeight + ' ' + style.fontStyle, style);
		const size = parseFloat(style.fontSize);
		const letter = (style.letterSpacing === 'normal' ? 0 : parseFloat(style.letterSpacing)) / size;
		const word = (parseFloat(style.wordSpacing) || 0) / size;
		const line = style.lineHeight === 'normal' ? NaN : parseFloat(style.lineHeight) / size;
		if (Math.abs(letter - options.letterEm) > options.tolerance)
			spacing.push(describe(element) + ' letter spacing ' + letter.toFixed(3) + ' em');
		if (Math.abs(word - options.wordEm) > options.tolerance)
			spacing.push(describe(element) + ' word spacing ' + word.toFixed(3) + ' em');
		if (!(Math.abs(line - 1.5) <= options.tolerance))
			spacing.push(describe(element) + ' line height ' + style.lineHeight + ' at ' + size + 'px');
		if (element.tagName === 'P') {
			const margin = parseFloat(style.marginBottom) / size;
			if (Math.abs(margin - 2) > options.tolerance)
				spacing.push(describe(element) + ' paragraph spacing ' + margin.toFixed(2) + ' em');
		}
	}
	// A loaded face for each weight and style pair, and the glyphs drawn in it:
	// the same probe set in OpenDyslexic and in the stack without it must
	// differ in width, or the browser drew the fallback in its place.
	const faces = [];
	for (const [pair, style] of pairs) {
		const [weight, fontStyle] = pair.split(' ');
		const wanted = Number(weight) >= 600 ? 700 : 400;
		const loaded = [...document.fonts].some(
			(face) =>
				face.family.replace(/['"]/g, '') === options.family &&
				face.status === 'loaded' &&
				Number(face.weight) === wanted &&
				(face.style === 'normal') === (fontStyle === 'normal')
		);
		const probe = (family) => {
			const span = document.createElement('span');
			span.textContent = options.probeText;
			span.style.cssText =
				'position:absolute;white-space:nowrap;visibility:hidden;letter-spacing:0;' +
				'font-size:32px;font-weight:' +
				weight +
				';font-style:' +
				fontStyle +
				';font-family:' +
				family +
				' !important';
			document.body.appendChild(span);
			const width = span.getBoundingClientRect().width;
			span.remove();
			return width;
		};
		const fallback = style.fontFamily.split(',').slice(1).join(',') || 'sans-serif';
		const drawn = Math.abs(probe(style.fontFamily) - probe(fallback)) >= options.minDifference;
		faces.push({ pair, loaded, drawn });
	}
	return { texts: elements.size, wrongFont, spacing, faces };
}

/**
 * The dyslexia font's own letter and word spacing in em, read from the body
 * of a window opened with the font and the default spacing: the wide
 * spacing adds the 1.4.12 increments to that base (theme.css).
 */
async function dyslexicBase(browser, origin) {
	const target = WINDOWS.find((candidate) => candidate.id === 'error_dialog');
	const { context, page } = await openWindow(
		browser,
		origin,
		target,
		{ font: 'dyslexic', spacing: 'default' },
		'linked'
	);
	try {
		return await page.evaluate(() => {
			const style = getComputedStyle(document.body);
			const size = parseFloat(style.fontSize);
			return {
				letterEm: (style.letterSpacing === 'normal' ? 0 : parseFloat(style.letterSpacing)) / size,
				wordEm: (parseFloat(style.wordSpacing) || 0) / size
			};
		});
	} finally {
		await context.close();
	}
}

/** The states of a window: the filled window, then each fixture state. */
function statesOf(target) {
	return [{ name: 'filled', enter: null }, ...(target.states || [])];
}

/**
 * Every window in every state with the dyslexia font and the wide spacing,
 * delivered both ways: font, faces and spacing are asserted; clipped and
 * overlapping text is returned for the ratchet, and each rendering is shot
 * when a folder is given.
 * @returns {Promise<Array<{window: string, state: string, delivery: string, check: string, elements: string[]}>>}
 */
async function checkEveryWindow(browser, origin, windows, shots) {
	const base = await dyslexicBase(browser, origin);
	const options = {
		family: FAMILIES.dyslexic,
		exempt: Object.keys(FONT_EXEMPT),
		letterEm: base.letterEm + 0.12,
		wordEm: base.wordEm + 0.16,
		tolerance: SPACING_TOLERANCE_EM,
		minDifference: FACE_MIN_DIFFERENCE_PX,
		probeText: PROBE_TEXT
	};
	const jobs = [];
	// The delivery only changes how the font reaches the page: the inline
	// one is checked in each window's filled state, the states in the
	// linked one, which the screenshots show.
	for (const target of windows)
		for (const state of statesOf(target))
			for (const delivery of DELIVERIES)
				if (delivery === 'linked' || state.name === 'filled')
					jobs.push({ target, state, delivery });
	const findings = [];
	const index = [];
	let next = 0;
	const worker = async () => {
		while (next < jobs.length) {
			const { target, state, delivery } = jobs[next++];
			const where = `${target.id} (${state.name}, ${delivery}, OpenDyslexic, wide spacing)`;
			const { context, page, errors } = await openWindow(
				browser,
				origin,
				target,
				{ font: 'dyslexic', spacing: 'wide' },
				delivery
			);
			try {
				if (state.enter) await state.enter(page);
				await page.evaluate(() => document.fonts.ready);
				await page.evaluate(settle);
				const look = await page.evaluate(readDyslexicPage, options);
				check(look.texts > 0, `${where}: shows text`);
				check(
					look.wrongFont.length === 0,
					`${where}: every text in OpenDyslexic: ${look.wrongFont.join('; ')}`
				);
				for (const face of look.faces) {
					check(face.loaded, `${where}: an OpenDyslexic face is loaded for ${face.pair}`);
					check(
						face.drawn,
						`${where}: the ${face.pair} glyphs are drawn in OpenDyslexic, not the fallback`
					);
				}
				check(
					look.spacing.length === 0,
					`${where}: WCAG 1.4.12 spacing: ${look.spacing.slice(0, 5).join('; ')}`
				);
				const measured = await page.evaluate(reading.measureReading, {
					...reading.optionsFor('zoom'),
					checks: [...LAYOUT_CHECKS]
				});
				for (const name of LAYOUT_CHECKS)
					findings.push({
						window: target.id,
						state: state.name,
						delivery,
						check: name,
						elements: measured[name]
					});
				check(errors.length === 0, `${where}: no page error (${errors.join('; ')})`);
				if (shots && delivery === 'linked') {
					const file = `${target.id}--${state.name.replace(/[^a-z0-9-]+/gi, '-')}.png`;
					await page.screenshot({ path: path.join(shots, file), fullPage: true });
					index.push({
						window: target.id,
						state: state.name,
						file,
						texts: look.texts,
						faces: look.faces.map((face) => face.pair).join(', '),
						findings: LAYOUT_CHECKS.map((name) => name + ' ' + measured[name].length).join(', ')
					});
				}
			} finally {
				await context.close();
			}
		}
	};
	await Promise.all(Array.from({ length: CONCURRENCY }, worker));
	if (shots) writeShotIndex(shots, index);
	return findings;
}

/**
 * The index a reviewer, or a model that reads images, opens beside the
 * screenshots: one row per window and state.
 */
function writeShotIndex(folder, rows) {
	rows.sort((a, b) => (a.window + a.state).localeCompare(b.window + b.state));
	const lines = [
		'# App windows in OpenDyslexic with the wide spacing',
		'',
		'Font: OpenDyslexic (reading_font = dyslexic). Spacing: wide (WCAG 1.4.12:',
		'letter spacing +0.12 em, word spacing +0.16 em, line height 1.5,',
		'paragraph spacing 2 em). Delivery: linked (Windows). Generated by',
		'tools/test/browser/app-windows-reading.playwright.cjs; its assertions are the gate.',
		'',
		'| Window | State | Texts | Faces used | Layout findings | Screenshot |',
		'| --- | --- | ---: | --- | --- | --- |',
		...rows.map(
			(row) =>
				`| ${row.window} | ${row.state} | ${row.texts} | ${row.faces} | ${row.findings} | ![${row.window} ${row.state}](${row.file}) |`
		),
		''
	];
	fs.writeFileSync(path.join(folder, 'index.md'), lines.join('\n'));
}

/** Key of one counted row of the reading baseline. */
function rowKey(row) {
	return [row.window, row.state, row.delivery, row.check].join(' | ');
}

/** The baseline shape: key to count, rows at zero left out, sorted. */
function countsOf(findings) {
	const counts = {};
	for (const finding of findings)
		if (finding.elements.length) counts[rowKey(finding)] = finding.elements.length;
	return Object.fromEntries(Object.entries(counts).sort(([a], [b]) => a.localeCompare(b)));
}

/**
 * Read the committed baseline; a missing file or a row naming an unknown
 * window, state, delivery or check is an error.
 */
function readBaseline(file = BASELINE_PATH) {
	const baseline = JSON.parse(fs.readFileSync(file, 'utf8'));
	assert.ok(baseline && typeof baseline === 'object' && !Array.isArray(baseline), 'Baseline shape');
	for (const [key, count] of Object.entries(baseline)) {
		const [id, state, delivery, name, ...rest] = key.split(' | ');
		const target = WINDOWS.find((candidate) => candidate.id === id);
		assert.ok(rest.length === 0 && target, 'Baseline window not audited: ' + key);
		assert.ok(
			statesOf(target).some((candidate) => candidate.name === state),
			'Baseline state: ' + key
		);
		assert.ok(DELIVERIES.includes(delivery), 'Baseline delivery: ' + key);
		assert.ok(LAYOUT_CHECKS.includes(name), 'Baseline check: ' + key);
		assert.ok(Number.isSafeInteger(count) && count > 0, 'Baseline count: ' + key);
	}
	return baseline;
}

/** Compare counts with the baseline: higher or new rows regress, lower ones improve. */
function compareWithBaseline(current, baseline) {
	const regressions = [];
	const improvements = [];
	for (const [key, count] of Object.entries(current)) {
		const allowed = Object.hasOwn(baseline, key) ? baseline[key] : 0;
		if (count > allowed) regressions.push(key + ': ' + count + ' element(s), baseline ' + allowed);
		else if (count < allowed) improvements.push(key + ': ' + count + ' < ' + allowed);
	}
	for (const [key, allowed] of Object.entries(baseline))
		if (!Object.hasOwn(current, key)) improvements.push(key + ': 0 < ' + allowed);
	return { regressions, improvements };
}

/** Resolves after two frames, once the transitions a change starts have ended. */
function settle() {
	return new Promise((resolve) => requestAnimationFrame(() => requestAnimationFrame(resolve)));
}

/** A choice pushed into an open window applies at once, the inline font included. */
async function checkLivePush(browser, origin, target, selector) {
	for (const delivery of DELIVERIES) {
		const { context, page, errors } = await openWindow(
			browser,
			origin,
			target,
			{ font: 'default', spacing: 'default' },
			delivery
		);
		try {
			const where = `${target.id} (${delivery}, pushed)`;
			await page.evaluate(
				([seed, css]) => window.ErgoptiA11yPrefs.receiveHost(seed, css),
				[
					{ font: 'dyslexic', spacing: 'wide' },
					delivery === 'inline' ? inlineFontCss('dyslexic') : null
				]
			);
			await page.evaluate(() => document.fonts.ready);
			await page.evaluate(settle);
			await page.waitForFunction(() =>
				[...document.fonts].some(
					(face) => face.family.replace(/['"]/g, '') === 'OpenDyslexic' && face.status === 'loaded'
				)
			);
			let look = await page.evaluate(readLook, { selector, probeText: PROBE_TEXT });
			check(
				look.family === 'OpenDyslexic' && look.loaded,
				`${where}: the open window takes OpenDyslexic`
			);
			check(look.letterSpacing > 0, `${where}: the open window takes the wide spacing`);
			await page.evaluate(() => window.ErgoptiA11yPrefs.receiveHost({}, ''));
			// theme.css still runs each transition for 0.01 ms under reduced
			// motion: a read in the same frame sees the start value.
			await page.evaluate(settle);
			look = await page.evaluate(readLook, { selector, probeText: PROBE_TEXT });
			check(
				look.family !== 'OpenDyslexic' && look.letterSpacing === 0,
				`${where}: back to the default look (${JSON.stringify(look)})`
			);
			check(errors.length === 0, `${where}: no page error (${errors.join('; ')})`);
		} finally {
			await context.close();
		}
	}
}

/**
 * The setup wizard offers the font and the spacing beside the languages: a
 * choice restyles the page at once and is posted to the host to be saved.
 */
async function checkWizard(browser, origin) {
	const wizard = WINDOWS.find((target) => target.id === 'onboarding');
	for (const delivery of DELIVERIES) {
		const { context, page, errors } = await openWindow(
			browser,
			origin,
			wizard,
			{ font: 'default', spacing: 'default' },
			delivery
		);
		try {
			const where = `onboarding (${delivery})`;
			const font = page.locator('#reading-font');
			check(
				(await page.locator('#reading-font option').count()) === 3,
				`${where}: the three fonts are offered`
			);
			check((await font.inputValue()) === 'default', `${where}: the current font is selected`);
			check(
				(await page.locator('#reading-font-label').textContent()) ===
					FRENCH['menu.configuration.reading_font'],
				`${where}: the font list is named in the wizard's language`
			);
			// Chosen with the keyboard, as a reader who cannot use a pointer does.
			await font.focus();
			await page.keyboard.press('End');
			await page.evaluate(settle);
			check(
				(await page.evaluate(() => document.documentElement.getAttribute('data-a11y-font'))) ===
					'dyslexic',
				`${where}: the page takes the dyslexia font at once`
			);
			const posted = await page.evaluate(() =>
				window.__hostMessages.filter((message) => message.action === 'setReadingPreference')
			);
			check(
				posted.length === 1 && posted[0].name === 'font' && posted[0].value === 'dyslexic',
				`${where}: the host is asked to save the font (${JSON.stringify(posted)})`
			);
			// The host's answer: the macOS and Linux hosts push the faces inline.
			if (delivery === 'inline')
				await page.evaluate(
					([seed, css]) => window.ErgoptiA11yPrefs.receiveHost(seed, css),
					[{ font: 'dyslexic' }, inlineFontCss('dyslexic')]
				);
			await page.waitForFunction(() =>
				[...document.fonts].some(
					(face) => face.family.replace(/['"]/g, '') === 'OpenDyslexic' && face.status === 'loaded'
				)
			);
			let look = await page.evaluate(readLook, { selector: 'h1', probeText: PROBE_TEXT });
			check(
				look.family === 'OpenDyslexic' && look.loaded,
				`${where}: the heading is drawn in OpenDyslexic`
			);
			await page.selectOption('#reading-spacing', 'wide');
			await page.evaluate(settle);
			look = await page.evaluate(readLook, { selector: 'h1', probeText: PROBE_TEXT });
			check(
				look.family === 'OpenDyslexic' && look.letterSpacing > 0,
				`${where}: the wide spacing adds to the chosen font`
			);
			check(
				(await page.evaluate(
					() =>
						window.__hostMessages.filter((message) => message.action === 'setReadingPreference')
							.length
				)) === 2,
				`${where}: the host is asked to save the spacing`
			);
			check(errors.length === 0, `${where}: no page error (${errors.join('; ')})`);
		} finally {
			await context.close();
		}
	}
}

/**
 * Usage: [--only=id[,id]] [--shots=dir] [--update-baseline]. --only measures
 * some windows in the every-window pass and prints its findings without
 * comparing; --shots writes the screenshots and their index.md.
 */
async function main(args = process.argv.slice(2)) {
	for (const flag of args)
		assert.ok(
			flag === '--update-baseline' || /^--(only|shots)=/.test(flag),
			'Unknown argument ' + flag
		);
	const value = (name) => {
		const flag = args.find((arg) => arg.startsWith('--' + name + '='));
		return flag ? flag.slice(name.length + 3) : null;
	};
	const ids = value('only') ? value('only').split(',') : null;
	for (const id of ids || [])
		assert.ok(
			WINDOWS.some((target) => target.id === id),
			'Unknown window ' + id
		);
	assert.ok(!(ids && args.includes('--update-baseline')), 'A partial run cannot set the baseline');
	const shots = value('shots') ? path.resolve(value('shots')) : null;
	if (shots) fs.mkdirSync(shots, { recursive: true });
	const server = await serveStatic(STATIC_ROOT, 0);
	const origin = `http://127.0.0.1:${server.address().port}`;
	const browser = await chromium.launch({
		...(process.env.CHROMIUM_EXECUTABLE ? { executablePath: process.env.CHROMIUM_EXECUTABLE } : {})
	});
	let findings;
	try {
		if (!ids) {
			const metrics = WINDOWS.find((target) => target.id === 'metrics_typing');
			await checkWindow(browser, origin, metrics, 'h1');
			await checkLivePush(browser, origin, metrics, 'h1');
			await checkWizard(browser, origin);
		}
		const windows = ids ? WINDOWS.filter((target) => ids.includes(target.id)) : WINDOWS;
		findings = await checkEveryWindow(browser, origin, windows, shots);
	} finally {
		await browser.close();
		server.close();
	}
	const current = countsOf(findings);
	const total = Object.values(current).reduce((sum, count) => sum + count, 0);
	const print = (keys) => {
		for (const finding of findings)
			if (keys === null || keys.has(rowKey(finding)))
				for (const element of finding.elements)
					console.log('  ' + rowKey(finding) + ': ' + element);
	};
	if (ids) {
		print(null);
		console.log(
			`app-windows-reading: ${checks} checks passed, ${total} clipped or overlapping element(s).`
		);
		return;
	}
	if (args.includes('--update-baseline')) {
		fs.writeFileSync(BASELINE_PATH, JSON.stringify(current, null, '\t') + '\n');
		console.log(`app-windows-reading: baseline written (${total} element(s)).`);
		return;
	}
	const { regressions, improvements } = compareWithBaseline(current, readBaseline());
	if (improvements.length)
		console.log(
			'app-windows-reading: fewer problems than the baseline; lower it with --update-baseline:\n  ' +
				improvements.join('\n  ')
		);
	print(new Set(regressions.map((line) => line.split(':')[0])));
	assert.deepEqual(
		regressions,
		[],
		'New clipped or overlapping text in OpenDyslexic with the wide spacing (the ratchet only goes down)'
	);
	console.log(
		`app-windows-reading: ${checks} checks passed, ${total} clipped or overlapping element(s) within the baseline.`
	);
}

module.exports = {
	BASELINE_PATH,
	DELIVERIES,
	FONT_EXEMPT,
	LAYOUT_CHECKS,
	compareWithBaseline,
	countsOf,
	readBaseline,
	rowKey,
	main
};
if (require.main === module)
	main().catch((error) => {
		console.error(error);
		process.exit(1);
	});
