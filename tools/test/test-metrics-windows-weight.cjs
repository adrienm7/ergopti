// tools/test/test-metrics-windows-weight.cjs

/**
 * ==============================================================================
 * MODULE: Metrics Windows Weight Budget
 * DESCRIPTION:
 * Holds what each metrics window makes the WebView load and parse before it
 * shows a figure: the bytes of its page and of every script and stylesheet the
 * page names, vendored charts included. It is the part of the opening time that
 * does not depend on the machine running the test; the milliseconds themselves
 * are compared tree against tree by {tools}/bench/metrics-windows.cjs.
 *
 * A budget only moves down: when a change makes a window lighter, lower its
 * number here in the same commit, so the next one cannot spend it silently.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');

const repoPaths = require('../lib/repo-paths.cjs');

const UI = repoPaths.abs('lab.ui');
// Bytes measured on 2026-12-24. The typing window is 98 KB lighter than before its
// redesign: it loads the keyboard drawing alone, not the whole keyviz bundle, and that
// drawing has no legend for the keys that run an action, nor the package's comments.
// The screen-time window draws without Chart.js: a third lighter.
const BUDGET = Object.freeze({ metrics_typing: 1012888, metrics_apps: 336830 });

/**
 * The files a page loads, itself first.
 * @param {string} app
 * @param {string} html
 * @returns {string[]} Absolute paths.
 */
function loadedFiles(app, html) {
	const folder = path.join(UI, app);
	const names = [
		...[...html.matchAll(/<script\b[^>]*\bsrc="([^"]+)"/g)].map((match) => match[1]),
		...[...html.matchAll(/<link\b[^>]*>/g)]
			.map((match) => match[0])
			.filter((tag) => /\brel="stylesheet"/.test(tag))
			.map((tag) => /\bhref="([^"]+)"/.exec(tag)[1])
	];
	for (const name of names)
		assert(!/^[a-z]+:|^\/\//i.test(name), `${app} loads ${name} from outside its folder`);
	return [path.join(folder, 'index.html'), ...names.map((name) => path.resolve(folder, name))];
}

for (const [app, budget] of Object.entries(BUDGET)) {
	const files = loadedFiles(app, fs.readFileSync(path.join(UI, app, 'index.html'), 'utf8'));
	assert(files.length > 5, `${app}: the scan found too few files to be reading the page`);
	const weight = files.reduce((sum, file) => sum + fs.statSync(file).size, 0);
	assert(
		weight <= budget,
		`${app} loads ${weight} bytes, over its budget of ${budget}: make it lighter`
	);
	console.log(`${app}: ${weight} of ${budget} bytes, ${files.length} files`);
}
