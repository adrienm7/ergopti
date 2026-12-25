// tools/test/tools-codegen/h-l/inject-locales.test.cjs

/**
 * ==============================================================================
 * MODULE: Locale Injection Behaviour Tests
 * DESCRIPTION:
 * Runs the one-off injector over fixture catalogues. It names an absolute
 * Windows folder, which other systems read as a relative one, so it is run from
 * a disposable directory holding that folder.
 * ==============================================================================
 */

'use strict';

const { expand: repoPath } = require('#paths');
const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const { REPO, repoPaths, withTree, runScript, read } = require('../helpers/script-tree.cjs');

const SCRIPT = `${repoPath('{tools}')}/locale/inject-locales.cjs`;
// The folder the script hard-codes, joined as it joins it.
const DIR = ['d:', 'Documents', 'GitHub', 'ergopti', 'static', 'locales'].join('/');
const SHIPPED = path.join(REPO, repoPaths.rel('ergoptia.shared'), 'core/i18n/data/locales');
const LOCALES = fs
	.readdirSync(SHIPPED)
	.filter((name) => name.endsWith('.json'))
	.map((name) => name.slice(0, -5))
	.sort();
const KEYS = [
	'karabiner.lifecycle.unavailable',
	'karabiner.onboarding.error.manifest_unconfigured',
	'karabiner.onboarding.error.mount_failed',
	'karabiner.onboarding.install_body_suffix',
	'karabiner.onboarding.missing.daemon_not_running',
	'karabiner.onboarding.missing.grabber_absent',
	'karabiner.onboarding.missing.ke_not_installed',
	'karabiner.onboarding.missing.sysext_not_activated'
];
// On Windows the path is a real folder of drive D: this run would rewrite it.
const options = { skip: process.platform === 'win32' && 'the script names a real D: folder' };

/** Runs the injector over one fixture catalogue per shipped locale, plus extras. */
function inject(extraFiles, body) {
	const existing = { 'zzz.last': 'kept', [KEYS[0]]: 'old', 'aaa.first': '{n} ⭐' };
	const files = {};
	for (const locale of LOCALES) files[`${DIR}/${locale}.json`] = JSON.stringify(existing);
	Object.assign(files, extraFiles);
	withTree({ copy: [SCRIPT], files }, (root) => body(root, runScript(root, SCRIPT), existing));
}

test('each locale gains its eight texts, keeps the rest and is written sorted', options, () => {
	inject({}, (root, run, existing) => {
		assert.equal(run.status, 0, run.stderr);
		assert.equal(LOCALES.length, 21);
		for (const locale of LOCALES) {
			const raw = read(root, `${DIR}/${locale}.json`);
			const catalogue = JSON.parse(raw);
			assert.equal(raw, JSON.stringify(catalogue, null, '\t') + '\n', `${locale} layout`);
			assert.deepEqual(Object.keys(catalogue), ['aaa.first', ...KEYS, 'zzz.last'], locale);
			assert.equal(catalogue['zzz.last'], existing['zzz.last']);
			assert.equal(catalogue['aaa.first'], existing['aaa.first']);
			assert.notEqual(catalogue[KEYS[0]], 'old', `${locale} replaces an existing text`);
			assert.ok(
				run.stdout.includes(`OK    ${locale}.json — 8 key(s) injected, 10 total key(s)\n`),
				run.stdout
			);
		}
		assert.ok(run.stdout.endsWith('\nDone.\n'));
	});
});

test('every language keeps the placeholders, bullets and names of its texts', options, () => {
	inject({}, (root) => {
		const seen = new Map();
		for (const locale of LOCALES) {
			const catalogue = JSON.parse(read(root, `${DIR}/${locale}.json`));
			assert.match(catalogue['karabiner.lifecycle.unavailable'], /Karabiner-Elements/);
			assert.match(catalogue['karabiner.onboarding.error.manifest_unconfigured'], /TODO/);
			assert.match(catalogue['karabiner.onboarding.error.mount_failed'], /\{error\}/);
			assert.match(
				catalogue['karabiner.onboarding.install_body_suffix'],
				/^\n\n\S.*pqrs-org\/Karabiner-Elements/s
			);
			for (const key of KEYS.slice(4)) assert.match(catalogue[key], /^• \S/, `${locale} ${key}`);
			assert.match(catalogue[KEYS[5]], /karabiner_grabber/);
			assert.match(catalogue[KEYS[6]], /Karabiner-Elements/);
			assert.match(catalogue[KEYS[7]], /DriverKit/);
			// No language receives another language's text.
			for (const key of KEYS) {
				const text = `${key}\u0000${catalogue[key]}`;
				assert.ok(!seen.has(text), `${locale} repeats ${seen.get(text)} for ${key}`);
				seen.set(text, locale);
			}
		}
	});
});

test('the injected texts are the shipped translations', options, () => {
	// The French catalogue has since been made impersonal (« vérifiez »), and the
	// mount failure text has left the catalogues.
	const reworded = new Set([`fr:${KEYS[0]}`]);
	inject({}, (root) => {
		let compared = 0;
		for (const locale of LOCALES) {
			const injected = JSON.parse(read(root, `${DIR}/${locale}.json`));
			const shipped = JSON.parse(fs.readFileSync(path.join(SHIPPED, `${locale}.json`), 'utf8'));
			for (const key of KEYS) {
				if (!(key in shipped) || reworded.has(`${locale}:${key}`)) continue;
				assert.equal(injected[key], shipped[key], `${locale} ${key}`);
				compared++;
			}
		}
		assert.ok(compared >= 100, `${compared} texts compared`);
	});
});

test('a locale without texts is skipped and left alone, other files ignored', options, () => {
	const unknown = '{"b":1,"a":2}';
	inject({ [`${DIR}/xx.json`]: unknown, [`${DIR}/notes.txt`]: 'not json' }, (root, run) => {
		assert.equal(run.status, 0, run.stderr);
		assert.equal(read(root, `${DIR}/xx.json`), unknown);
		assert.equal(read(root, `${DIR}/notes.txt`), 'not json');
		assert.ok(run.stdout.includes('SKIP  xx.json — no translations defined for locale "xx"\n'));
		assert.ok(!run.stdout.includes('notes.txt'));
	});
});
