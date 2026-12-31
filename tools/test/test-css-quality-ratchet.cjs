// tools/test/test-css-quality-ratchet.cjs

/**
 * ==============================================================================
 * MODULE: CSS Quality Ratchet
 * DESCRIPTION:
 * Holds every stylesheet of the repository (the app windows and WebViews, the
 * Lab and Studio, keyviz, the trainer, the analyzer and the website; .css
 * files and the <style> blocks of HTML and Svelte) to the styling rules of
 * skill quality-bar: no hard-coded colour, no px, no !important, no ID
 * selector, flat specificity and every rule inside an explicit @layer.
 * {tools.lib}/quality/css.cjs defines each kind; the per-file counts sit in
 * {tools.lint}/baselines/css-quality-baseline.json and may only go down, and a new file
 * starts at zero.
 *
 * The app windows are not asked for layers: the oldest WebViews they run on
 * (macOS 11 to 12.2, WebView2 before 99) drop an @layer block with every rule
 * in it, so test-app-windows-engine-floor.cjs refuses one there until the
 * floors rise (maintainer-decisions.md, 2026-12-22).
 *
 * Exempt: generated outputs (their generator owns the values and is held to
 * the rule instead), vendored third-party sheets, font bundles and the Claude
 * skill mirror.
 *
 * USAGE: node {tools.test}/test-css-quality-ratchet.cjs [--shrink|--report|--self-test]
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const path = require('node:path');
const repoPaths = require('../lib/repo-paths.cjs');
const { allOutputs } = require('../build/generators.cjs');
const { compare, runCli } = require('../lib/quality/literal-ratchet.cjs');
const css = require('../lib/quality/css.cjs');
const { isAppWindowFile } = require('../lib/quality/app-window-files.cjs');

const BASELINE_REL = repoPaths.rel('tools.lint', 'baselines/css-quality-baseline.json');

/** Counts a file; an app window's sheet owes no layer. */
function count(rel, text) {
	const { unlayered, ...counts } = css.scanFile(rel, text);
	return unlayered && !isAppWindowFile(rel) ? { ...counts, unlayered } : counts;
}

function selfTest() {
	// Each kind, planted once, is seen once.
	const planted = [
		'#main { color: #1e88e5; }',
		'.a { margin: 4px !important; background: rgb(0 0 0 / 50%); border-color: red; }',
		'.a .b .c:hover { padding: 0; }',
		'@media (min-width: 600px) { @layer components { .ok { color: var(--x); } } }'
	].join('\n');
	assert.deepEqual(css.scanCss(planted), {
		colour: 3,
		px: 2,
		important: 1,
		id_selector: 1,
		specificity: 1,
		unlayered: 3
	});
	// Derived colours and non-colour words are not hard-coded colours.
	assert.deepEqual(
		css.scanCss(
			'@layer base { .a { color: hsl(var(--hue) 40% 30%); background: oklch(from var(--base) l c h);' +
				' border-color: color-mix(in oklch, var(--a), transparent); font-family: Red, sans-serif;' +
				' content: "#fff 3px"; background-image: url(x.svg#red); grid-area: tan; } }'
		),
		{}
	);
	// Selectors Level 4 weights: :where() is free, :is() takes its heaviest argument.
	assert.deepEqual(css.specificity(':where(#a .b) .c'), [0, 1, 0]);
	assert.deepEqual(css.specificity('.a:is(.b, #c)'), [1, 1, 0]);
	assert.deepEqual(css.specificity('a::before'), [0, 0, 2]);
	// Keyframe steps are not selectors; <style> blocks of HTML are read.
	assert.deepEqual(css.scanCss('@keyframes k { 0% { opacity: 0; } }'), {});
	assert.deepEqual(
		css.scanFile('x.html', '<style>.a{top:1px}</style><!-- <style>.b{top:1px}</style> -->'),
		{
			px: 1,
			unlayered: 1
		}
	);
	// The website owes its layers, an app window and the source mounted there do not.
	const page = repoPaths.rel('ergoptia.shared', 'ui', 'planted', 'style.css');
	const mounted = repoPaths.rel('ergotype', 'src', 'web', 'planted.css');
	assert.deepEqual(count(page, '.a { top: 1px; }'), { px: 1 });
	assert.deepEqual(count(mounted, '.a { top: 1px; }'), { px: 1 });
	const phone = repoPaths.rel('lab', 'src', 'web', 'layout_phone', 'style.css');
	assert.deepEqual(count(phone, '.a { top: 1px; }'), { px: 1 });
	assert.deepEqual(count('site/style.css', '.a { top: 1px; }'), { px: 1, unlayered: 1 });
	assert.equal(compare({ 'x.css': { px: 2 } }, { 'x.css': { px: 1 } }).rises.length, 1);
}

if (require.main === module)
	runCli({
		name: 'css quality',
		baselineRel: BASELINE_REL,
		comment:
			'Per stylesheet departures from the styling rules of skill quality-bar ({tools.lib}/quality/css.cjs defines each kind). Counts may only go down and a new file starts at zero; after a cleanup run ' +
			`node ${path.posix.join(repoPaths.rel('tools.test'), path.basename(__filename))} --shrink and commit this file with it.`,
		riseHint:
			"read colours from the surface token file, use rem/em/%, drop !important and ID selectors, keep selectors at or under (0,2,1) and put the website's rules inside an @layer (never an app window's)",
		exemptGlobs: ['**/vendor/**', '**/_generated/**', '**/fonts/**', '**/icomoon/**', '.claude/**'],
		exemptFiles: [BASELINE_REL, ...allOutputs()],
		count,
		selfTest
	});
