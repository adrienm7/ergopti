// tools/maintainer/rename-shared-to-common.cjs

/**
 * ==============================================================================
 * MODULE: Shared-To-Common Rename
 * DESCRIPTION:
 * Renames the app's shared folder (`{ergoptia.shared}`, today named
 * `_shared`) to `common` in one replayable change (TODO « Rename `_shared`
 * to `common`, before v2.0 », restructure plan section 9.8): `git mv` of the
 * folder, the manifest anchor moved with its old value recorded in `former`,
 * every `_shared` path segment of every tracked text file rewritten, every
 * generator re-run, and exactly the touched paths staged. It commits nothing.
 * Dry run by default.
 *
 * FEATURES & RATIONALE:
 * 1. Token rules, not a blind replace: `_shared` is also a Lua local, a test
 *    name part and a folder name the Linux package keeps. A token is renamed
 *    when it is a path segment (beside `/` or `\`), a whole quoted literal, a
 *    `<_shared>` placeholder, or a word of a comment, of Markdown prose or of a
 *    string; an identifier in code is left as written and listed.
 * 2. The Linux package keeps the folder name: the installed 1.x updaters
 *    accept a tarball whose top level is exactly linux, _shared, bin and
 *    install.sh, and probe `_shared/build_stamp.txt`. The lines that spell the
 *    package tree are data in rename-shared-to-common.keep.json, each with its
 *    reason; a keep rule that matches nothing stops the run, so the list
 *    cannot rot while dev moves.
 * 3. History stays as written: the manifest's `history` globs and the
 *    `move-folder: history` markers (move-folder.cjs) are honored.
 * 4. Replayable: every decision is derived from the tracked tree and the keep
 *    data, so the same command gives the same change on any later dev.
 *
 * USAGE:
 *   node <this file>                        dry run, summary
 *   node <this file> --report=<file.json>   every rewritten file and identifier
 *   node <this file> --apply [--no-gen]     on a clean tree; commits nothing
 * The tooling page rename-shared-to-common.md documents it.
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const path = require('node:path');
const { spawnSync } = require('node:child_process');
const repoPaths = require('../lib/repo-paths.cjs');
const { globToRegExp, readText } = require('../lib/quality/literal-ratchet.cjs');
const { gitPaths } = require('../lib/host/git-paths.cjs');
const { outsideHistory } = require('./move-folder.cjs');
const { classifyToken, commentStart } = require('../lib/text/name-tokens.cjs');
const {
	checkReceipts,
	hashPins,
	resealPins,
	tiedTranslations,
	restampTranslations
} = require('../lib/modules/rename-fixups.cjs');

const ROOT = repoPaths.REPO_ROOT;
const MANIFEST_ABS = path.join(ROOT, repoPaths.MANIFEST_REL);
const KEEP_ABS = path.join(__dirname, 'rename-shared-to-common.keep.json');

/** The anchor this rename moves, and the folder names on both sides. */
const ANCHOR = 'ergoptia.shared';
const OLD_NAME = '_shared';
const NEW_NAME = 'common';

/** `_shared` as a whole token: no word character on either side. */
const TOKEN = /(?<![A-Za-z0-9_$])_shared(?![A-Za-z0-9_])/g;
/**
 * Parses the command line.
 * @param {string[]} argv
 * @returns {{apply: boolean, gen: boolean, report: string|null}}
 */
function parseArgs(argv) {
	const opts = { apply: false, gen: true, report: null };
	for (const arg of argv) {
		if (arg === '--apply') opts.apply = true;
		else if (arg === '--no-gen') opts.gen = false;
		else if (arg.startsWith('--report=')) opts.report = arg.slice('--report='.length);
		else throw new Error(`Unknown argument: ${arg}`);
	}
	return opts;
}

/**
 * Classifies one `_shared` token of a line (name-tokens.cjs).
 * @param {string} line
 * @param {number} index Start of the token in the line.
 * @param {string} ext File extension, lowercased.
 * @returns {string}
 */
function classify(line, index, ext) {
	return classifyToken(line, index, OLD_NAME.length, ext);
}

/**
 * Checks and compiles one keep rule; its file glob may use path templates.
 * @param {object} rule
 * @returns {object}
 */
function compileKeep(rule) {
	const mode = rule.mode || 'line';
	const known = PACKAGE_MODES.has(mode) || (mode === 'line' && rule.line);
	if (!rule.file || !rule.reason || !known)
		throw new Error(
			`keep rule without file, reason, a known mode or its line: ${JSON.stringify(rule)}`
		);
	return {
		file: globToRegExp(repoPaths.expand(rule.file)),
		glob: rule.file,
		mode,
		line: mode === 'line' ? new RegExp(rule.line) : null,
		pattern: mode === 'line' ? rule.line : '(package tree)',
		reason: rule.reason,
		hits: 0
	};
}

/**
 * Loads the keep rules. A `line` rule keeps every token of the lines its
 * pattern matches; a `package-tree` rule names a file that describes the Linux
 * package, where only the checkout path is renamed.
 * @returns {object[]}
 */
function loadKeeps() {
	return JSON.parse(fs.readFileSync(KEEP_ABS, 'utf8')).keep.map(compileKeep);
}

/**
 * The files about the rename itself, which name both folders on purpose.
 * @returns {Set<string>} Repository-relative paths.
 */
function describingFiles() {
	return new Set(
		JSON.parse(fs.readFileSync(KEEP_ABS, 'utf8')).describes.map((t) => repoPaths.expand(t))
	);
}

/** The folder holding the shared folder, as it prefixes a checkout path. */
const CHECKOUT_PREFIX = `${path.posix.basename(path.posix.dirname(repoPaths.manifest.anchors[ANCHOR]))}/`;

/**
 * The keep modes of a file that describes the Linux package tree: a
 * `package-tree` file (a builder, the updater) renames only the checkout path;
 * a `package-tests` file, a test that stages a package beside the checkout it
 * reads, also renames the tree it reaches as the sibling of a driver root.
 */
const PACKAGE_MODES = new Set(['package-tree', 'package-tests']);

/**
 * Whether the text before a token makes it the checkout's folder.
 * @param {string} before
 * @param {string} mode
 * @returns {boolean}
 */
function checkoutPath(before, mode) {
	if (before.endsWith(CHECKOUT_PREFIX) || /appPath\(\s*['"]$/.test(before)) return true;
	// A sibling of a driver root is the checkout's tree, or a planted package
	// whose resolvers accept either name beside the driver.
	return mode === 'package-tests' && /(?:\.\.[/\\]|\.\.['"],\s*['"])$/.test(before);
}

/**
 * Rewrites the tokens of one line.
 * @param {string} line
 * @param {{ext: string, tree: object|undefined, renamed: object, kept: object[], number: number}} ctx
 * @returns {string}
 */
function rewriteLine(line, ctx) {
	return line.replace(TOKEN, (match, index) => {
		if (ctx.tree && !checkoutPath(line.slice(0, index), ctx.tree.mode)) {
			ctx.tree.hits++;
			return match;
		}
		const kind = classify(line, index, ctx.ext);
		if (kind === 'identifier') {
			ctx.kept.push({ line: ctx.number, kind, text: line.trim().slice(0, 160) });
			return match;
		}
		ctx.renamed[kind] = (ctx.renamed[kind] || 0) + 1;
		return NEW_NAME;
	});
}

/**
 * Rewrites one text, returning the new text and what it decided.
 * @param {string} rel Repository-relative path.
 * @param {string} text
 * @param {object[]} keeps Compiled keep rules.
 * @returns {{text: string, renamed: Record<string, number>, kept: object[]}}
 */
function rewriteText(rel, text, keeps) {
	const mine = keeps.filter((k) => k.file.test(rel));
	const ctx = {
		ext: path.posix.extname(rel).toLowerCase(),
		tree: mine.find((k) => PACKAGE_MODES.has(k.mode)),
		renamed: {},
		kept: [],
		number: 0
	};
	const lineKeeps = mine.filter((k) => k.mode === 'line');
	const lines = text.split('\n').map((line, n) => {
		if (!line.includes(OLD_NAME)) return line;
		const keep = lineKeeps.find((k) => k.line.test(line));
		if (keep) {
			keep.hits++;
			return line;
		}
		ctx.number = n + 1;
		return rewriteLine(line, ctx);
	});
	return { text: lines.join('\n'), renamed: ctx.renamed, kept: ctx.kept };
}

/**
 * The manifest after the rename: the anchor's new value, its old one in `former`.
 * @param {object} manifest
 * @returns {{next: object, from: string, to: string}}
 */
function nextManifest(manifest) {
	const next = JSON.parse(JSON.stringify(manifest));
	const oldValue = repoPaths.resolveIds(manifest)[ANCHOR];
	const template = manifest.anchors[ANCHOR];
	if (!oldValue || !template.endsWith(`/${OLD_NAME}`))
		throw new Error(`${ANCHOR} is ${oldValue}, not a ${OLD_NAME} folder: already renamed?`);
	next.anchors[ANCHOR] = `${template.slice(0, -OLD_NAME.length)}${NEW_NAME}`;
	next.former = next.former || {};
	next.former[ANCHOR] = [...new Set([].concat(next.former[ANCHOR] || []).concat(oldValue))];
	return { next, from: oldValue, to: repoPaths.expand(next.anchors[ANCHOR]) };
}

/**
 * Runs git in the checkout and returns stdout, failing on a non-zero exit.
 * @param {string[]} args
 * @returns {string}
 */
function git(args) {
	const run = spawnSync('git', args, { cwd: ROOT, encoding: 'utf8', maxBuffer: 1 << 28 });
	if (run.status !== 0) throw new Error(`git ${args.join(' ')} failed:\n${run.stderr}`);
	return run.stdout;
}

/**
 * Rewrites one tracked file outside its history markers.
 * @param {string} rel
 * @param {string} text
 * @param {object[]} keeps
 * @returns {{text: string, renamed: Record<string, number>, kept: object[]}}
 */
function rewriteFile(rel, text, keeps) {
	const decided = { text, renamed: {}, kept: [] };
	decided.text = outsideHistory(
		text,
		(part) => {
			const result = rewriteText(rel, part, keeps);
			for (const [kind, count] of Object.entries(result.renamed))
				decided.renamed[kind] = (decided.renamed[kind] || 0) + count;
			decided.kept.push(...result.kept);
			return result.text;
		},
		rel
	);
	return decided;
}

/** A Markdown link or image target. */
const LINK_TARGET = /(\]\()([^)\s]+)(\))/g;

/**
 * A history Markdown file with its links pointed at the renamed folder, or
 * null: its words keep the past as written, but a link must still lead to
 * the file it names.
 * @param {string} rel
 * @returns {string|null}
 */
function historyLinks(rel) {
	if (!rel.endsWith('.md')) return null;
	const text = readText(rel);
	if (text === null || !text.includes(OLD_NAME)) return null;
	const out = text.replace(LINK_TARGET, (all, open, href, close) => {
		const renamed = href.replace(TOKEN, (match, index) =>
			classify(href, index, '') === 'path' ? NEW_NAME : match
		);
		return open + renamed + close;
	});
	return out === text ? null : out;
}

/**
 * Plans the whole rename without touching the tree.
 * @returns {object} The plan: folder move, manifest, rewrites and the report.
 */
function plan() {
	const manifest = repoPaths.manifest;
	const { next, from, to } = nextManifest(manifest);
	const history = manifest.history.map((g) => globToRegExp(repoPaths.expand(g)));
	const keeps = loadKeeps();
	const describing = describingFiles();
	const result = { manifest: next, from, to, rewrites: [], totals: {}, kept: {}, keeps };
	const target = (rel) =>
		rel === from || rel.startsWith(`${from}/`) ? to + rel.slice(from.length) : rel;
	const scanned = [];
	for (const rel of gitPaths(ROOT, ['ls-files', '-z'])) {
		if (rel === repoPaths.MANIFEST_REL || describing.has(rel)) continue;
		if (history.some((re) => re.test(rel))) {
			const links = historyLinks(rel);
			if (links) result.rewrites.push({ source: rel, file: target(rel), text: links });
			continue;
		}
		scanned.push(rel);
		const text = readText(rel);
		if (text === null || !text.includes(OLD_NAME)) continue;
		const decided = rewriteFile(rel, text, keeps);
		for (const [kind, count] of Object.entries(decided.renamed))
			result.totals[kind] = (result.totals[kind] || 0) + count;
		if (decided.kept.length) result.kept[rel] = decided.kept;
		if (decided.text !== text)
			result.rewrites.push({
				source: rel,
				file: target(rel),
				text: decided.text
			});
	}
	result.unused = keeps.filter((k) => k.hits === 0);
	result.receipts = checkReceipts(result.rewrites);
	result.pins = hashPins(result.rewrites, scanned, target);
	result.translations = tiedTranslations(result.rewrites, target);
	return result;
}

/**
 * Prints what the plan decided and writes the report when asked.
 * @param {object} result
 * @param {string|null} reportPath
 */
function printSummary(result, reportPath) {
	console.log(`  ${result.from} -> ${result.to}`);
	console.log(`  Files rewritten: ${result.rewrites.length}`);
	console.log(`  Hash pins resealed: ${result.pins.length} (${result.receipts} review receipts)`);
	console.log(`  French READMEs restamped: ${result.translations.length}`);
	for (const [kind, count] of Object.entries(result.totals).sort())
		console.log(`  Renamed tokens, ${kind}: ${count}`);
	const keptCount = Object.values(result.kept).reduce((sum, list) => sum + list.length, 0);
	console.log(
		`  Identifiers left as written: ${keptCount} in ${Object.keys(result.kept).length} files`
	);
	for (const keep of result.keeps)
		console.log(`  Kept by rule (${keep.hits}): ${keep.glob} ${keep.pattern}`);
	if (!reportPath) return;
	const report = {
		from: result.from,
		to: result.to,
		totals: result.totals,
		files: result.rewrites.map((r) => r.file),
		identifiers: result.kept,
		keeps: result.keeps.map((k) => ({ file: k.glob, line: k.pattern, hits: k.hits }))
	};
	fs.writeFileSync(reportPath, `${JSON.stringify(report, null, '\t')}\n`);
	console.log(`  Report: ${reportPath}`);
}

/**
 * Runs a Node script of the repository, failing on a non-zero exit.
 * @param {string} script Absolute path.
 * @param {string[]} args
 */
function runNode(script, args) {
	const run = spawnSync(process.execPath, [script, ...args], { cwd: ROOT, stdio: 'inherit' });
	if (run.status !== 0) throw new Error(`${path.basename(script)} failed.`);
}

/**
 * Performs a plan on a clean tree and stages it.
 * @param {object} result
 * @param {boolean} gen Whether to run every generator.
 */
function applyPlan(result, gen) {
	const dirty = git(['status', '--porcelain', '--untracked-files=no']);
	if (dirty.trim()) throw new Error(`Commit or discard these changes first:\n${dirty}`);
	if (fs.existsSync(path.join(ROOT, result.to))) throw new Error(`${result.to} already exists.`);
	git(['mv', '--', result.from, result.to]);
	fs.writeFileSync(MANIFEST_ABS, `${JSON.stringify(result.manifest, null, '\t')}\n`);
	for (const r of result.rewrites) fs.writeFileSync(path.join(ROOT, r.file), r.text);
	runNode(require.resolve('prettier/bin/prettier.cjs'), ['--write', repoPaths.MANIFEST_REL]);
	// A banner's title shrinks with the name; its rule of `=` follows it. A line
	// the rename rewrites is a new line for the American English gate.
	runNode(repoPaths.abs('tools.lint', 'lint-conventions.js'), ['--fix-banners']);
	git(['add', '-A', '--', '.']);
	runNode(repoPaths.abs('tools.lint', 'check-american-english.cjs'), ['--staged', '--write']);
	// A Markdown table whose cell shrinks is realigned, in the package before its
	// mount copies it, as the commit hook would format it.
	git(['add', '-A', '--', '.']);
	runNode(repoPaths.abs('tools.lint', 'format.cjs'), ['--staged']);
	// The Claude skill mirror follows the skills those fixes touched.
	runNode(repoPaths.abs('tools', 'agents/sync-skills.cjs'), ['write']);
	restampTranslations(result.translations);
	resealPins(result.pins);
	if (gen) runNode(repoPaths.abs('tools.build', 'gen-all.cjs'), []);
	// Every tracked change is this rename's: the tree was clean when it started.
	git(['add', '-A', '--', '.']);
	console.log(
		'Staged the rename, the rewritten files and the generated outputs; commit nothing yet.'
	);
}

/**
 * Prints the plan and, with --apply, performs it.
 */
function main() {
	const opts = parseArgs(process.argv.slice(2));
	const result = plan();
	console.log(opts.apply ? 'Renaming:' : 'Dry run (add --apply to act):');
	printSummary(result, opts.report);
	if (result.unused.length)
		throw new Error(
			`keep rules matching nothing (dev moved; update ${path.basename(KEEP_ABS)}):\n` +
				result.unused.map((k) => `  ${k.glob} ${k.pattern}`).join('\n')
		);
	if (opts.apply) applyPlan(result, opts.gen);
}

if (require.main === module) {
	try {
		main();
	} catch (error) {
		console.error(`rename-shared-to-common: ${error.message}`);
		process.exitCode = 1;
	}
}

module.exports = { classify, commentStart, rewriteText, plan };
