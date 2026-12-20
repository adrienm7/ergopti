// tools/test/test-metrics-collection-controls.cjs

/**
 * ==============================================================================
 * MODULE: Metrics Menu Carries No Collection Pause Or Session Reset
 * DESCRIPTION:
 * The Metrics menu once held a « Collecte des données » section with a pause row
 * and a session-reset row on all three drivers. The maintainer removed them on
 * 2026-12-20: pausing is the same as turning Métriques off, the private, secure
 * and system-authentication filters already exclude sensitive input, and
 * the typing trainer covers fresh typing measurements. This gate keeps them removed:
 *   - no menu declares the rows, their header, their tick state or their labels;
 *   - no generated command id names them;
 *   - no locale still carries their three labels;
 *   - no driver source wires or implements the pause or the session reset.
 * ==============================================================================
 */

'use strict';

const assert = require('assert');
const fs = require('fs');
const path = require('path');
const { COMMAND } = require('../lib/_generated/config_keys.cjs');
const repoPaths = require('../lib/repo-paths.cjs');
const { REPO_ROOT: ROOT, shared, MENU_SOURCE_REL } = require('../lib/paths.cjs');
const failures = [];

const REMOVED_IDS = ['metrics_suspend', 'metrics_reset_session'];
const REMOVED_STATE = 'metrics_suspended';
const REMOVED_KEYS = [
	'menu.metrics.header_collection',
	'menu.metrics.suspend_collection',
	'menu.metrics.reset_session'
];
// Every name the removed feature defined on one driver or another. A source
// that still spells one either wires a row that no longer exists or keeps the
// feature alive under the menu's back.
const REMOVED_SYMBOLS =
	/\b(?:suspend_collection|resume_collection|is_collection_suspended|collection_suspended|suspend_collection_context|resume_collection_context|reset_session|metrics_suspend|metrics_suspended|metrics_reset_session|METRICS_SUSPEND|METRICS_RESET_SESSION|KLCollection|KL_SuspendCollection|KL_ResumeCollection|KL_IsCollectionSuspended|KL_ResetSession|ToggleMetricsCollectionPause|ResetMetricsSession|collection_session_vectors)\b/;
// A driver test that asserts a removed export is nil names it to prove it gone.
const ABSENCE_ASSERTION = /\bassert_eq\([\w.]+,\s*nil\b/;
const SOURCE_EXTENSIONS = new Set([
	'.ahk',
	'.lua',
	'.js',
	'.cjs',
	'.mjs',
	'.json',
	'.toml',
	'.html'
]);

function check(label, body) {
	try {
		body();
	} catch (error) {
		failures.push(`${label}: ${error.message}`);
	}
}

// Yields every file below a directory, skipping dependency folders.
function* walk(directory) {
	for (const entry of fs.readdirSync(directory, { withFileTypes: true })) {
		if (entry.name === 'node_modules' || entry.name === '.git') continue;
		const full = path.join(directory, entry.name);
		if (entry.isDirectory()) yield* walk(full);
		else if (entry.isFile()) yield full;
	}
}

// Visits every row of the manifest, nested groups and choices included.
function* rows(node) {
	if (Array.isArray(node)) {
		for (const item of node) yield* rows(item);
	} else if (node && typeof node === 'object') {
		yield node;
		for (const value of Object.values(node)) if (typeof value === 'object') yield* rows(value);
	}
}

// 1. No menu declares the rows, their header, their tick or their labels.
check('menu manifest', () => {
	const manifest = JSON.parse(
		fs.readFileSync(shared(path.dirname(MENU_SOURCE_REL), 'menu_manifest.json'), 'utf8')
	);
	for (const row of rows(manifest)) {
		assert(!REMOVED_IDS.includes(row.id), `a menu still declares the row ${row.id}`);
		assert(!REMOVED_KEYS.includes(row.i18n), `a menu still labels a row with ${row.i18n}`);
		const ticks = Array.isArray(row.checked_when) ? row.checked_when : [];
		assert(!ticks.includes(REMOVED_STATE), `a menu row still ticks from ${REMOVED_STATE}`);
	}
	const toml = fs.readFileSync(shared(MENU_SOURCE_REL), 'utf8');
	for (const key of [...REMOVED_IDS, ...REMOVED_KEYS])
		assert(!toml.includes(`"${key}"`), `menu.toml still names "${key}"`);
});

// 2. No generated command id names them.
check('generated command ids', () => {
	assert(!('METRICS_SUSPEND' in COMMAND), 'COMMAND.METRICS_SUSPEND is still generated');
	assert(!('METRICS_RESET_SESSION' in COMMAND), 'COMMAND.METRICS_RESET_SESSION is still generated');
	for (const id of REMOVED_IDS)
		assert(!Object.values(COMMAND).includes(id), `a generated command id is still "${id}"`);
});

// 3. No locale, source or mounted copy, carries the three labels.
check('locales', () => {
	const directories = [
		repoPaths.abs('packages', 'services/i18n/locales'),
		shared('core/i18n/data/locales')
	];
	let read = 0;
	for (const directory of directories) {
		for (const name of fs.readdirSync(directory).filter((file) => file.endsWith('.json'))) {
			const table = JSON.parse(fs.readFileSync(path.join(directory, name), 'utf8'));
			read++;
			for (const key of REMOVED_KEYS)
				assert(!(key in table), `${path.relative(ROOT, directory)}/${name} still has ${key}`);
		}
	}
	assert(read >= 42, `the 21 locales must be read in both copies, read ${read}`);
});

// 4. No driver source wires or implements the pause or the session reset.
check('driver sources', () => {
	const offenders = [];
	for (const anchor of ['windows', 'macos', 'linux', 'shared']) {
		for (const file of walk(repoPaths.abs(`ergoptia.${anchor}`))) {
			if (!SOURCE_EXTENSIONS.has(path.extname(file))) continue;
			const lines = fs.readFileSync(file, 'utf8').split('\n');
			lines.forEach((line, index) => {
				if (REMOVED_SYMBOLS.test(line) && !ABSENCE_ASSERTION.test(line))
					offenders.push(`${path.relative(ROOT, file)}:${index + 1}`);
			});
		}
	}
	assert.deepStrictEqual(offenders, [], 'the removed pause or reset is still named');
});

if (failures.length > 0) {
	console.error(`test-metrics-collection-controls: ${failures.length} failure(s)`);
	for (const failure of failures) console.error(`  - ${failure}`);
	process.exit(1);
}
console.log('test-metrics-collection-controls: ok');
