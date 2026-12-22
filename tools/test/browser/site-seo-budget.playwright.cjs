// tools/test/browser/site-seo-budget.playwright.cjs

/**
 * ==============================================================================
 * MODULE: Site SEO Browser Budget
 * DESCRIPTION:
 * Runs the browser budget of {tools}/site-seo on a fixture build in headless
 * Chromium. A plain page passes with CLS 0 and TBT 0; a page that pushes its
 * text down after load is reported for CLS, one that blocks the main thread
 * for TBT, one that loads third-party scripts for third-party requests, so
 * the budget cannot pass vacuously. Set CHROMIUM_EXECUTABLE on a host whose
 * Chromium is not the one the pinned Playwright downloads.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const repoPaths = require('../../lib/repo-paths.cjs');

const lib = (name) => import(repoPaths.abs('tools', 'site-seo', 'lib', name));

async function main() {
	const { loadConfig } = await lib('config.js');
	const { readSite } = await lib('site-pages.js');
	const { runBrowserBudget } = await lib('browser-budget.js');
	const config = loadConfig();
	const page = (body, head = '') =>
		`<!doctype html><html lang="en"><head><meta charset="utf-8"><title>Fixture page title</title>${head}</head><body><main><h1>Title</h1><p>Some text that paints first.</p>${body}</main></body></html>`;
	const files = {
		'index.html': page('<p>Nothing moves.</p>'),
		'shift.html': page(
			'<p id="late">Moved.</p><script>setTimeout(() => { const block = document.createElement("div"); block.style.height = "300px"; document.querySelector("main").prepend(block); }, 300);</script>'
		),
		'block.html': page(
			'<script>setTimeout(() => { const end = performance.now() + 250; while (performance.now() < end) {} }, 50);</script>'
		),
		'third.html': page(
			'',
			[1, 2, 3, 4, 5]
				.map((index) => `<script async src="https://third-party.example/${index}.js"></script>`)
				.join('')
		)
	};
	const root = fs.mkdtempSync(path.join(os.tmpdir(), 'site-seo-budget-'));
	try {
		for (const [file, content] of Object.entries(files))
			fs.writeFileSync(path.join(root, file), content);
		const site = readSite(config, root);
		const { findings, results } = await runBrowserBudget(config, site, root);
		const rules = findings.map((finding) => `${finding.page} ${finding.rule}`);
		const home = results.find((result) => result.page === '/');
		assert.ok(home.fcp > 0 && home.lcp > 0, `paint metrics are measured: ${JSON.stringify(home)}`);
		assert.equal(home.requests, 1, 'the plain page makes one request');
		assert.ok(!rules.some((rule) => rule.startsWith('/ ')), `the plain page passes: ${rules}`);
		assert.ok(rules.includes('/shift cls'), `a late shift is reported: ${rules}`);
		assert.ok(rules.includes('/block tbt'), `a blocked main thread is reported: ${rules}`);
		assert.ok(rules.includes('/third third-party'), `third-party requests are reported: ${rules}`);
		assert.equal(
			results.find((result) => result.page === '/third').blocked.length,
			5,
			'third-party requests never leave the machine'
		);
	} finally {
		fs.rmSync(root, { recursive: true, force: true });
	}
	console.log('site-seo browser budget: OK');
}

main().catch((error) => {
	console.error(error);
	process.exit(1);
});
