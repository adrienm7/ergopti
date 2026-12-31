// tools/lib/quality/literal-ratchet.cjs

/**
 * ==============================================================================
 * MODULE: Literal Ratchet Engine
 * DESCRIPTION:
 * The shared engine of the repository-path and product-name ratchets
 * (tools/test/test-repo-path-literals.cjs, test-product-name-literals.cjs):
 * scans every tracked text file outside the exempt globs with a per-file
 * counter, compares the counts with a committed per-file, per-kind baseline,
 * and fails when a count rises or when a fall was not written back.
 *
 * FEATURES & RATIONALE:
 * 1. Only shrinks: a file may only go down and a new file starts at zero, so a
 *    literal added anywhere fails the gate (the identifier-literal-baseline
 *    mechanism of test-repo-url-single-source.cjs).
 * 2. Exact baseline: a fall must be committed in the same commit (`--shrink`),
 *    so the baseline always states what is left to migrate.
 * 3. Pure check: `compare()` takes counts and a baseline, so each test's
 *    self-test runs the same comparison on planted literals.
 * 4. Change scope: verify-change names the changed files in the file that
 *    VERIFY_CHANGE_SCOPE points to (NUL-separated), and the check then counts
 *    and compares those files only. A file outside the change cannot rise or
 *    fall, so the scoped verdict equals the full one; CI never sets it.
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const path = require('node:path');
const { gitPaths } = require('../host/git-paths.cjs');
const repoPaths = require('../repo-paths.cjs');

/**
 * The baselines of every ratchet on this engine: each lists every file it
 * counts by path, so no ratchet may count another's keys as literals.
 */
const BASELINES = [
	repoPaths.rel('tools.lint', 'baselines/repo-path-literal-baseline.json'),
	repoPaths.rel('tools.lint', 'baselines/product-name-literal-baseline.json'),
	repoPaths.rel('tools.lint', 'baselines/css-quality-baseline.json'),
	repoPaths.rel('tools.lint', 'baselines/code-quality-baseline.json'),
	repoPaths.rel('tools.lint', 'baselines/adapter-only-folder-baseline.json'),
	repoPaths.rel('tools.lint', 'baselines/cross-language-duplicate-baseline.json'),
	repoPaths.rel('tools.lint', 'baselines/coverage-baseline.json')
];

/** Extensions never scanned: binary or opaque payloads. */
const BINARY_EXTENSIONS = new Set(
	(
		'.png .jpg .jpeg .gif .webp .ico .icns .bmp .tif .tiff .pdf .zip .gz .xz .7z .tar .exe .dll .so ' +
		'.dylib .bin .woff .woff2 .ttf .otf .eot .mp3 .mp4 .webm .wav .ogg .mov .sqlite .db .kbe .klc ' +
		'.lnk .pyc .jar .wasm .car .nib .dat .avif .psd .ai .sketch .heic'
	).split(' ')
);

/**
 * Converts a POSIX glob (**, *, ?) to an anchored regular expression.
 * @param {string} glob Repository-relative glob.
 * @returns {RegExp}
 */
function globToRegExp(glob) {
	let out = '';
	for (let i = 0; i < glob.length; i++) {
		const c = glob[i];
		if (c === '*' && glob[i + 1] === '*') {
			out += glob[i + 2] === '/' ? '(?:.*/)?' : '.*';
			i += glob[i + 2] === '/' ? 2 : 1;
		} else if (c === '*') out += '[^/]*';
		else if (c === '?') out += '[^/]';
		else out += c.replace(/[.+^${}()|[\]\\]/g, '\\$&');
	}
	return new RegExp(`^${out}$`);
}

/**
 * Lists the tracked text files to scan, minus the exempt globs and files.
 * @param {{exemptGlobs: string[], exemptFiles: string[]}} options Templates are expanded.
 * @returns {string[]} Repository-relative paths.
 */
function scannedFiles({ exemptGlobs, exemptFiles }, scope = null) {
	const globs = exemptGlobs.map((g) => globToRegExp(repoPaths.expand(g)));
	const files = new Set([...BASELINES, ...exemptFiles.map((f) => repoPaths.expand(f))]);
	const tracked = gitPaths(repoPaths.REPO_ROOT, ['ls-files', '-z']);
	return (scope ? tracked.filter((f) => scope.has(f)) : tracked)
		.filter((f) => !files.has(f))
		.filter((f) => !BINARY_EXTENSIONS.has(path.extname(f).toLowerCase()))
		.filter((f) => !globs.some((re) => re.test(f)))
		.sort();
}

/**
 * Reads the change scope verify-change wrote, or null for a full scan.
 * @returns {Set<string>|null} Changed repository-relative paths.
 */
function changeScope() {
	const file = process.env.VERIFY_CHANGE_SCOPE;
	if (!file) return null;
	const text = fs.readFileSync(file, 'utf8');
	if (!text.endsWith('\0')) throw new Error(`${file} is not a NUL-terminated path list`);
	return new Set(text.slice(0, -1).split('\0'));
}

/**
 * Restricts a baseline to the scoped files.
 * @param {Record<string, Record<string, number>>} baseline Full baseline.
 * @param {Set<string>|null} scope Changed paths, or null.
 * @returns {Record<string, Record<string, number>>} The comparable baseline.
 */
function scopeBaseline(baseline, scope) {
	if (!scope) return baseline;
	return Object.fromEntries(Object.entries(baseline).filter(([file]) => scope.has(file)));
}

/**
 * Reads a tracked file as text, or null when it is binary or missing.
 * @param {string} rel Repository-relative path.
 * @returns {string|null}
 */
function readText(rel) {
	const abs = path.join(repoPaths.REPO_ROOT, rel);
	let buffer;
	try {
		buffer = fs.readFileSync(abs);
	} catch (error) {
		if (error.code === 'ENOENT' || error.code === 'EISDIR') return null;
		throw error;
	}
	if (buffer.subarray(0, 8192).includes(0)) return null;
	return buffer.toString('utf8');
}

/**
 * Counts every scanned file.
 * @param {string[]} files Repository-relative paths.
 * @param {(rel: string, text: string) => Record<string, number>} count Per-file counter.
 * @returns {Record<string, Record<string, number>>} Files with at least one hit.
 */
function countAll(files, count) {
	const out = {};
	for (const rel of files) {
		const text = readText(rel);
		if (text === null) continue;
		const counts = count(rel, text);
		if (Object.keys(counts).length) out[rel] = counts;
	}
	return out;
}

/**
 * Compares counts with a baseline.
 * @param {Record<string, Record<string, number>>} current
 * @param {Record<string, Record<string, number>>} baseline
 * @returns {{rises: string[], falls: string[]}} Human-readable lines.
 */
function compare(current, baseline) {
	const rises = [];
	const falls = [];
	for (const file of new Set([...Object.keys(current), ...Object.keys(baseline)])) {
		const cur = current[file] || {};
		const base = baseline[file] || {};
		for (const kind of new Set([...Object.keys(cur), ...Object.keys(base)])) {
			const c = cur[kind] || 0;
			const b = base[kind] || 0;
			if (c > b) rises.push(`${file}: ${kind} ${b} -> ${c}`);
			else if (c < b) falls.push(`${file}: ${kind} ${b} -> ${c}`);
		}
	}
	return { rises: rises.sort(), falls: falls.sort() };
}

/**
 * Lowers every baseline count to the current one; never raises one.
 * @returns {Record<string, Record<string, number>>} The shrunk baseline.
 */
function shrink(current, baseline) {
	const out = {};
	for (const [file, base] of Object.entries(baseline)) {
		const cur = current[file] || {};
		const kept = {};
		for (const [kind, b] of Object.entries(base)) {
			const c = Math.min(b, cur[kind] || 0);
			if (c > 0) kept[kind] = c;
		}
		if (Object.keys(kept).length) out[file] = kept;
	}
	return out;
}

/** Sum of every count, per kind. */
function totals(counts) {
	const out = { files: Object.keys(counts).length, total: 0 };
	for (const kinds of Object.values(counts))
		for (const [kind, n] of Object.entries(kinds)) {
			out[kind] = (out[kind] || 0) + n;
			out.total += n;
		}
	return out;
}

function sortCounts(counts) {
	const out = {};
	for (const file of Object.keys(counts).sort()) {
		out[file] = {};
		for (const kind of Object.keys(counts[file]).sort()) out[file][kind] = counts[file][kind];
	}
	return out;
}

function writeBaseline(file, comment, counts) {
	const body = { _comment: comment, totals: totals(counts), files: sortCounts(counts) };
	fs.writeFileSync(file, `${JSON.stringify(body, null, '\t')}\n`, 'utf8');
}

/**
 * Runs a ratchet from the command line: check (default), `--shrink`, `--init`
 * (only when no baseline exists), `--report`, `--self-test`, and `--totals`
 * (per-kind totals only, for a copy whose files moved: the CI rename drill).
 * @param {{name: string, baselineRel: string, comment: string,
 *   exemptGlobs: string[], exemptFiles: string[],
 *   count: (rel: string, text: string) => Record<string, number>,
 *   selfTest: () => void, riseHint?: string}} ratchet The rise hint tells the
 *   author how to remove a new count (default: derive it from the manifest).
 */
function runCli(ratchet) {
	const args = new Set(process.argv.slice(2));
	if (args.has('--self-test')) {
		ratchet.selfTest();
		console.log(`${ratchet.name}: self-test passed (planted literals fail the gate).`);
		return;
	}
	// Every check also runs the self-test, so the gate cannot pass while blind.
	ratchet.selfTest();
	const baselineAbs = path.join(repoPaths.REPO_ROOT, ratchet.baselineRel);
	// --init, --shrink, --report and --totals describe the whole tree.
	const scope = ['--init', '--shrink', '--report', '--totals'].some((flag) => args.has(flag))
		? null
		: changeScope();
	if (scope) console.log(`${ratchet.name}: scoped to the ${scope.size} changed file(s).`);
	const files = scannedFiles(ratchet, scope);
	const current = countAll(files, ratchet.count);
	if (args.has('--init')) {
		if (fs.existsSync(baselineAbs)) throw new Error(`${ratchet.baselineRel} exists; use --shrink.`);
		writeBaseline(baselineAbs, ratchet.comment, current);
		console.log(`${ratchet.name}: wrote ${ratchet.baselineRel}`, totals(current));
		return;
	}
	const baseline = scopeBaseline(JSON.parse(fs.readFileSync(baselineAbs, 'utf8')).files, scope);
	if (args.has('--report')) {
		console.log(JSON.stringify({ baseline: totals(baseline), current: totals(current) }, null, 2));
		return;
	}
	if (args.has('--totals')) {
		const cur = totals(current);
		const base = totals(baseline);
		const over = Object.keys(cur).filter((k) => k !== 'files' && (cur[k] || 0) > (base[k] || 0));
		if (over.length) {
			console.error(`${ratchet.name}: totals rose for ${over.join(', ')}`, {
				baseline: base,
				current: cur
			});
			process.exitCode = 1;
		} else console.log(`${ratchet.name}: totals ok`, cur);
		return;
	}
	const { rises, falls } = compare(current, baseline);
	if (args.has('--shrink')) {
		writeBaseline(baselineAbs, ratchet.comment, shrink(current, baseline));
		console.log(`${ratchet.name}: shrank ${falls.length} count(s) in ${ratchet.baselineRel}`);
		if (!rises.length) return;
	}
	if (rises.length) {
		console.error(
			`${ratchet.name}: ${rises.length} new count(s); ${ratchet.riseHint || 'derive them from the manifest instead'}:`
		);
		for (const line of rises.slice(0, 200)) console.error(`  ${line}`);
		process.exitCode = 1;
		return;
	}
	if (falls.length) {
		console.error(
			`${ratchet.name}: ${falls.length} count(s) fell; commit the lower baseline: ` +
				`node ${path.posix.join(repoPaths.rel('tools.test'), path.basename(require.main.filename))} --shrink`
		);
		for (const line of falls.slice(0, 50)) console.error(`  ${line}`);
		process.exitCode = 1;
		return;
	}
	console.log(`${ratchet.name}: ok`, totals(current));
}

/**
 * Gives each counted file of a baseline its new path, in the order of the new
 * paths, so a moved file keeps its counts.
 * @param {object} baseline A parsed baseline, changed in place.
 * @param {(file: string) => string} rename The new path of a file.
 * @returns {boolean} False for a baseline that counts by rule and names no file.
 */
function renameCountedFiles(baseline, rename) {
	if (!('files' in baseline)) return false;
	const files = {};
	for (const file of Object.keys(baseline.files).sort((a, b) => (rename(a) < rename(b) ? -1 : 1)))
		files[rename(file)] = baseline.files[file];
	baseline.files = files;
	return true;
}

module.exports = {
	BASELINES,
	globToRegExp,
	scannedFiles,
	readText,
	renameCountedFiles,
	countAll,
	compare,
	shrink,
	totals,
	writeBaseline,
	runCli
};
