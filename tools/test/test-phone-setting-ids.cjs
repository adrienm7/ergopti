// tools/test/test-phone-setting-ids.cjs

/**
 * ==============================================================================
 * MODULE: Phone Setting Ids Are Declared Once
 * DESCRIPTION:
 * Every setting a phone stores is declared in the shared catalogue
 * (touch-keyboard settings/pages.json: its id, its default, its range, and
 * `platforms` when only some systems have it), so the other phone and the
 * parity table see it. This gate refuses a new one that is not:
 *   android  a key Java reads or writes (`getBoolean("x", …)`, `putInt("x", …)`)
 *   ios      a row with its own default in the iOS settings.toml
 * State a phone keeps for itself (a counter, a last position) says so on its
 * line: `local-state: <reason>`. The ids of 2026-12-27 are a baseline that
 * may only shrink.
 *
 * ROOT CAUSE GUARDED:
 * A setting added to one phone's code had no line anywhere shared, so the
 * other phone, the computers and the parity table never learned it existed;
 * « captures » even got two defaults on one phone.
 *
 * USAGE: npm run test:phone-setting-ids [-- --init | --shrink]
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const repoPaths = require('../lib/repo-paths.cjs');
const { gitPaths } = require('../lib/host/git-paths.cjs');

const ROOT = repoPaths.REPO_ROOT;
const PAGES = repoPaths.abs(
	'packages',
	'features',
	'touch-keyboard',
	'catalog',
	'common',
	'settings',
	'pages.json'
);
const IOS_SETTINGS = repoPaths.abs('ergoptia.ios', 'data', 'settings.toml');
const ANDROID_SOURCES = path.posix.join(repoPaths.rel('ergoptia.android'), 'src');
const BASELINE = path.join(
	ROOT,
	repoPaths.rel('tools.lint'),
	'baselines',
	'phone-setting-id-baseline.json'
);
const ANDROID_KEY =
	/\.(?:get|put)(?:Boolean|Int|String|Float|Long|StringSet)\(\s*"([A-Za-z_][A-Za-z0-9_]*)"/g;
const IOS_OWN_ROW = /\{\s*id\s*=\s*"([^"]+)"[^}\n]*\bdefault\s*=/g;
const LOCAL_STATE = /local-state:\s*\S/;

const SYSTEMS = ['android', 'ios'];

/**
 * The ids the shared pages declare for each phone, rows and what is stored without one. A row counts for both: the phone
 * that lacks it says so. What is stored for one phone alone may be another thing on the other (« last »).
 */
function declaredIds({ pages, stored }) {
	const rows = Object.values(pages).flatMap((sections) =>
		sections.flatMap(({ rows: list }) => list)
	);
	return Object.fromEntries(
		SYSTEMS.map((system) => {
			const kept = stored.filter(({ platforms }) => !platforms || platforms.includes(system));
			return [system, new Set([...rows, ...kept].map((row) => row.id).filter(Boolean))];
		})
	);
}

/** The keys one source stores, minus those its line says are local state. */
function keysIn(text, pattern) {
	const keys = [];
	for (const match of text.matchAll(pattern)) {
		const start = text.lastIndexOf('\n', match.index) + 1;
		const end = text.indexOf('\n', match.index);
		if (!LOCAL_STATE.test(text.slice(start, end < 0 ? text.length : end))) keys.push(match[1]);
	}
	return keys;
}

/** The ids each phone stores that the shared pages do not declare. */
function undeclared(declared, androidTexts, iosText) {
	const android = new Set(androidTexts.flatMap((text) => keysIn(text, ANDROID_KEY)));
	const ios = new Set(keysIn(iosText, IOS_OWN_ROW));
	const missing = (ids, system) => [...ids].filter((id) => !declared[system].has(id)).sort();
	return { android: missing(android, 'android'), ios: missing(ios, 'ios') };
}

function selfTest() {
	const declared = declaredIds({
		pages: { typing: [{ rows: [{ id: 'caps' }] }] },
		stored: [{ id: 'theme' }, { id: 'last', platforms: ['android'] }]
	});
	assert.deepEqual(
		undeclared(
			declared,
			[
				'p.getBoolean("caps", Shared.Defaults.CAPS); e.putInt("fresh", 3);',
				'p.getInt("uses", 0); // local-state: how often the page opened',
				'p.getString("last", "a"); p.getString("theme", "b");'
			],
			'rows = [ { id = "caps" }, { id = "own", type = "switch", default = true },\n{ id = "last", default = "hide" } ]'
		),
		{ android: ['fresh'], ios: ['last', 'own'] }
	);
}

function main(argv) {
	selfTest();
	const androidTexts = gitPaths(ROOT, ['ls-files', '-z', '--', `${ANDROID_SOURCES}/*.java`]).map(
		(rel) => fs.readFileSync(path.join(ROOT, rel), 'utf8')
	);
	const current = undeclared(
		declaredIds(JSON.parse(fs.readFileSync(PAGES, 'utf8'))),
		androidTexts,
		fs.readFileSync(IOS_SETTINGS, 'utf8')
	);
	const write = (ids) =>
		fs.writeFileSync(
			BASELINE,
			`${JSON.stringify(
				{
					_comment:
						'Setting ids a phone stores that the shared touch-keyboard pages do not declare (2026-12-27). It may only shrink: declare the id in pages.json (with platforms when only some systems have it) or mark local state on its line, then npm run test:phone-setting-ids -- --shrink.',
					...ids
				},
				null,
				'\t'
			)}\n`
		); // host-bound: --init and --shrink rewrite the committed baseline, on request
	if (argv.includes('--init')) {
		if (fs.existsSync(BASELINE)) throw new Error('the baseline exists; use --shrink');
		return write(current);
	}
	const baseline = JSON.parse(fs.readFileSync(BASELINE, 'utf8'));
	const problems = [];
	for (const system of SYSTEMS) {
		for (const id of current[system])
			if (!baseline[system].includes(id))
				problems.push(
					`${system} stores « ${id} », which pages.json does not declare: declare it there, or mark it local-state`
				);
		for (const id of baseline[system])
			if (!current[system].includes(id))
				problems.push(`${system}: « ${id} » is declared now: run --shrink`);
	}
	if (argv.includes('--shrink'))
		write({
			android: baseline.android.filter((id) => current.android.includes(id)),
			ios: baseline.ios.filter((id) => current.ios.includes(id))
		});
	const left = problems.filter(
		(line) => !(argv.includes('--shrink') && line.endsWith('run --shrink'))
	);
	if (left.length > 0) {
		console.error(`phone setting ids: ${left.length} problem(s)\n  ${left.join('\n  ')}`);
		process.exit(1);
	}
	console.log(
		`phone setting ids: ok (${current.android.length} Android and ${current.ios.length} iOS ids left in the baseline)`
	);
}

main(process.argv.slice(2));
