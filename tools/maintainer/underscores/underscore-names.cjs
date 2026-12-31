// tools/maintainer/underscores/underscore-names.cjs

/**
 * ==============================================================================
 * MODULE: Underscores Instead Of Hyphens
 * DESCRIPTION:
 * Replaces the hyphens of the names this repository chooses, in steps that run alone
 * and in any order: `paths` (files and folders), `checks` (ids of the JS suite) and
 * `scripts` (npm). A fourth one, `folders`, replaces the folder names we no longer give.
 * Dry run by default.
 *
 * FEATURES & RATIONALE:
 * 1. A name is only rewritten where the text shows what it is; hyphens.rules.json has
 *    the exceptions and, for a name a script builds at run time, an edit.
 * 2. Runs again: after a merge, the same step finds what came with the old names.
 * 3. A step that is made is written in `enforced`, and test-hyphens.cjs then refuses a
 *    new hyphen.
 *
 * USAGE: node underscore-names.cjs --step=folders|paths|checks|scripts
 *          [--apply] [--check] [--subject] [--verbose] [--moves=<file>]
 *        --moves writes `old path<TAB>new path` rows for the record of the checks.
 * ==============================================================================
 */

'use strict';

const { spawnSync } = require('node:child_process');
const { createHash } = require('node:crypto');
const fs = require('node:fs');
const path = require('node:path');
const repoPaths = require('#paths');
const { followDigests } = require('../../lib/digest-follow.cjs');
const { gitPaths } = require('../../lib/host/git-paths.cjs');
const { cliOption } = require('../../lib/host/cli-option.cjs');
const { readText } = require('../../lib/quality/literal-ratchet.cjs');
const { restampTranslations } = require('../../lib/translation-prints.cjs');
const { outsideHistory } = require('../../lib/modules/moved-text.cjs');
const Checks = require('./underscore-checks.cjs');
const { folderMoves, renameFolders } = require('./folder-names.cjs');
const Rules = require('./hyphen-rules.cjs');
const Scripts = require('./underscore-scripts.cjs');
const { createIndex, renameIn, renamePrefixes } = require('./name-reader.cjs');

const ROOT = repoPaths.REPO_ROOT;
const RECORD = repoPaths.rel('tools', 'data', 'check-scans.json');
const RULES_REL = path.relative(ROOT, Rules.RULES).replaceAll('\\', '/');
const SUBJECTS = {
	folders: 'refactor: call the folders of common code common',
	paths: 'refactor: name files and folders with underscores',
	checks: 'refactor(tests): name the checks with underscores',
	scripts: 'refactor(tooling): name the npm scripts with underscores'
};
const DIGESTS = '[0-9a-fA-F]{64}|translates: ';

/** The id of a check of the Windows PC, which also names the journal its test reads. */
const LIVE_ID = /^\s*id: '([a-z][a-z0-9]*(?:-[a-z0-9]+)+)'/gm;

/** What a Markdown link opens. */
const LINK = /\]\([^()\s]+\)/g;

const { matcher } = Rules;
const chosen = (texts, wanted) => new Map([...texts].filter(([file]) => wanted(file)));

/** A moved file that opens with its own name, as the journal of a live check does, has its new one. */
function renameTitle(text, file) {
	const [name] = path.posix.basename(file).split('.');
	const [title] = text.split('\n', 1);
	const words = title.split(' ').map((word) => (word === name ? Rules.underscored(word) : word));
	return words.join(' ') + text.slice(title.length);
}

/** What renames a text of the `folders` step, and the moves. */
function folderStep(tracked, rules) {
	const names = rules.folders;
	const { moves, folders } = folderMoves(tracked, names, matcher(rules.unread));
	const known = { folders, moved: [...moves.keys()], names, ids: repoPaths.ids };
	return { moves, rename: (text, file) => renameFolders(text, file, known) };
}

/** What renames a text of the `paths` step, and the moves. */
function pathStep(tracked, texts, rules) {
	const moves = Rules.newPaths(tracked, Rules.createKeeper(rules.keep, tracked));
	const live = [...chosen(texts, matcher(rules.live_checks)).values()];
	const index = createIndex(tracked, moves, repoPaths.ids, {
		idFolders: rules.ids_of.map(repoPaths.expand),
		given: live.flatMap((text) => [...text.matchAll(LIVE_ID)].map(([, id]) => id))
	});
	const isNamer = matcher(rules.namers);
	const isPrefixed = matcher(rules.prefixed);
	const isShipped = matcher(rules.shipped);
	const rename = (text, file, tell) => {
		const read = renameIn(text, file, index, {
			isNamer: isNamer(file),
			isShipped: isShipped(file),
			tell
		});
		const out = moves.has(file) ? renameTitle(read, file) : read;
		return isPrefixed(file) ? renamePrefixes(out) : out;
	};
	return { moves, rename };
}

/** What renames a text of the `checks` step. */
function checkStep(texts, rules) {
	const isSuite = matcher(rules.suites);
	const isHolder = matcher(rules.check_holders);
	const ids = Checks.hyphenIds(
		chosen(texts, isSuite),
		[...chosen(texts, matcher([rules.gates])).values()][0]
	);
	const rename = (text, file, tell) =>
		isSuite(file)
			? Checks.renameSuite(text, ids)
			: Checks.renameIds(text, ids, isHolder(file), tell);
	return { moves: new Map(), rename };
}

/** What renames a text of the `scripts` step. */
function scriptStep(texts) {
	const isManifest = (file) => path.posix.basename(file) === 'package.json';
	const scripts = Scripts.hyphenScripts(chosen(texts, isManifest));
	const rename = (text, file) =>
		Scripts.renameScripts(isManifest(file) ? Scripts.renameKeys(text, scripts) : text, scripts);
	return { moves: new Map(), rename };
}

/** Every text of the tree this program may rewrite. */
function readTexts(tracked, rules) {
	const isLive = matcher(rules.read_history);
	const isUnread = matcher([...repoPaths.manifest.history, ...rules.unread]);
	const texts = new Map();
	for (const file of tracked) {
		if (file === RECORD || file === RULES_REL || (isUnread(file) && !isLive(file))) continue;
		const text = readText(file);
		if (text !== null) texts.set(file, text);
	}
	return texts;
}

/** The archives: they keep their words, and their links still open. */
function linkTexts(tracked, rules) {
	const isLinked = matcher(rules.links);
	const files = tracked.filter((file) => isLinked(file) && file.endsWith('.md'));
	return new Map(files.map((file) => [file, readText(file)]));
}

/** A text whatever way the formatter wrapped it. */
const unspaced = (text) => text.replace(/\s+/g, '');

/** Makes the edits of a step; one made before is left alone. */
function applyEdits(edits, texts, originals) {
	for (const { file: listed, from, to } of edits) {
		const wanted = repoPaths.expand(listed);
		const file = originals.has(wanted)
			? wanted
			: [...originals.keys()].find((one) => Rules.underscored(one) === Rules.underscored(wanted));
		if (!file) throw new Error(`An edit names ${wanted}, which is not in the tree.`);
		const text = texts.get(file) ?? originals.get(file);
		if (unspaced(text).includes(unspaced(to))) continue;
		if (!text.includes(from)) throw new Error(`${file} does not hold the text of an edit: ${from}`);
		const out = text.replaceAll(from, to);
		// An edit may only give a word back its hyphen.
		if (out === originals.get(file)) texts.delete(file);
		else texts.set(file, out);
	}
}

/**
 * Plans a step on this checkout.
 * @param {string} step
 * @returns {{moves: Map<string, string>, texts: Map<string, string>, originals: Map<string, string>,
 *   told: {file: string, line: number, kind: string, name: string, text: string}[]}} By former path.
 */
function plan(step) {
	const rules = Rules.readRules();
	const tracked = gitPaths(ROOT, ['ls-files', '-z']);
	const originals = readTexts(tracked, rules);
	const makers = {
		folders: () => folderStep(tracked, rules),
		paths: () => pathStep(tracked, originals, rules),
		checks: () => checkStep(originals, rules),
		scripts: () => scriptStep(originals)
	};
	if (!Object.hasOwn(makers, step)) throw new Error(`Unknown step "${step}".`);
	const { moves, rename } = makers[step]();
	const texts = new Map();
	const told = [];
	for (const [file, text] of originals) {
		if (step !== 'folders' && !text.includes('-')) continue;
		const tell = (kind, name, offset) => {
			const start = text.lastIndexOf('\n', offset) + 1;
			const line = text.slice(0, start).split('\n').length;
			const end = text.indexOf('\n', offset);
			told.push({ file, line, kind, name, text: text.slice(start, end < 0 ? undefined : end) });
		};
		const out = outsideHistory(text, (part) => rename(part, file, tell), file);
		if (out !== text) texts.set(file, out);
	}
	if (moves.size)
		for (const [file, text] of linkTexts(tracked, rules)) {
			const out = text.replace(LINK, (link) => rename(link, file));
			if (out === text) continue;
			originals.set(file, text);
			texts.set(file, out);
		}
	applyEdits(rules.edits[step], texts, originals);
	return { moves, texts, originals, told };
}

function git(args) {
	const run = spawnSync('git', args, { cwd: ROOT, encoding: 'utf8' });
	if (run.error) throw run.error;
	if (run.status !== 0) throw new Error(`git ${args[0]} failed: ${run.stderr}`);
}

/** Moves the files. Git takes the new paths from the working tree, once for them all. */
function moveFiles(moves) {
	for (const [from, to] of moves) {
		const target = path.join(ROOT, to);
		if (fs.existsSync(target)) throw new Error(`${to} already exists.`);
		fs.mkdirSync(path.dirname(target), { recursive: true });
		fs.renameSync(path.join(ROOT, from), target);
	}
	const list = path.join(
		fs.mkdtempSync(path.join(require('node:os').tmpdir(), 'underscores_')),
		'paths'
	);
	fs.writeFileSync(list, [...moves].flat().join('\0'));
	git(['add', '--all', `--pathspec-from-file=${list}`, '--pathspec-file-nul']);
	for (const from of moves.keys()) removeEmpty(path.dirname(path.join(ROOT, from)));
}

/** Removes a folder the moves emptied, and those above it. */
function removeEmpty(folder) {
	let at = folder;
	while (at !== ROOT && fs.existsSync(at) && fs.readdirSync(at).length === 0) {
		fs.rmdirSync(at);
		at = path.dirname(at);
	}
}

/** The digest each text was written with, as the re-pin takes them (its --history). */
function writtenDigests({ moves, texts }) {
	const digest = (text) => createHash('sha256').update(text).digest('hex');
	return Object.fromEntries(
		[...texts].map(([file, text]) => [moves.get(file) ?? file, [digest(text)]])
	);
}

/** Writes what a step changes: the texts with their digests and prints, then the paths. */
function apply(step, { moves, texts, originals }) {
	if (texts.size) {
		const pins = gitPaths(ROOT, ['grep', '-z', '-l', '-I', '-E', '-e', DIGESTS]);
		for (const file of pins)
			if (!originals.has(file)) originals.set(file, fs.readFileSync(path.join(ROOT, file), 'utf8'));
		restampTranslations(texts, originals);
		followDigests(texts, originals);
	}
	for (const [file, text] of texts) fs.writeFileSync(path.join(ROOT, file), text);
	const rules = Rules.readRules();
	const enforced = [...new Set([...rules.enforced, step])].sort();
	const source = fs.readFileSync(Rules.RULES, 'utf8');
	const line = `"enforced": [${enforced.map((one) => `"${one}"`).join(', ')}]`;
	fs.writeFileSync(
		Rules.RULES,
		source.replace(/"enforced": \[[^\]]*\]/, () => line)
	);
	if (moves.size) moveFiles(moves);
}

function main() {
	const step = cliOption('step', '');
	const has = (flag) => process.argv.includes(`--${flag}`);
	if (has('subject')) {
		console.log(SUBJECTS[step]);
		return;
	}
	const result = plan(step);
	console.log(
		`${step}: ${result.moves.size} paths to move, ${result.texts.size} files to rewrite.`
	);
	if (has('verbose'))
		for (const { file, line, kind, name, text } of result.told)
			console.log(`${kind}\t${name}\t${file}:${line}\t${text.trim()}`);
	else console.log(`${result.told.length} names left as words; --verbose shows them.`);
	const isDone = !result.moves.size && !result.texts.size;
	if (has('check') && !isDone) {
		for (const file of [...result.moves.keys(), ...result.texts.keys()].slice(0, 40))
			console.log(`  ${file}`);
		throw new Error('something is left to rename.');
	}
	const list = cliOption('moves', '');
	if (list) fs.writeFileSync(list, JSON.stringify([...result.moves], null, 1) + '\n');
	if (has('apply') && !isDone) apply(step, result);
	const written = cliOption('written', '');
	if (written) fs.writeFileSync(written, JSON.stringify(writtenDigests(result), null, 1) + '\n');
}

try {
	main();
} catch (error) {
	console.error(`underscore-names: ${error.message}`);
	process.exitCode = 1;
}
