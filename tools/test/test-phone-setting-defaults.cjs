// tools/test/test-phone-setting-defaults.cjs

/**
 * ==============================================================================
 * MODULE: Phone Setting Defaults Single Source
 * DESCRIPTION:
 * The default of every phone setting lives once, in the touch-keyboard module's
 * settings/pages.json: iOS reads it there, and Android compiles it as
 * Shared.Defaults (the Android tools' make-data.cjs). This gate
 * refuses a second copy in the Android sources:
 *   1. a default typed in Java that disagrees with pages.json, always;
 *   2. more copies in a file than the baseline allows, a literal
 *      (`getBoolean("caps", true)`) or a hand constant (`getInt("space", SPACE)`);
 *   3. a new setting read with two different defaults (« captures » is read as
 *      true on one screen and false on another).
 *
 * WHY A RATCHET AND NOT A BAN:
 * The 50 copies of 2026-12-27 live in files the keyboard sessions edit every
 * day; each migrates to Shared.Defaults in its own commit. A lower count must be
 * written back (`--shrink`) so no headroom is left for a later copy.
 *
 * ROOT CAUSE GUARDED:
 * Android typed each default again at every read, so the two phones could
 * drift with every gate green: nothing compared the Java literal with the file
 * the iOS keyboard reads.
 *
 * USAGE:
 *   npm run test:phone-setting-defaults              check
 *   npm run test:phone-setting-defaults -- --shrink  lower the baseline to today's copies
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const { REPO_ROOT, rel } = require('../lib/repo-paths.cjs');
const { ANDROID_SOURCES, readsIn, scan } = require('../lib/phone-setting-defaults.cjs');

const BASELINE = path.join(
	REPO_ROOT,
	rel('tools.lint'),
	'baselines',
	'phone-setting-default-copies.json'
);

/** The detector must find what it guards against, or a green run proves nothing. */
function selfCheck() {
	const defaults = new Map([
		['caps', true],
		['space', 4]
	]);
	const found = readsIn(
		[
			'a = p.getBoolean("caps", false);',
			'b = p.getInt("space", KeyboardView.SPACE);',
			'c = p.getBoolean("caps", Shared.Defaults.CAPS);',
			'd = p.getBoolean("other", true);',
			'e = p.getBoolean("caps", true);'
		].join('\n'),
		'Fixture.java',
		defaults
	);
	assert.deepEqual(
		found.mismatches.map(({ id, line }) => [id, line]),
		[['caps', 1]],
		'a literal that disagrees with the source is a mismatch'
	);
	assert.deepEqual(
		found.constant.map(({ id }) => id),
		['space'],
		'a hand constant is a copy, the generated one is not'
	);
	assert.deepEqual(found.values, [
		['caps', 'false'],
		['other', 'true'],
		['caps', 'true']
	]);
	assert.deepEqual(
		found.literal.map(({ line }) => line),
		[1, 5],
		'a literal that agrees is a copy all the same'
	);
}

/** Copies per file, by its path below the Android sources: literals and hand constants together. */
function copiesPerFile(result) {
	const counts = {};
	for (const { file } of [...result.literal_reads, ...result.constant_reads]) {
		const below = path.posix.relative(ANDROID_SOURCES, file);
		counts[below] = (counts[below] ?? 0) + 1;
	}
	return counts;
}

function readBaseline() {
	return JSON.parse(fs.readFileSync(BASELINE, 'utf8'));
}

function writeBaseline(baseline) {
	fs.writeFileSync(BASELINE, `${JSON.stringify(baseline, null, '\t')}\n`); // host-bound: --shrink, on request
}

/** Every complaint about today's tree; empty when the gate passes. */
function problems(result, baseline) {
	const found = result.mismatches.map(
		({ file, line, id, literal, source }) =>
			`${file}:${line}: ${id} defaults to ${literal} in Java and ${JSON.stringify(source)} in pages.json`
	);
	const counts = copiesPerFile(result);
	for (const [file, count] of Object.entries(counts)) {
		const allowed = baseline.files[file] ?? 0;
		if (count > allowed)
			found.push(
				`${file}: ${count} default(s) typed again, baseline allows ${allowed}; read Shared.Defaults instead`
			);
	}
	for (const [file, allowed] of Object.entries(baseline.files))
		if ((counts[file] ?? 0) < allowed)
			found.push(
				`${file}: ${counts[file] ?? 0} copies, baseline still allows ${allowed}: run --shrink`
			);
	const conflicting = new Set(result.conflicting_ids.map(({ id }) => id));
	for (const { id, defaults } of result.conflicting_ids)
		if (!baseline.conflicting_ids.includes(id))
			found.push(
				`${id} is read with the defaults ${defaults.join(' and ')}: give it one, in pages.json`
			);
	for (const id of baseline.conflicting_ids)
		if (!conflicting.has(id)) found.push(`${id} has one default now: run --shrink`);
	return found;
}

function main(argv) {
	selfCheck();
	const result = scan(REPO_ROOT);
	const baseline = readBaseline();
	if (argv.includes('--shrink')) {
		const counts = copiesPerFile(result);
		const files = {};
		for (const file of Object.keys(baseline.files).sort()) {
			const count = Math.min(counts[file] ?? 0, baseline.files[file]);
			if (count > 0) files[file] = count;
		}
		const conflicting = new Set(result.conflicting_ids.map(({ id }) => id));
		writeBaseline({
			...baseline,
			files,
			conflicting_ids: baseline.conflicting_ids.filter((id) => conflicting.has(id))
		});
	}
	const found = problems(result, readBaseline());
	if (found.length > 0) {
		console.error(`phone setting defaults: ${found.length} problem(s)\n  ${found.join('\n  ')}`);
		process.exit(1);
	}
	console.log(
		`phone setting defaults: ${result.shared_defaults} in pages.json, ${result.literal_reads.length + result.constant_reads.length} Java copies left (baseline), 0 disagree`
	);
}

main(process.argv.slice(2));
