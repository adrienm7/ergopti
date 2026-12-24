// tools/test/browser/keyboards-use-keyviz.playwright.cjs

/**
 * ==============================================================================
 * MODULE: Every Keyboard Shown Is Drawn By keyviz
 * DESCRIPTION:
 * Opens the pages in headless Chromium and fails on anything that looks like a
 * keyboard (lib/keyboard-sighting.cjs) and is not inside a keyviz drawing.
 * The source gate, test-keyboards-use-keyviz.cjs, reads the code; this one
 * reads what the code draws.
 *
 * FEATURES & RATIONALE:
 * 1. `app`: every window of the app in every state of its fixture, and the
 *    Lab's pages, the layout editor opened on the navigation layer as each host
 *    opens it. A page folder of the shared UI that nothing opens here fails.
 * 2. `<site> <base path>`: every route of the built site, its disclosures
 *    unfolded, its reference keyboard shown, and every frame a page embeds.
 * 3. Proofs first: a keyboard drawn by hand in HTML, in SVG, in a table and in
 *    a canvas is seen; the same one inside keyviz's root, a character table in
 *    alphabetical order and prose are not. A page known to show a keyviz board
 *    must show one, so a page that failed to draw cannot pass as clean.
 *
 * Usage: node keyboards-use-keyviz.playwright.cjs app
 *        node keyboards-use-keyviz.playwright.cjs <site directory> <base path>
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const http = require('node:http');
const os = require('node:os');
const path = require('node:path');
const { chromium } = require('playwright');
const repoPaths = require('../../lib/repo-paths.cjs');
const { SITE_ROUTES } = require('../../ci/site-artifact.cjs');
const {
	APP_SERVE_ROOT,
	APP_FOLDER,
	serveStatic,
	installFakeHost
} = require('../lib/app-window-host.cjs');
const { keyNames, pageScript, settled, strangers } = require('../lib/keyboard-sighting.cjs');
const { WINDOWS } = require('./app-windows-fixtures.cjs');
const smoke = require('./site-artifact-smoke.playwright.cjs');

const UI = `/${APP_FOLDER}/_shared/ui/`;
const SHARED_UI = path.join(APP_SERVE_ROOT, UI);
const LOCALE = 'fr';
const PAGE_SCRIPT = pageScript();
const KEY_NAMES = keyNames();
const VIEWPORT = Object.freeze({ width: 1440, height: 900 });
const TIMEOUT_MS = 60000;
// A page is read once its markup has been still for quietMs, or after limitMs.
const SETTLE = Object.freeze({ quietMs: 200, limitMs: 3000 });
// The bridge each host family gives a window: WebView2, or WebKit on macOS and Linux.
const FAMILIES = Object.freeze({ windows: 'windows', macos: 'webkit', linux: 'webkit' });

// ============================
// ======= 1/ Pages ===========
// ============================

const STUDIO = 'layout_editor_window';
const BOARD = 'svg.keyviz';

/** The strings, the start layout and the layers.toml the hosts hand the layout editor. */
function studioData() {
	const shared = repoPaths.abs('ergoptia.shared');
	return {
		strings: JSON.parse(
			fs.readFileSync(path.join(shared, 'core/i18n/data/locales', `${LOCALE}.json`), 'utf8')
		),
		keylayout: fs.readFileSync(
			path.join(repoPaths.abs('layouts'), 'catalog/common/ergopti/ergopti.keylayout'),
			'utf8'
		),
		layers: fs.readFileSync(path.join(shared, 'layouts/data/layers.recommended.toml'), 'utf8')
	};
}

/** Answers the Studio's messages as a host does when its « Navigation layer » row opens it. */
function openStudioOnNav({ data, platform }) {
	const post = (message) => {
		if (message === 'ready' || message.action === 'ready') {
			window.initData({ strings: data.strings, nav_apply: true, state: { platform } });
			window.studioNav({ text: data.layers, hold: 'AltLeft' });
			window.sourceData({ text: null, folder: 'layout_sources/' });
		} else if (message.action === 'composer_open') {
			window.composerData({
				sources: [{ id: 'ergopti', name: 'Ergopti', convention: 'iso', text: data.keylayout }]
			});
		} else if (message.action === 'studio_corpus') {
			// The host runs a corpus's tables in the page, then says so.
			const tables = document.createElement('script');
			tables.src = `../layout_analysis/_generated/corpus_${message.id}.js`;
			tables.onload = () => window.studioCorpus({ request: message.request, ok: true });
			document.head.append(tables);
		}
	};
	const seen = window.__hostMessages;
	const deliver = seen.push.bind(seen);
	seen.push = (message) => {
		setTimeout(() => post(message), 0);
		return deliver(message);
	};
}

// The Comparer's own tabs: most of its boards sit in one of them.
const COMPARER_TABS = '.page-steps button';

/** Clicks its way to a page of the Studio, and waits for what it shows. */
const open = (clicks, ready) => async (page) => {
	for (const target of clicks) await page.click(target);
	await page.locator(ready).first().waitFor({ state: 'visible' });
};

/** The pages that show a keyboard and have no window fixture: the Studio and the Lab's own. */
function boardPages() {
	const data = studioData();
	const studio = Object.entries(FAMILIES).map(([platform, family]) => ({
		id: STUDIO,
		label: `${STUDIO} on ${platform}`,
		bridge: 'layout_editor_window_bridge',
		family,
		seed: { script: openStudioOnNav, arg: { data, platform } },
		ready: '.le-tab.active[data-layer="nav"]',
		board: true,
		// The hosts differ in what they push, never in these two pages: one host walks them.
		states:
			platform === 'windows'
				? [
						{
							name: 'compare',
							enter: open(['#studio-tab-compare'], '#la-tabs button'),
							tour: COMPARER_TABS
						},
						{
							name: 'optimize',
							enter: open(
								['#studio-tab-compare', '#la-group-optimize'],
								`#studio-optimizer ${BOARD}`
							)
						}
					]
				: []
	}));
	const page = (id, more) => ({
		id,
		query: `?lang=${LOCALE}`,
		ready: `${BOARD} >> visible=true`,
		board: true,
		bare: true,
		...more
	});
	return [
		...studio,
		page('layout_editor'),
		page('layout_analysis', { ready: '#la-tabs button', tour: COMPARER_TABS }),
		page('layout_optimizer'),
		page('layout_try'),
		page('ergotype')
	];
}

/** The page folders of the shared UI that no target opens. */
function unopened(targets) {
	const opened = new Set(targets.map((target) => target.id));
	return fs
		.readdirSync(SHARED_UI, { withFileTypes: true })
		.filter(
			(entry) =>
				entry.isDirectory() && fs.existsSync(path.join(SHARED_UI, entry.name, 'index.html'))
		)
		.map((entry) => entry.name)
		.filter((id) => !opened.has(id));
}

// ============================
// ======= 2/ Sighting ========
// ============================

/** What every frame of a page shows, folded parts open, each stranger with the frame it is in. */
async function sightPage(page) {
	const total = { keyviz: 0, strangers: [] };
	for (const frame of page.frames()) {
		if (frame !== page.mainFrame() && (frame.url() === '' || frame.url() === 'about:blank'))
			continue;
		await frame.waitForFunction(() => !document.querySelector('[aria-busy="true"]'), null, {
			timeout: TIMEOUT_MS
		});
		await frame.evaluate(() => {
			for (const disclosure of document.querySelectorAll('details')) disclosure.open = true;
		});
		await frame.evaluate(settled, SETTLE);
		const shown = await frame.evaluate(PAGE_SCRIPT);
		total.keyviz += shown.keyviz;
		const inside = frame === page.mainFrame() ? '' : ` in ${new URL(frame.url()).pathname}`;
		for (const stranger of strangers(shown, KEY_NAMES))
			total.strangers.push({ ...stranger, where: stranger.where + inside });
	}
	return total;
}

/** What a page shows as it is, then on each tab a tour walks. */
async function tourPage(page, tour) {
	const total = await sightPage(page);
	const tabs = tour ? await page.locator(tour).all() : [];
	assert.ok(!tour || tabs.length > 0, `no tab to walk: ${tour}`);
	for (const tab of tabs) {
		// A view's button shows under its own tab only.
		await tab.evaluate((button) => button.click());
		const name = (await tab.textContent()).trim();
		const seen = await sightPage(page);
		total.keyviz += seen.keyviz;
		for (const stranger of seen.strangers)
			total.strangers.push({ ...stranger, where: `${stranger.where} on the tab « ${name} »` });
	}
	return total;
}

/** One line per keyboard keyviz did not draw. */
function problemsOf(where, seen, needsBoard) {
	const problems = seen.strangers.map(
		(stranger) =>
			`${where}: ${stranger.where} shows a keyboard keyviz did not draw (${stranger.shows})`
	);
	if (needsBoard && seen.keyviz === 0) problems.push(`${where}: shows no keyviz board`);
	return problems;
}

/** Runs jobs over a few contexts at once; every problem and every failure is reported. */
async function runJobs(jobs, visit) {
	const problems = [];
	let boards = 0;
	let next = 0;
	const worker = async () => {
		while (next < jobs.length) {
			const job = jobs[next++];
			try {
				const { seen, needsBoard } = await visit(job);
				boards += seen.keyviz;
				problems.push(...problemsOf(job.where, seen, needsBoard));
			} catch (error) {
				problems.push(`${job.where}: could not be read: ${error.message}`);
			}
		}
	};
	await Promise.all(Array.from({ length: os.availableParallelism() }, worker));
	return { problems, boards, pages: jobs.length };
}

// ============================
// ======= 3/ Proofs ==========
// ============================

const ROWS = Object.freeze(['azertyuiop', 'qsdfghjklm', 'wxcvbn,;:!']);
const KEY = 'display:inline-block;width:40px;height:40px;border:1px solid #888;margin:2px';
const rowsOf = (rows, key, wrap) =>
	rows.map((row, y) => wrap([...row].map((char, x) => key(char, x, y)).join(''))).join('');
const htmlBoard = (rows) =>
	rowsOf(
		rows,
		(char) => `<span style="${KEY}">${char}</span>`,
		(row) => `<div style="white-space:nowrap">${row}</div>`
	);
const svgBoard = (rows) =>
	`<svg width="500" height="160">${rowsOf(
		rows,
		(char, x, y) =>
			`<rect x="${x * 44 + y * 12}" y="${y * 44}" width="40" height="40" fill="#ddd"/>` +
			`<text x="${x * 44 + y * 12 + 14}" y="${y * 44 + 26}">${char}</text>`,
		(row) => row
	)}</svg>`;
const tableBoard = (rows) =>
	`<table>${rowsOf(
		rows,
		(char) => `<td style="width:30px;height:30px">${char}</td>`,
		(row) => `<tr>${row}</tr>`
	)}</table>`;
// The editor's « layout as a table », a row per key and a column per layer, beside
// a table of scores whose « i » buttons reach the same rows.
const LAYER_TABLE = [...'aeisrêxàjvkdutc'].map((letter) => {
	const capital = letter.toUpperCase();
	return [letter, capital, capital, 'i', 'i'];
});
// A layer's board: its key names, its other keys blank.
const BLANK_ROW = Object.freeze(Array(10).fill(''));
const LAYER_ROWS = Object.freeze([
	['Échap', ...BLANK_ROW, 'Ret. arrière'],
	['Tab', ...BLANK_ROW, 'Entrée'],
	['Maj', ...BLANK_ROW, 'Maj'],
	['Ctrl', ...BLANK_ROW, 'AltGr']
]);
const layerBoard = LAYER_ROWS.map(
	(row) =>
		`<div style="display:flex">${row
			.map((name) => `<span style="${KEY};flex:none;width:60px;font-size:10px">${name}</span>`)
			.join('')}</div>`
).join('');
const SHORTCUTS = ['Ctrl Tab', 'Alt Tab', 'Maj Entrée', 'Ctrl Échap', 'AltGr Tab']
	.map(
		(keys) =>
			`<p>${keys
				.split(' ')
				.map((key) => `<kbd>${key}</kbd>`)
				.join(' + ')} : une phrase qui dit ce que fait le raccourci</p>`
	)
	.join('');
const ALPHABET = Object.freeze(['abcdefghi', 'jklmnopqr', 'stuvwxyz']);

/** Each proof: what the page holds, and how many keyboards must be reported. */
const PROOFS = Object.freeze([
	{ name: 'drawn in HTML', body: htmlBoard(ROWS), strangers: 1 },
	{ name: 'drawn in SVG', body: svgBoard(ROWS), strangers: 1 },
	{ name: 'drawn in a table', body: tableBoard(ROWS), strangers: 1 },
	{ name: 'a layer without a letter', body: layerBoard, strangers: 1 },
	{ name: 'one hand only', body: htmlBoard(['qwert', 'asdfg', 'zxcvb']), strangers: 1 },
	{
		name: 'drawn in a canvas',
		body: '<canvas aria-label="Clavier AZERTY" width="300" height="100"></canvas>',
		strangers: 1
	},
	{
		name: 'in a shadow tree',
		body: `<div id="host"></div><script>document.getElementById('host').attachShadow({mode:'open'}).innerHTML=${JSON.stringify(htmlBoard(ROWS))}</script>`,
		strangers: 1
	},
	{
		name: 'two of them',
		body: htmlBoard(ROWS) + '<p>…</p><br><br>' + svgBoard(ROWS),
		strangers: 2
	},
	{ name: 'inside keyviz', body: `<div class="keyviz-root">${svgBoard(ROWS)}</div>`, strangers: 0 },
	{ name: 'hidden', body: `<div hidden>${htmlBoard(ROWS)}</div>`, strangers: 0 },
	{ name: 'a character table', body: htmlBoard(ALPHABET), strangers: 0 },
	{ name: 'a table of what each key types', body: tableBoard(LAYER_TABLE), strangers: 0 },
	{ name: 'a list of shortcuts', body: SHORTCUTS, strangers: 0 },
	{ name: 'prose', body: '<p>Le clavier affiche des lettres : a, z, e, r, t, y.</p>', strangers: 0 }
]);

/** Proves the sighting on small pages before it judges the real ones. */
async function prove(browser) {
	const page = await browser.newPage({ viewport: VIEWPORT });
	for (const proof of PROOFS) {
		await page.setContent(`<!doctype html><body>${proof.body}</body>`);
		const seen = strangers(await page.evaluate(PAGE_SCRIPT), KEY_NAMES);
		assert.equal(seen.length, proof.strangers, `proof « ${proof.name} »: ${JSON.stringify(seen)}`);
	}
	await page.close();
}

// ============================
// ======= 4/ The app =========
// ============================

/** Opens one page of the app with its fake host, filled and ready. */
async function openTarget(browser, origin, target) {
	const context = await browser.newContext({ viewport: VIEWPORT, reducedMotion: 'reduce' });
	context.setDefaultTimeout(TIMEOUT_MS);
	await context.route(
		(url) => !url.href.startsWith(origin + '/'),
		(route) => route.abort()
	);
	const page = await context.newPage();
	if (!target.bare)
		await page.addInitScript(installFakeHost, {
			bridge: target.bridge,
			family: target.family || FAMILIES.windows,
			locale: LOCALE,
			host: target.host ? target.host.toString() : null
		});
	if (target.seed) await page.addInitScript(target.seed.script, target.seed.arg);
	await page.goto(origin + UI + target.id + '/index.html' + (target.query || ''));
	if (target.fill) await target.fill(page);
	await page.locator(target.ready).first().waitFor({ state: 'visible' });
	return { context, page };
}

/** Every window and Lab page in every state. */
async function checkApp(browser) {
	const targets = [...WINDOWS, ...boardPages()];
	const missing = unopened(targets);
	assert.deepEqual(missing, [], 'pages of the shared UI this check never opens');
	const server = await serveStatic(APP_SERVE_ROOT, 0);
	const origin = `http://127.0.0.1:${server.address().port}`;
	const jobs = targets.flatMap((target) =>
		[{ name: 'filled', enter: null }, ...(target.states || [])].map((state) => ({
			target,
			state,
			where: `${target.label || target.id} (${state.name})`
		}))
	);
	try {
		return await runJobs(jobs, async ({ target, state }) => {
			const { context, page } = await openTarget(browser, origin, target);
			try {
				if (state.enter) await state.enter(page);
				const tour = state.enter ? state.tour : target.tour;
				return { seen: await tourPage(page, tour), needsBoard: target.board === true };
			} finally {
				await context.close();
			}
		});
	} finally {
		server.close();
	}
}

// ============================
// ======= 5/ The site ========
// ============================

// The button that shows the reference keyboard of the layout's pages.
const REFERENCE_TOGGLE = '#afficher-clavier-reference';

/** Every route of a built site. */
async function checkSite(browser, site, basePath) {
	const refused = [];
	const server = http.createServer((request, response) =>
		smoke.serveRequest(site, basePath, request, response, refused)
	);
	await new Promise((resolve, reject) => {
		server.once('error', reject);
		server.listen(0, '127.0.0.1', resolve);
	});
	const origin = `http://127.0.0.1:${server.address().port}`;
	const jobs = SITE_ROUTES.map((route) => ({ route, where: basePath + route }));
	try {
		return await runJobs(jobs, async ({ route }) => {
			const context = await browser.newContext({ viewport: VIEWPORT, reducedMotion: 'reduce' });
			context.setDefaultTimeout(TIMEOUT_MS);
			await context.route(
				(url) => !url.href.startsWith(origin + '/'),
				(request) => request.abort()
			);
			try {
				const page = await context.newPage();
				const response = await page.goto(origin + basePath + route, { waitUntil: 'networkidle' });
				assert.ok(response?.ok(), 'route refused');
				await page.locator('main').first().waitFor({ state: 'visible' });
				await smoke.settleFrames(page);
				const toggle = page.locator(REFERENCE_TOGGLE);
				const hasReference = (await toggle.count()) > 0;
				if (hasReference) {
					await toggle.click();
					await page.locator(BOARD).first().waitFor({ state: 'visible' });
				}
				return { seen: await sightPage(page), needsBoard: hasReference };
			} finally {
				await context.close();
			}
		});
	} finally {
		server.close();
	}
}

// ============================
// ======= 6/ Command =========
// ============================

async function main(args = process.argv.slice(2)) {
	const app = args.length === 1 && args[0] === 'app';
	assert.ok(app || args.length === 2, 'Usage: app | <site directory> <base path>');
	const browser = await chromium.launch({
		...(process.env.CHROMIUM_EXECUTABLE ? { executablePath: process.env.CHROMIUM_EXECUTABLE } : {})
	});
	try {
		await prove(browser);
		const { problems, boards, pages } = app
			? await checkApp(browser)
			: await checkSite(browser, path.resolve(args[0]), args[1]);
		assert.deepEqual(problems, [], `${problems.length} keyboard problem(s)`);
		assert.ok(boards > 0, 'no keyviz board was seen: the pages did not draw');
		console.log(
			`[OK] ${pages} pages and states show no keyboard but keyviz's; ${boards} keyviz drawings seen, ${PROOFS.length} proofs held.`
		);
	} finally {
		await browser.close();
	}
}

main().catch((error) => {
	console.error(error);
	process.exitCode = 1;
});
