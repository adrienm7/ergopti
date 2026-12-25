// tools/test/test-keyboards-use-keyviz.cjs

/**
 * ==============================================================================
 * MODULE: Every Keyboard Is Drawn By keyviz
 * DESCRIPTION:
 * Every keyboard the app, the Lab, the analysis packages, the site and the
 * video show is drawn by @ergopti/keyviz (maintainer, 2026-12-21: « tous les
 * claviers doivent utiliser keyviz », the layout editor, the analysis, the
 * optimizer and the try page included). One renderer: a page gives keyviz a
 * model, a geometry and its marks, and never draws keys itself.
 *
 * FEATURES & RATIONALE:
 * 1. A sweep of every display source outside the package refuses the shapes a
 *    hand-drawn board takes: keys placed one by one (style.left and top, or
 *    --x and --y grid variables), a row of physical key codes written out in
 *    reading order, an SVG drawn from the metrics' key positions, the site's
 *    former key and row markup.
 * 2. A registry of every keyboard display: each file mounts keyviz (directly
 *    or through the Lab's board/keyviz_board.js), and each page it runs in
 *    loads keyviz (the bundle, its stylesheet and the Lab's adapter, in that
 *    order, or the package's entry). A file that mounts keyviz but is not in
 *    the registry fails too, so the registry stays the full list.
 * 3. Not vacuous: the registry holds at least MIN_DISPLAYS displays, the sweep
 *    reads at least MIN_SCANNED files, and each refused shape is proved to
 *    match the old drawing it stands for.
 * 4. What this reading of the code cannot see, a keyboard drawn in a way not
 *    listed here, browser/keyboards-use-keyviz.playwright.cjs sees on the
 *    rendered pages.
 * 5. No pending exception: every display listed here mounts keyviz.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const repoPaths = require('../lib/repo-paths.cjs');

// The tree the gate reads: the repository, or another checkout (the old tree
// the gate was proved to refuse) given as KEYBOARDS_ROOT.
const ROOT = process.env.KEYBOARDS_ROOT
	? path.resolve(process.env.KEYBOARDS_ROOT)
	: repoPaths.REPO_ROOT;
const KEYVIZ = repoPaths.rel('keyviz');
const LAB_UI = repoPaths.rel('lab.ui');
const LAB = repoPaths.rel('lab');
const SITE = repoPaths.rel('site');
const VIDEO = repoPaths.rel('video');
const ANALYZER = repoPaths.rel('analyzer');
const OPTIMIZER = repoPaths.rel('optimizer');
const ERGOTYPE = repoPaths.rel('ergotype');

// The sources that draw what a reader sees: the shared UI, the Lab, the site,
// the video, and the web part of every package (its common part reads and
// writes data, a layout file's key order among it, and draws nothing).
const DISPLAY_ROOTS = [LAB_UI, `${LAB}/src`, `${SITE}`, `${VIDEO}/src`];
const PACKAGE_WEB = /^packages\/(?:[^/]+\/)+src\/web(?:\/|$)/;
const SOURCE = /\.(?:js|mjs|cjs|ts|tsx|svelte|html)$/;
const SKIPPED = /(?:^|\/)(?:node_modules|_generated|vendor|tests?|fixtures)(?:\/|$)/;
const MIN_SCANNED = 300;
const MIN_DISPLAYS = 10;

// No display waits for a migration; an entry here must say why it is not keyviz yet.
const PENDING = Object.freeze([]);

/**
 * The shapes of a hand-drawn board, each with a line of the drawing it was
 * written against (the proof it can match).
 */
const REFUSED_SHAPES = Object.freeze([
	{
		id: 'positioned-key',
		what: 'a key element placed by its own left or top',
		pattern: /\b(?:key|cap)\.style\.(?:left|top)\s*=/,
		proof: 'key.style.left = across(left - minX);'
	},
	{
		id: 'key-grid-variables',
		what: 'a key placed on a grid through --x and --y variables',
		pattern: /--x:\s*\$\{[^}]+\}\s*;\s*--y:/,
		proof: 'style: `--x:${g.col};--y:${g.row - top};--w:${g.width}`'
	},
	{
		id: 'written-key-row',
		what: 'a row of physical keys written out in reading order',
		pattern:
			/['"]KeyQ['"]\s*,\s*['"]KeyW['"]\s*,\s*['"]KeyE['"]\s*,\s*['"]KeyR['"]\s*,\s*['"]KeyT['"]/,
		proof: "const BOARD_ROWS = [['KeyQ', 'KeyW', 'KeyE', 'KeyR', 'KeyT', 'KeyY']];"
	},
	{
		id: 'svg-from-key-positions',
		what: 'an SVG keyboard drawn from the metrics key positions',
		pattern: /\bKEY_POSITIONS\b[\s\S]*<rect\b|<rect\b[\s\S]*\bKEY_POSITIONS\b/,
		proof: 'Object.entries(KEY_POSITIONS).forEach(() => svg.push(`<rect x="${sx}"/>`));'
	},
	{
		id: 'site-key-markup',
		what: "the site's former hand-written key and row markup",
		pattern: /\bkeyboard-(?:key|row|drawing)\b/,
		proof: '<div class="keyboard-row center"><div class="keyboard-key" data-finger="index">'
	}
]);

/** Each display: the file that shows a keyboard, how it mounts keyviz, the pages it runs in. */
const LAB_PAGE = Object.freeze([
	/<link rel="stylesheet" href="(?:\.\.\/)?\.\.\/keyviz\.css" \/>/,
	/_generated\/keyviz_bundle\.js"><\/script>[\s\S]*board\/keyviz_board\.js"><\/script>/
]);
// A Lab page draws through the adapter (board/keyviz_board.js), read in place
// or bound to KEYS: it reads window.LAYOUT_KEYVIZ and calls KEYS.draw.
const LAB_DRAW = Object.freeze({
	test: (text) =>
		/\bLAYOUT_KEYVIZ\.draw\(/.test(text) ||
		(/\bwindow\.LAYOUT_KEYVIZ\b/.test(text) && /\bKEYS\.draw\(/.test(text))
});
const DISPLAYS = Object.freeze([
	{
		id: 'lab-try',
		file: `${LAB}/src/web/layout_try/try_page.js`,
		mounts: LAB_DRAW,
		pages: [`${LAB}/src/web/layout_try/index.html`]
	},
	{
		id: 'lab-comparer',
		file: `${ANALYZER}/src/web/comparer_page.js`,
		mounts: LAB_DRAW,
		pages: [`${ANALYZER}/src/web/index.html`, `${LAB_UI}/layout_editor_window/index.html`]
	},
	{
		id: 'lab-fingering',
		file: `${ANALYZER}/src/web/fingering_editor.js`,
		mounts: LAB_DRAW,
		pages: [
			`${ANALYZER}/src/web/index.html`,
			`${OPTIMIZER}/src/web/index.html`,
			`${LAB}/src/web/layout_editor/index.html`,
			`${LAB_UI}/layout_editor_window/index.html`
		]
	},
	{
		id: 'lab-optimizer',
		file: `${OPTIMIZER}/src/web/optimizer_page.js`,
		mounts: LAB_DRAW,
		pages: [`${OPTIMIZER}/src/web/index.html`, `${LAB_UI}/layout_editor_window/index.html`]
	},
	{
		id: 'lab-editor',
		file: `${LAB}/src/web/layout_editor/editor_page.js`,
		mounts: LAB_DRAW,
		pages: [`${LAB}/src/web/layout_editor/index.html`, `${LAB_UI}/layout_editor_window/index.html`]
	},
	{
		id: 'app-typing-heatmap',
		file: `${LAB_UI}/metrics_typing/table.js`,
		mounts: /\bwindow\.KEYVIZ\b[\s\S]*\brenderSvg\(/,
		pages: [`${LAB_UI}/metrics_typing/index.html`],
		page: [
			/<link rel="stylesheet" href="\.\.\/_generated\/keyviz_drawing\.css" \/>/,
			/\.\.\/_generated\/keyviz_drawing\.js"><\/script>[\s\S]*board\/keyviz_board\.js"><\/script>/
		]
	},
	{
		id: 'app-keyboard-map',
		file: `${LAB_UI}/keyboard_map/board.js`,
		mounts: LAB_DRAW,
		pages: [`${LAB_UI}/keyboard_map/index.html`]
	},
	{
		id: 'app-home-row',
		file: `${LAB_UI}/home_row/script.js`,
		mounts: LAB_DRAW,
		pages: [`${LAB_UI}/home_row/index.html`]
	},
	{
		id: 'app-keyboards-editor',
		file: `${LAB_UI}/keyboards_editor/script.js`,
		mounts: LAB_DRAW,
		pages: [`${LAB_UI}/keyboards_editor/index.html`]
	},
	{
		id: 'site-keyboard',
		file: `${SITE}/lib/keyboard/SiteKeyboard.svelte`,
		mounts: /import \{ mountKeyviz \} from '@ergopti\/keyviz';[\s\S]*\bmountKeyviz\(/,
		pages: [],
		page: []
	},
	{
		id: 'site-illustration',
		file: `${SITE}/lib/keyboard/KeyvizIllustration.svelte`,
		mounts: /import \{[^}]*\bmountKeyviz\b[^}]*\} from '@ergopti\/keyviz';[\s\S]*\bmountKeyviz\(/,
		pages: [],
		page: []
	},
	{
		id: 'site-picture',
		file: `${SITE}/lib/server/layout-keys.server.js`,
		mounts: /from '@ergopti\/keyviz';[\s\S]*\brenderSvg\(/,
		pages: [],
		page: []
	},
	{
		id: 'site-learn-figures',
		file: `${SITE}/lib/server/learn-keyboards.server.js`,
		mounts: /from '@ergopti\/keyviz';[\s\S]*\brenderSvg\(/,
		pages: [],
		page: []
	},
	{
		id: 'site-layout-page',
		file: `${SITE}/lib/server/layouts.server.js`,
		mounts: /from '@ergopti\/keyviz';[\s\S]*\brenderSvg\(/,
		pages: [],
		page: []
	},
	{
		id: 'site-playground',
		file: `${SITE}/lib/islands/playground/Playground.svelte`,
		mounts: /from '@ergopti\/keyviz';[\s\S]*\brenderSvg\(/,
		pages: [],
		page: []
	},
	{
		id: 'site-keyviz-page',
		file: `${SITE}/lib/islands/keyviz/index.js`,
		mounts: /import \{[^}]*\bmountKeyviz\b[^}]*\} from '@ergopti\/keyviz';[\s\S]*\bmountKeyviz\(/,
		pages: [],
		page: []
	},
	{
		id: 'video-board',
		file: `${VIDEO}/src/common/components/KeyvizBoard.tsx`,
		mounts: /from '@ergopti\/keyviz';[\s\S]*\brenderSvg\(/,
		pages: [],
		page: []
	},
	{
		id: 'ergotype',
		file: `${ERGOTYPE}/src/web/page.js`,
		mounts: /\bmountKeyviz\(/,
		pages: [],
		page: []
	}
]);
// A file that mounts keyviz: it must be one of the displays.
const MOUNTS_KEYVIZ = Object.freeze({
	test: (text) =>
		LAB_DRAW.test(text) ||
		/\bmountKeyviz\(|\bLAYOUT_KEYVIZ\.mount\(|(?:from '@ergopti\/keyviz';|\bwindow\.KEYVIZ\b)[\s\S]*\brenderSvg\(/.test(
			text
		)
});
// The files that mount keyviz on behalf of the displays: the package and the Lab's adapter.
const RENDERERS = Object.freeze([KEYVIZ, `${ANALYZER}/src/web/board/keyviz_board.js`]);

// ============================
// ======= Reading ============
// ============================

/** The mount copies of the shared UI (manifest/paths.json mounts): their sources are scanned. */
function mountTargets() {
	const manifest = JSON.parse(fs.readFileSync(path.join(ROOT, 'manifest', 'paths.json'), 'utf8'));
	return (manifest.mounts || []).map((mount) => repoPaths.expand(mount.to));
}

/** Every display source under the roots, relative and with forward slashes. */
function displaySources() {
	const mounts = mountTargets();
	const out = new Set();
	const walk = (rel) => {
		const full = path.join(ROOT, rel);
		if (!fs.existsSync(full)) return;
		for (const entry of fs.readdirSync(full, { withFileTypes: true })) {
			const child = `${rel}/${entry.name}`;
			if (SKIPPED.test(child) || mounts.some((to) => child === to || child.startsWith(`${to}/`)))
				continue;
			if (entry.isDirectory()) walk(child);
			else if (SOURCE.test(entry.name)) out.add(child);
		}
	};
	for (const root of DISPLAY_ROOTS) walk(root);
	const packages = repoPaths.rel('packages');
	const webOf = (rel) => {
		const full = path.join(ROOT, rel);
		if (!fs.existsSync(full)) return;
		for (const entry of fs.readdirSync(full, { withFileTypes: true })) {
			if (!entry.isDirectory() || SKIPPED.test(`${rel}/${entry.name}`)) continue;
			const child = `${rel}/${entry.name}`;
			if (PACKAGE_WEB.test(child)) walk(child);
			else webOf(child);
		}
	};
	webOf(packages);
	return [...out].sort();
}

const read = (rel) => fs.readFileSync(path.join(ROOT, rel), 'utf8');
const pendingReason = (rel) =>
	PENDING.find((entry) => entry.paths.some((p) => rel === p || rel.startsWith(`${p}/`)))?.reason;
const insideRenderer = (rel) => RENDERERS.some((p) => rel === p || rel.startsWith(`${p}/`));

// ============================
// ======= Checks =============
// ============================

/** The hand-drawn board shapes a text holds. */
function refusedShapes(text) {
	return REFUSED_SHAPES.filter((shape) => shape.pattern.test(text)).map((shape) => shape.id);
}

/**
 * The problems of the tree: hand-drawn boards, displays that do not mount
 * keyviz or whose pages do not load it, and keyviz mounts outside the registry.
 * @returns {{problems: string[], scanned: number}}
 */
function audit() {
	const problems = [];
	const files = displaySources();
	for (const rel of files) {
		if (insideRenderer(rel) || pendingReason(rel)) continue;
		for (const id of refusedShapes(read(rel)))
			problems.push(`${rel}: draws a keyboard itself (${id}); give keyviz the model instead`);
	}
	const registered = new Set(DISPLAYS.map((display) => display.file));
	for (const display of DISPLAYS) {
		if (display.pending) continue;
		if (!fs.existsSync(path.join(ROOT, display.file))) {
			problems.push(`${display.id}: ${display.file} does not exist`);
			continue;
		}
		if (!display.mounts.test(read(display.file)))
			problems.push(`${display.id}: ${display.file} does not mount keyviz`);
		for (const page of display.pages) {
			if (!fs.existsSync(path.join(ROOT, page))) {
				problems.push(`${display.id}: its page ${page} does not exist`);
				continue;
			}
			const html = read(page);
			for (const needed of display.page || LAB_PAGE)
				if (!needed.test(html)) problems.push(`${display.id}: ${page} does not load ${needed}`);
			const script = path.posix.basename(display.file);
			const at = html.indexOf(`${script}"></script>`);
			if (at < 0) problems.push(`${display.id}: ${page} does not load ${script}`);
			else if (html.search(/keyviz_(?:bundle|drawing)\.js/) > at)
				problems.push(`${display.id}: ${page} loads ${script} before keyviz`);
		}
	}
	for (const rel of files)
		if (
			!insideRenderer(rel) &&
			!pendingReason(rel) &&
			!registered.has(rel) &&
			MOUNTS_KEYVIZ.test(read(rel))
		)
			problems.push(`${rel}: mounts keyviz but is not a registered display`);
	return { problems, scanned: files.length };
}

// ============================
// ======= Proofs =============
// ============================

// Each refused shape matches the drawing it was written against.
for (const shape of REFUSED_SHAPES)
	assert.ok(shape.pattern.test(shape.proof), `${shape.id} does not match its own proof`);
// A keyviz mount is no refused shape.
assert.deepEqual(
	refusedShapes(
		"LAYOUT_KEYVIZ.draw(box, { model, geometry, options: { keys: { KeyQ: { style: { '--la-share': '10%' } } } } });"
	),
	[]
);
// The adapter's two forms are mounts; a page naming the adapter without drawing is not.
assert.ok(LAB_DRAW.test('window.LAYOUT_KEYVIZ.draw(box, config);'));
assert.ok(LAB_DRAW.test('KEYS.draw(box, config); const keys = window.LAYOUT_KEYVIZ;'));
assert.ok(!LAB_DRAW.test('const KEYS = window.LAYOUT_KEYVIZ; KEYS.heat(0.5);'));
assert.equal(DISPLAYS.filter((display) => display.pending).length, PENDING.length);
for (const entry of PENDING) assert.equal(typeof entry.reason, 'string');

// (keyviz-drawing-styles) A page that draws without mounting loads the rules of
// what it draws: the board, its keys and their states, and none of the parts it
// cannot write. The rules kept are the package's, word for word.
{
	const rules = (file) =>
		fs
			.readFileSync(repoPaths.abs('lab.ui', ...file), 'utf8')
			.replace(/\/\*[\s\S]*?\*\//g, '')
			.replace(/\s+/g, ' ');
	const whole = rules(['keyviz.css']);
	const drawing = rules(['_generated', 'keyviz_drawing.css']);
	const body = (css, selector) => css.slice(css.indexOf(`${selector} {`)).split('}')[0];
	for (const selector of [
		'.keyviz-root',
		'.keyviz-board',
		'.keyviz-cap',
		'.keyviz-button:focus-visible .keyviz-cap',
		'.keyviz-legend',
		".keyviz-root[data-theme='dark']"
	]) {
		assert.ok(whole.includes(`${selector} {`), `the package lost ${selector}`);
		assert.equal(body(drawing, selector), body(whole, selector), `the drawing's ${selector}`);
	}
	assert.ok(!/keyviz-(mag|toolbar|legend-item)/.test(drawing), 'the drawing carries other parts');
}

const { problems, scanned } = audit();
assert.ok(scanned >= MIN_SCANNED, `only ${scanned} display sources were read`);
assert.ok(
	DISPLAYS.filter((display) => !display.pending).length >= MIN_DISPLAYS,
	'the registry lost displays'
);
if (problems.length) {
	console.error(`[FAIL] ${problems.length} keyboard display problem(s):`);
	for (const problem of problems) console.error(`  - ${problem}`);
	process.exit(1);
}
console.log(
	`[OK] ${DISPLAYS.filter((d) => !d.pending).length} keyboard displays mount keyviz, ` +
		`${scanned} display sources draw no keyboard themselves; pending: ` +
		(PENDING.map((entry) => `${entry.paths[0]} (${entry.reason})`).join(', ') || 'none')
);
