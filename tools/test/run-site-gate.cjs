// tools/test/run-site-gate.cjs

/**
 * ==============================================================================
 * MODULE: Site Gate
 * DESCRIPTION:
 * Builds the production site from this checkout and runs on it what CI runs on
 * the received site: the search engine rules, the walk of the smoke routes, the
 * visual geometry of every language the site list has and the reading checks of the
 * accessibility scan. Eight of eleven dev runs were red on one of them, and no local
 * gate built the site.
 *
 * FEATURES & RATIONALE:
 * 1. The checks are CI's own, called with CI's arguments; nothing is judged here.
 * 2. A browser this host lacks is named as left to CI (WebKit, mostly). Chromium
 *    is the gate's own prerequisite, so it is never skipped here.
 * 3. The axe rules, HTML_CodeSniffer and the behavior tests of the site stay in CI:
 *    no dev run was red on them, and they take as long as everything here.
 * 4. The browser checks run a few at once, each printed whole when it ends.
 * 5. The reading checks run in the « wide » fonts, those of a hosted runner: on a host
 *    with Inter, a label that wraps in CI stays on one line and hides its defect.
 * 6. The built site goes to a private folder: a preview or another gate that
 *    reads build/ never meets a half-written one.
 *
 * USAGE: npm run test:site
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { execFileSync, spawn, spawnSync } = require('node:child_process');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { abs, REPO_ROOT: root } = require('#paths');
const playwright = require('playwright');
const { siteLot, siteLots } = require('../dev/site/site-context.cjs');
const { SITE_BROWSERS } = require('../ci/release/site-artifact.cjs');
const { hostJobs, runPool } = require('./lib/job-slots.cjs');
const { chromiumExecutable } = require('./lib/chromium-executable.cjs');
const { withMeasuredFonts } = require('./lib/measured-fonts.cjs');
const { SCAN_LOCALES } = require('./browser/site-accessibility.playwright.cjs');
const { runBrowsers } = require('./browser/site-artifact-smoke.playwright.cjs');

// The stable site: the geometry list is written from it, and CI measures it too.
const TARGET = 'main';
const BROWSER = path.join(__dirname, 'browser');
const SCAN = path.join(BROWSER, 'site-accessibility.playwright.cjs');
// The gate calls itself with it, so that the smoke routes are a child like the others.
const SMOKE_FLAG = '--smoke';
const LIST_PREFIX = 'site-';
// A key of the font sets of measured-fonts.cjs.
const RUNNER_FONTS = 'wide';

/** The languages the list of the visual geometry was written in. */
function geometryLanguages() {
	const { renderings } = require('./browser/visual-geometry-left.json');
	const languages = Object.keys(renderings)
		.filter((list) => list.startsWith(LIST_PREFIX))
		.map((list) => list.slice(LIST_PREFIX.length));
	assert.ok(languages.length > 0, 'the visual geometry has no list of the site');
	return languages;
}

/**
 * Runs one step and stops at its failure.
 * @param {string} name What the step does.
 * @param {string} command Executable.
 * @param {string[]} args Arguments.
 * @param {object} [env] Extra environment.
 */
function step(name, command, args, env = {}) {
	const started = Date.now();
	console.log(`site: ${name}...`);
	const result = spawnSync(command, args, {
		cwd: root,
		env: { ...process.env, ...env },
		stdio: 'inherit',
		windowsHide: true,
		shell: command.startsWith('npm ')
	});
	if (result.error) throw result.error;
	assert.equal(result.status, 0, `site: ${name} failed (${result.signal || result.status})`);
	console.log(`site: ${name} passed in ${((Date.now() - started) / 1000).toFixed(0)} s`);
}

/**
 * Runs one browser check and prints what it said once it ends.
 * @param {string} name What it checks.
 * @param {string[]} args Script and arguments.
 * @param {NodeJS.ProcessEnv} [env] Its environment.
 * @returns {Promise<string|null>} Its name when it failed.
 */
function check(name, args, env = process.env) {
	const started = Date.now();
	return new Promise((resolve, reject) => {
		const child = spawn(process.execPath, args, {
			cwd: root,
			env: { ...env, CHROMIUM_EXECUTABLE: chromiumExecutable(playwright.chromium) },
			stdio: ['ignore', 'pipe', 'pipe'],
			windowsHide: true
		});
		const said = [];
		for (const stream of [child.stdout, child.stderr]) stream.on('data', (part) => said.push(part));
		child.on('error', reject);
		child.on('close', (status, signal) => {
			process.stdout.write(Buffer.concat(said));
			const seconds = ((Date.now() - started) / 1000).toFixed(0);
			const verdict = status === 0 ? 'passed' : `failed (${signal || status})`;
			console.log(`site: ${name} ${verdict} in ${seconds} s`);
			resolve(status === 0 ? null : name);
		});
	});
}

/**
 * Walks the smoke routes in each browser this host has.
 * @param {string} site The built site.
 * @param {string} basePath Its address prefix.
 */
async function smoke(site, basePath) {
	const paths = {
		chromium: chromiumExecutable(playwright.chromium),
		webkit: playwright.webkit.executablePath()
	};
	const here = SITE_BROWSERS.filter((name) => paths[name] && fs.existsSync(paths[name]));
	const left = SITE_BROWSERS.filter((name) => !here.includes(name));
	assert.ok(here.length > 0, 'no browser to walk the smoke routes with');
	const engines = Object.fromEntries(
		here.map((name) => [
			name,
			{ launch: (options) => playwright[name].launch({ ...options, executablePath: paths[name] }) }
		])
	);
	await runBrowsers(site, basePath, engines, here);
	console.log(
		`site: walked in ${here.join(' and ')}` +
			(left.length ? `; ${left.join(' and ')} run in CI only, this host lacks them` : '')
	);
}

/** The browser checks of a built site, with their seconds on a four-core host. */
function browserChecks(site, basePath) {
	const units = [
		{ name: 'the smoke routes', seconds: 120, args: [__filename, SMOKE_FLAG, site, basePath] },
		...Object.keys(SCAN_LOCALES).map((locale) => ({
			name: `the reading checks (${locale})`,
			seconds: 250,
			fonts: RUNNER_FONTS,
			args: [SCAN, site, basePath, '--reading-only', `--locale=${locale}`]
		})),
		...geometryLanguages().map((language) => ({
			name: `the visual geometry (${language})`,
			seconds: 200,
			args: [
				path.join(BROWSER, 'visual-geometry.playwright.cjs'),
				'site',
				site,
				basePath,
				`--language=${language}`
			]
		}))
	];
	return units.map(({ name, seconds, args, fonts }) => ({
		seconds,
		run: () =>
			fonts ? withMeasuredFonts((env) => check(name, args, env), fonts) : check(name, args)
	}));
}

async function main() {
	const { base_path: basePath, target } = siteLots()[siteLot(TARGET)];
	const head = execFileSync('git', ['rev-parse', 'HEAD'], { cwd: root, encoding: 'utf8' }).trim();
	const folder = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-site-gate-'));
	const site = path.join(folder, 'site');
	try {
		// Through npm, whose prebuild script assembles the public files.
		step('the production build', 'npm run build', [], {
			ERGOPTI_SITE_TARGET: target,
			BASE_PATH: basePath,
			ERGOPTI_SITE_SOURCE_SHA: head,
			// Nothing here reads a compressed copy, and they are most of the build's time.
			ERGOPTI_SITE_PRECOMPRESS: 'off'
		});
		fs.cpSync(path.join(root, 'build'), site, { recursive: true });
		step('the search engine rules', process.execPath, [
			path.join(abs('tools.build'), 'site/build-site-seo.cjs'),
			'--check',
			site
		]);
		// Each check starts a browser of several processes: one for two cores.
		const jobs = Math.max(1, Math.floor(hostJobs() / 2));
		const failed = (await runPool(browserChecks(site, basePath), jobs)).filter(Boolean);
		assert.deepEqual(failed, [], 'site: these browser checks failed');
	} finally {
		fs.rmSync(folder, { recursive: true, force: true });
	}
}

if (require.main === module) {
	const [flag, site, basePath] = process.argv.slice(2);
	(flag === SMOKE_FLAG ? smoke(site, basePath) : main()).catch((error) => {
		console.error(error);
		process.exitCode = 1;
	});
}
