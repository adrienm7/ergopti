// tools/lint/check-american-english.cjs

/**
 * ==============================================================================
 * MODULE: American English Check
 * DESCRIPTION:
 * Refuses a British form in an English text of the repository. The words are
 * those of {tools.lint}/american-english.toml, the texts those that
 * {tools.lib}/english-prose.cjs finds; both spellings had spread through the app,
 * the site and the documents.
 *
 * FEATURES & RATIONALE:
 * 1. What a user reads ([surfaces]) and every document ([documents]) are checked
 *    whole. The rest of the repository (comments, logs) is checked on the lines a
 *    commit adds: it holds thousands of older forms, and no list of them is kept
 *    to hide them. A merge adds what no parent holds.
 * 2. --write rewrites what the same options would refuse.
 *
 * USAGE:
 *   node check-american-english.cjs [--staged | --all] [--write] [path prefix...]
 * Without a mode, the texts for users and the documents. --staged: those of the
 * next commit, and the lines it adds elsewhere. --all: every English text of the
 * repository.
 * Exit: 0 none left, 1 some left, 2 usage.
 * ==============================================================================
 */

'use strict';

const { execFileSync } = require('node:child_process');
const fs = require('node:fs');
const path = require('node:path');
const { findBritish, list, mayHoldBritish } = require('../lib/american-english.cjs');
const { englishSpans, withoutEscapes } = require('../lib/english-prose.cjs');
const { REPO_ROOT, expand, rel } = require('../lib/repo-paths.cjs');
const { mountList } = require('../build/build-module-mounts.cjs');
const { allOutputs } = require('../build/generators.cjs');

const MAX_BYTES = 2 * 1024 * 1024;
const GIT_OUTPUT_BYTES = 64 * 1024 * 1024;
const MODES = ['--staged', '--all'];

/** Matches the paths of a glob: « * » in one folder, « ** » across folders. */
function pathPattern(glob) {
	const pattern = expand(glob)
		.split(/(\*\*\/?|\*)/)
		.map((part) => {
			if (part.startsWith('**')) return '.*';
			return part === '*' ? '[^/]*' : part.replace(/[.+?^${}()|[\]\\]/g, '\\$&');
		})
		.join('');
	return new RegExp(`^${pattern}$`);
}

/** The patterns of a table whose every entry says why it is there. */
function patternsOf(table) {
	return Object.entries(table).map(([glob, reason]) => {
		if (!reason) throw new Error(`american-english: ${glob} gives no reason`);
		return pathPattern(glob);
	});
}

const SURFACES = patternsOf(list.surfaces);
const DOCUMENTS = patternsOf(list.documents);
const EXCEPTIONS = patternsOf(list.exceptions.files);
const OUTSIDE = Object.keys(list.exceptions.outside);
const QUOTES = [...OUTSIDE, ...Object.keys(list.exceptions.texts)];
// A mounted folder is a copy of a package, which is the one to correct.
const MOUNTS = mountList().map(({ to }) => to);

// A generated file is corrected in its source; the texts for users are read all the same.
const GENERATED = new Set(allOutputs());

const matches = (patterns, file) => patterns.some((pattern) => pattern.test(file));

/** Whether a user reads the file. */
const isForUsers = (file) => matches(SURFACES, file);

/** Whether every line of a file is checked, whoever wrote it. */
const isWhole = (file) => isForUsers(file) || matches(DOCUMENTS, file);

/** Whether a file keeps its words: a listed exception, a generated file or a copy. */
const isLeftOut = (file) =>
	matches(EXCEPTIONS, file) ||
	(GENERATED.has(file) && !isForUsers(file)) ||
	MOUNTS.some((folder) => file === folder || file.startsWith(`${folder}/`));

/** « refused: 'grey' » names a value of the code: the word alone between straight quotes. */
const isQuotedAlone = (file, text, index, { length }) =>
	(file.endsWith('.json') ? /'/ : /["']/).test(text[index - 1]) &&
	text[index - 1] === text[index + length];

/** « unknown field colour »: what follows is the name of the field. */
const NAMES_A_FIELD = /\b(?:field|field type|unknown key) $/;

/** « @property {string} licence », « @param {{licence: string}} entry »: a field, not a word. */
function isDocumentedField(text, index, { length }) {
	const line = text.slice(text.lastIndexOf('\n', index - 1) + 1, index);
	if (/@prop(?:erty)?\s+(?:\{.*\}\s+)?\[?$/.test(line)) return true;
	return (
		/@\w+\s+\{.*[{,]\s*$/.test(line) && /^\??:/.test(text.slice(index + length, index + length + 2))
	);
}

/** Tells whether a place of a text is inside one of these quotations. */
function insideAny(text, quotes) {
	const places = quotes.flatMap((quote) => {
		const found = [];
		for (let at = text.indexOf(quote); at !== -1; at = text.indexOf(quote, at + 1))
			found.push([at, at + quote.length]);
		return found;
	});
	return (at) => places.some(([from, to]) => at >= from && at < to);
}

/** Tells whether a place of a text is in words an outside program writes. */
const isFromOutside = (text) => insideAny(text, OUTSIDE);

/** The British forms of a file's English texts, with their place in the file. */
function britishOf(file, text) {
	const readable = withoutEscapes(file, text);
	if (!mayHoldBritish(readable)) return [];
	const isQuoted = insideAny(text, QUOTES);
	const found = [];
	for (const [start, end] of englishSpans(file, readable) ?? [])
		for (const form of findBritish(readable.slice(start, end), isForUsers(file))) {
			const index = start + form.index;
			if (isQuoted(index)) continue;
			if (isQuotedAlone(file, readable, index, form.british)) continue;
			if (NAMES_A_FIELD.test(readable.slice(0, index).slice(-20))) continue;
			if (isDocumentedField(text, index, form.british)) continue;
			found.push({ ...form, index, line: text.slice(0, index).split('\n').length });
		}
	return found;
}

/** Replaces the British forms of a text. */
function americanized(text, found) {
	let result = '';
	let at = 0;
	for (const { index, british, american } of found) {
		result += text.slice(at, index) + american;
		at = index + british.length;
	}
	return result + text.slice(at);
}

const gitIn = (root, ...command) =>
	execFileSync('git', command, { cwd: root, encoding: 'utf8', maxBuffer: GIT_OUTPUT_BYTES });
const git = (...command) => gitIn(REPO_ROOT, ...command);

/** What the next commit is compared with: the last one and, in a merge, each merged branch. */
function parentsOfNextCommit(root) {
	const merged = path.resolve(root, gitIn(root, 'rev-parse', '--git-path', 'MERGE_HEAD').trim());
	const heads = fs.existsSync(merged) ? fs.readFileSync(merged, 'utf8').split('\n') : [];
	return ['HEAD', ...heads.filter(Boolean)];
}

/**
 * The lines the next commit adds to a file. A merge adds none of the lines one of
 * its parents holds: they are that branch's, which its own commits checked.
 */
function addedLines(file, root = REPO_ROOT) {
	const [first, ...others] = parentsOfNextCommit(root).map((parent) => {
		const lines = new Set();
		const diff = gitIn(root, 'diff', '--cached', '-U0', parent, '--', file);
		for (const [, start, count = '1'] of diff.matchAll(/^@@ -\S+ \+(\d+)(?:,(\d+))? @@/gm))
			for (let line = Number(start); line < Number(start) + Number(count); line++) lines.add(line);
		return lines;
	});
	return new Set([...first].filter((line) => others.every((lines) => lines.has(line))));
}

/** The files a mode reads. */
function candidates({ mode, prefixes }) {
	const listed =
		mode === '--staged'
			? git('diff', '--cached', '--name-only', '--diff-filter=ACMR', '-z')
			: git('ls-files', '-z');
	return listed
		.split('\0')
		.filter(Boolean)
		.filter((file) => prefixes.length === 0 || prefixes.some((prefix) => file.startsWith(prefix)))
		.filter((file) => (mode === undefined ? isWhole(file) : true) && !isLeftOut(file));
}

/** Reads the files; returns each British form left, rewriting them on demand. */
function check(options) {
	const left = [];
	for (const file of candidates(options)) {
		const target = path.join(REPO_ROOT, file);
		const status = fs.lstatSync(target, { throwIfNoEntry: false });
		if (!status?.isFile() || status.size > MAX_BYTES) continue;
		const text = fs.readFileSync(target, 'utf8');
		let found = britishOf(file, text);
		if (found.length === 0) continue;
		if (options.mode === '--staged' && !isWhole(file)) {
			const added = addedLines(file);
			found = found.filter(({ line }) => added.has(line));
		}
		if (options.write) fs.writeFileSync(target, americanized(text, found), 'utf8');
		left.push(...found.map((form) => ({ file, ...form })));
	}
	return left;
}

function main(argv) {
	const flags = argv.filter((argument) => argument.startsWith('--'));
	const modes = flags.filter((flag) => MODES.includes(flag));
	const unknown = flags.find((flag) => ![...MODES, '--write'].includes(flag));
	if (unknown || modes.length > 1) {
		console.error(`check-american-english: ${unknown ?? modes.join(' and ')} is no usage`);
		return 2;
	}
	const write = flags.includes('--write');
	const left = check({
		mode: modes[0],
		write,
		prefixes: argv.filter((argument) => !argument.startsWith('--'))
	});
	for (const { file, line, british, american } of left)
		console.log(`${file}:${line}: "${british}" -> "${american}"`);
	if (write) console.log(`american-english: ${left.length} British form(s) rewritten.`);
	if (write || left.length === 0) {
		console.log('american-english: OK');
		return 0;
	}
	console.error(
		`american-english: ${left.length} British form(s); the repository writes American English ` +
			`(${rel('tools.lint')}/american-english.toml): npm run fix:american-english rewrites those of the ` +
			`texts for users, with -- --staged those of the next commit.`
	);
	return 1;
}

if (require.main === module) process.exitCode = main(process.argv.slice(2));

module.exports = {
	NAMES_A_FIELD,
	addedLines,
	americanized,
	britishOf,
	isForUsers,
	isFromOutside,
	isLeftOut,
	isWhole,
	pathPattern,
	patternsOf
};
