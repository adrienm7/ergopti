// tools/maintainer/rename-folder.cjs

/**
 * ==============================================================================
 * MODULE: Folder Rename
 * DESCRIPTION:
 * Renames the last folder of a path id of the paths manifest in one
 * replayable change, from a move file of the renames folder beside it that holds
 * the move as data: `git mv` of the folder, the anchor moved with its old value
 * recorded in `former`, every occurrence of the old name in every tracked text
 * file rewritten by rule, every hash pin and translation print it changes
 * renewed, every generator re-run, and exactly the touched paths staged. It
 * commits nothing. Dry run by default. move-folder.cjs moves a folder whose
 * readers follow the manifest; move-to-package.cjs moves code into a package;
 * this tool renames a folder that code still names, such as `_shared`.
 *
 * FEATURES & RATIONALE:
 * 1. Token rules, not a blind replace: a folder name is also a local, a part
 *    of a test name and a folder an installed package keeps. A token is
 *    renamed when it is a path segment, a whole quoted literal, a placeholder,
 *    a name of a regular-expression alternation, or a word of a comment, of
 *    prose or of a string (name-tokens.cjs); an identifier stays and is listed.
 * 2. What keeps the old name is data of the move, each rule with its reason;
 *    a rule that matches nothing stops the run, so the data cannot rot while
 *    dev moves.
 * 3. History stays as written: the manifest's `history` globs and the
 *    `move-folder: history` markers are honored; only a history link follows.
 * 4. Generic and testable: every function takes the move, the checkout root
 *    and its manifest, so the test runs it on planted trees.
 *
 * USAGE:
 *   node <this file> --move=<renames/x.json>                       dry run
 *   node <this file> --move=<renames/x.json> --report=<file.json>  details
 *   node <this file> --move=<renames/x.json> --apply [--no-gen]    on a clean tree
 * The tooling page rename-folder.md documents it.
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const path = require('node:path');
const { spawnSync } = require('node:child_process');
const repoPaths = require('../lib/repo-paths.cjs');
const { globToRegExp } = require('../lib/quality/literal-ratchet.cjs');
const { gitPaths } = require('../lib/host/git-paths.cjs');
const { outsideHistory } = require('../lib/modules/moved-text.cjs');
const { deriveAll } = require('../audit/structure/repin.cjs');
const { classifyToken } = require('../lib/text/name-tokens.cjs');
const { expandWith, moveContext, rewriteText } = require('../lib/modules/rename-rules.cjs');
const Fixups = require('../lib/modules/rename-fixups.cjs');

/** A Markdown link or image target. */
const LINK_TARGET = /(\]\()([^)\s]+)(\))/g;

/**
 * Parses the command line.
 * @param {string[]} argv
 * @returns {{move: string, apply: boolean, gen: boolean, report: string|null}}
 */
function parseArgs(argv) {
	const opts = { move: null, apply: false, gen: true, report: null };
	for (const arg of argv) {
		if (arg === '--apply') opts.apply = true;
		else if (arg === '--no-gen') opts.gen = false;
		else if (arg.startsWith('--move=')) opts.move = arg.slice('--move='.length);
		else if (arg.startsWith('--report=')) opts.report = arg.slice('--report='.length);
		else throw new Error(`Unknown argument: ${arg}`);
	}
	if (!opts.move) throw new Error('--move=<move file> is required.');
	return opts;
}

/**
 * Reads a checkout file as text, or null when it is missing or binary.
 * @param {string} root
 * @param {string} rel
 * @returns {string|null}
 */
function readAt(root, rel) {
	let buffer;
	try {
		buffer = fs.readFileSync(path.join(root, rel));
	} catch (error) {
		if (error.code === 'ENOENT' || error.code === 'EISDIR') return null;
		throw error;
	}
	return buffer.subarray(0, 8192).includes(0) ? null : buffer.toString('utf8');
}

/**
 * The manifest after the move: the anchor's new value, its old one in `former`.
 * @param {object} move
 * @returns {{next: object, from: string, to: string}}
 */
function nextManifest(move) {
	const next = JSON.parse(JSON.stringify(move.manifest));
	const group = Object.hasOwn(next.anchors, move.anchor) ? 'anchors' : 'roots';
	const template = next[group][move.anchor];
	next[group][move.anchor] = `${template.slice(0, -move.oldName.length)}${move.newName}`;
	next.former = next.former || {};
	const from = move.ids[move.anchor];
	next.former[move.anchor] = [...new Set([].concat(next.former[move.anchor] || []).concat(from))];
	const to = `${from.slice(0, -move.oldName.length)}${move.newName}`;
	return { next, from, to };
}

/**
 * Rewrites one tracked file outside its history markers.
 * @param {object} move
 * @param {string} rel
 * @param {string} text
 * @returns {{text: string, renamed: Record<string, number>, kept: object[]}}
 */
function rewriteFile(move, rel, text) {
	const decided = { text, renamed: {}, kept: [] };
	decided.text = outsideHistory(
		text,
		(part) => {
			const result = rewriteText(move, rel, part);
			for (const [kind, count] of Object.entries(result.renamed))
				decided.renamed[kind] = (decided.renamed[kind] || 0) + count;
			decided.kept.push(...result.kept);
			return result.text;
		},
		rel
	);
	return decided;
}

/**
 * A history Markdown file with its links pointed at the renamed folder, or
 * null: its words keep the past as written, but a link must still lead to
 * the file it names.
 * @param {object} move
 * @param {string} rel
 * @returns {string|null}
 */
function historyLinks(move, rel) {
	if (!rel.endsWith('.md')) return null;
	const text = readAt(move.root, rel);
	if (text === null || !text.includes(move.oldName)) return null;
	const out = text.replace(LINK_TARGET, (all, open, href, close) => {
		const renamed = href.replace(move.token, (match, index) =>
			classifyToken(href, index, move.oldName.length, '') === 'path' ? move.newName : match
		);
		return open + renamed + close;
	});
	return out === text ? null : out;
}

/**
 * Adds the rewrite of one tracked file to the plan.
 * @param {object} move
 * @param {object} result The plan being built.
 * @param {string} rel
 */
function planFile(move, result, rel) {
	const text = readAt(move.root, rel);
	if (text === null || !text.includes(move.oldName)) return;
	const decided = rewriteFile(move, rel, text);
	for (const [kind, count] of Object.entries(decided.renamed))
		result.totals[kind] = (result.totals[kind] || 0) + count;
	if (decided.kept.length) result.kept[rel] = decided.kept;
	if (decided.text !== text)
		result.rewrites.push({ source: rel, file: result.target(rel), text: decided.text });
}

/**
 * Plans a whole move without touching the tree.
 * @param {object} data A move file's content.
 * @param {{root?: string, manifest?: object, manifestRel?: string}} [at] The checkout.
 * @returns {object} The plan: folder move, manifest, rewrites and the report.
 */
function plan(data, at = {}) {
	const root = at.root ?? repoPaths.REPO_ROOT;
	const manifest = at.manifest ?? repoPaths.manifest;
	const manifestRel = at.manifestRel ?? repoPaths.MANIFEST_REL;
	const move = moveContext(data, { root, manifest });
	const { next, from, to } = nextManifest(move);
	const history = (manifest.history || []).map((g) => globToRegExp(expandWith(move.ids, g)));
	const target = (rel) =>
		rel === from || rel.startsWith(`${from}/`) ? to + rel.slice(from.length) : rel;
	const result = {
		root,
		manifestRel,
		manifest: next,
		from,
		to,
		target,
		rewrites: [],
		totals: {},
		kept: {},
		keeps: move.keeps,
		installed: move.installed,
		builds: move.builds
	};
	const scanned = [];
	for (const rel of gitPaths(root, ['ls-files', '-z'])) {
		if (rel === manifestRel || move.describing.has(rel)) continue;
		if (history.some((re) => re.test(rel))) {
			const links = historyLinks(move, rel);
			if (links) result.rewrites.push({ source: rel, file: target(rel), text: links });
			continue;
		}
		scanned.push(rel);
		planFile(move, result, rel);
	}
	result.unused = [...move.installed, ...move.keeps].filter((k) => k.hits === 0);
	result.receipts = Fixups.checkReceipts(root, move.receipts, result.rewrites);
	result.pins = Fixups.hashPins(root, result.rewrites, scanned, target);
	result.translations = Fixups.tiedTranslations(root, result.rewrites, target);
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
	for (const keep of [...result.installed, ...result.keeps])
		console.log(`  Kept by rule (${keep.hits}): ${keep.glob} ${keep.pattern}`);
	if (!reportPath) return;
	const report = {
		from: result.from,
		to: result.to,
		totals: result.totals,
		files: result.rewrites.map((r) => r.file),
		identifiers: result.kept,
		keeps: [...result.installed, ...result.keeps].map((k) => ({
			file: k.glob,
			line: k.pattern,
			hits: k.hits
		}))
	};
	fs.writeFileSync(reportPath, `${JSON.stringify(report, null, '\t')}\n`);
	console.log(`  Report: ${reportPath}`);
}

/**
 * Runs a command in the checkout, failing on a non-zero exit.
 * @param {string} root
 * @param {string} command
 * @param {string[]} args
 * @returns {string} Its standard output.
 */
function run(root, command, args) {
	const done = spawnSync(command, args, { cwd: root, encoding: 'utf8', maxBuffer: 1 << 28 });
	if (done.status !== 0)
		throw new Error(`${path.basename(command)} ${args.join(' ')} failed:\n${done.stderr}`);
	return done.stdout;
}

/**
 * Runs a Node script of the checkout, its output shown.
 * @param {string} root
 * @param {string} script Absolute path.
 * @param {string[]} args
 */
function runNode(root, script, args) {
	const done = spawnSync(process.execPath, [script, ...args], { cwd: root, stdio: 'inherit' });
	if (done.status !== 0) throw new Error(`${path.basename(script)} failed.`);
}

/**
 * Performs a plan on a clean checkout and stages it.
 * @param {object} result
 * @param {boolean} gen Whether to run every generator.
 */
function applyPlan(result, gen) {
	const { root } = result;
	const git = (args) => run(root, 'git', args);
	const dirty = git(['status', '--porcelain', '--untracked-files=no']);
	if (dirty.trim()) throw new Error(`Commit or discard these changes first:\n${dirty}`);
	if (fs.existsSync(path.join(root, result.to))) throw new Error(`${result.to} already exists.`);
	// A pin computed from a file (a fingerprint of sources) is derived again
	// afterwards; one that its derivation no longer gives stops the move here.
	const derived = deriveAll({ root, pinned: true });
	const moved = new Map(
		gitPaths(root, ['ls-files', '-z', '--', result.from]).map((rel) => [rel, result.target(rel)])
	);
	git(['mv', '--', result.from, result.to]);
	fs.writeFileSync(
		path.join(root, result.manifestRel),
		`${JSON.stringify(result.manifest, null, '\t')}\n`
	);
	for (const r of result.rewrites) fs.writeFileSync(path.join(root, r.file), r.text);
	runNode(root, require.resolve('prettier/bin/prettier.cjs'), ['--write', result.manifestRel]);
	// A banner's title changes length with the name; its rule of `=` follows it. A
	// line the move rewrites is a new line for the American English gate.
	runNode(root, repoPaths.abs('tools.lint', 'lint-conventions.js'), ['--fix-banners']);
	git(['add', '-A', '--', '.']);
	runNode(root, repoPaths.abs('tools.lint', 'check-american-english.cjs'), ['--staged', '--write']);
	// A Markdown table whose cell changes is realigned, in the package before its
	// mount copies it, as the commit hook would format it.
	git(['add', '-A', '--', '.']);
	runNode(root, repoPaths.abs('tools.lint', 'format.cjs'), ['--staged']);
	// The Claude skill mirror follows the skills those fixes touched.
	runNode(root, repoPaths.abs('tools', 'agents/sync-skills.cjs'), ['write']);
	Fixups.restampTranslations(root, result.translations);
	Fixups.resealPins(root, result.pins);
	Fixups.resealDerived(root, derived, deriveAll({ root, moves: moved }), result.target);
	// Committed products that record a rewritten source; the generators copy them.
	for (const script of result.builds) runNode(root, path.join(root, script), []);
	if (gen) runNode(root, repoPaths.abs('tools.build', 'generators/gen-all.cjs'), []);
	// Every tracked change is this move's: the tree was clean when it started.
	git(['add', '-A', '--', '.']);
	console.log(
		'Staged the move, the rewritten files and the generated outputs; commit nothing yet.'
	);
}

/**
 * Prints the plan and, with --apply, performs it.
 */
function main() {
	const opts = parseArgs(process.argv.slice(2));
	const data = JSON.parse(fs.readFileSync(path.resolve(opts.move), 'utf8'));
	const result = plan(data);
	console.log(opts.apply ? 'Renaming:' : 'Dry run (add --apply to act):');
	printSummary(result, opts.report);
	if (result.unused.length)
		throw new Error(
			`keep rules matching nothing (dev moved; update ${path.basename(opts.move)}):\n` +
				result.unused.map((k) => `  ${k.glob} ${k.pattern}`).join('\n')
		);
	if (opts.apply) applyPlan(result, opts.gen);
}

if (require.main === module) {
	try {
		main();
	} catch (error) {
		console.error(`rename-folder: ${error.message}`);
		process.exitCode = 1;
	}
}

module.exports = { moveContext, rewriteText, plan };
