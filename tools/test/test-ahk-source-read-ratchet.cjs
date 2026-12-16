// tools/test/test-ahk-source-read-ratchet.cjs

/**
 * ==============================================================================
 * MODULE: AHK Source-Read Ratchet
 * DESCRIPTION:
 * Freezes how many times the Windows tests read driver source instead of
 * driving the driver. A source read asserts what the code says, not what it
 * does: it breaks on a behaviour-preserving rename and stays green when the
 * bug sits in the very string it pins (false-green-tests, pattern 6). The
 * debt is converted to behaviour tests over time; this count may only shrink.
 *
 * FEATURES & RATIONALE:
 * 1. Counts calls to the framework's source helpers (_DriverFuncBody,
 *    _DriverFuncBodyOrEmpty, _DriverSourceConcat, _DriverSourceNoComments,
 *    _DriverDirConcat, _DriverDirsConcat, _DriverFileSource) over
 *    windows/tests/**\/*.ahk, outside full-line comments. test_framework.ahk
 *    defines them and is not counted.
 * 2. Counts tests/meta files that name A_IsSuspended, with and without their
 *    comments: a pause guard asserted by reading source rather than by
 *    pausing the runner.
 * 3. Fails when a count rises above source-read-baseline.json and when it
 *    falls below it, so the conversion that lowers a count also lowers the
 *    baseline in the same commit. `--update-baseline` writes the measured
 *    counts and refuses to raise any of them.
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const path = require('node:path');

const repoPaths = require('../lib/repo-paths.cjs');

// The Windows driver's anchor, found by its role so its product name stays out.
const WINDOWS_DRIVER_ID = Object.keys(repoPaths.manifest.anchors).find((id) =>
	id.endsWith('.windows')
);
const TESTS_DIR = repoPaths.abs(WINDOWS_DRIVER_ID, 'tests');
const BASELINE = path.join(__dirname, 'source-read-baseline.json');
const FRAMEWORK = path.join(TESTS_DIR, 'test_framework.ahk');
const HELPER_CALL =
	/(?<![A-Za-z0-9_])_Driver(?:FuncBodyOrEmpty|FuncBody|SourceConcat|SourceNoComments|DirsConcat|DirConcat|FileSource)\(/g;
const FULL_LINE_COMMENT = /^\s*;/;

function ahkFiles(directory) {
	const files = [];
	for (const entry of fs.readdirSync(directory, { withFileTypes: true })) {
		const full = path.join(directory, entry.name);
		if (entry.isDirectory()) files.push(...ahkFiles(full));
		else if (entry.isFile() && entry.name.toLowerCase().endsWith('.ahk')) files.push(full);
	}
	return files;
}

function codeLines(text) {
	return text.split(/\r?\n/).filter((line) => !FULL_LINE_COMMENT.test(line));
}

function measure(testsDir) {
	let sourceReads = 0;
	let sourceReadFiles = 0;
	let suspendedMetaFiles = 0;
	let suspendedMetaFilesInCode = 0;
	const metaDir = path.join(testsDir, 'meta') + path.sep;
	for (const file of ahkFiles(testsDir)) {
		if (path.resolve(file) === path.resolve(path.join(testsDir, path.basename(FRAMEWORK))))
			continue;
		const text = fs.readFileSync(file, 'utf8');
		const code = codeLines(text).join('\n');
		const reads = (code.match(HELPER_CALL) || []).length;
		sourceReads += reads;
		if (reads > 0) sourceReadFiles += 1;
		if (file.startsWith(metaDir) && text.includes('A_IsSuspended')) {
			suspendedMetaFiles += 1;
			if (code.includes('A_IsSuspended')) suspendedMetaFilesInCode += 1;
		}
	}
	return {
		source_reads: sourceReads,
		source_read_files: sourceReadFiles,
		suspended_meta_files: suspendedMetaFiles,
		suspended_meta_files_in_code: suspendedMetaFilesInCode
	};
}

function compare(measured, baseline) {
	const failures = [];
	for (const key of Object.keys(measured)) {
		if (!Number.isSafeInteger(baseline[key]))
			failures.push(`${key}: the baseline has no integer for this count`);
		else if (measured[key] > baseline[key])
			failures.push(
				`${key}: ${measured[key]} > baseline ${baseline[key]}; drive the code under test instead of reading its source`
			);
		else if (measured[key] < baseline[key])
			failures.push(
				`${key}: ${measured[key]} < baseline ${baseline[key]}; lower the baseline with --update-baseline`
			);
	}
	return failures;
}

function selfCheck() {
	const failures = compare({ source_reads: 3 }, { source_reads: 2 });
	if (failures.length !== 1) throw new Error('self-check: a rise above the baseline must fail');
	if (compare({ source_reads: 1 }, { source_reads: 2 }).length !== 1)
		throw new Error('self-check: a stale baseline must fail');
	const sample =
		'; _DriverFuncBody("X")\nB := _DriverFuncBody("X") . _DriverSourceConcat()\nY := My_DriverFuncBody("Z")';
	const count = (codeLines(sample).join('\n').match(HELPER_CALL) || []).length;
	if (count !== 2)
		throw new Error(`self-check: expected 2 helper calls outside comments, got ${count}`);
}

function main() {
	selfCheck();
	const measured = measure(TESTS_DIR);
	const baseline = JSON.parse(fs.readFileSync(BASELINE, 'utf8'));
	if (process.argv.includes('--update-baseline')) {
		const raised = Object.keys(measured).filter(
			(key) => Number.isSafeInteger(baseline[key]) && measured[key] > baseline[key]
		);
		if (raised.length > 0) {
			console.error(`Refusing to raise the source-read baseline: ${raised.join(', ')}`);
			process.exit(1);
		}
		fs.writeFileSync(BASELINE, JSON.stringify(measured, null, '\t') + '\n');
		console.log(`Source-read baseline written: ${JSON.stringify(measured)}`);
		return;
	}
	const failures = compare(measured, baseline);
	if (failures.length > 0) {
		for (const failure of failures) console.error(`FAIL ${failure}`);
		process.exit(1);
	}
	console.log(`AHK source-read ratchet OK: ${JSON.stringify(measured)}`);
}

main();
