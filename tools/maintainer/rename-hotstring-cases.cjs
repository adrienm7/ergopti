// tools/maintainer/rename-hotstring-cases.cjs

/**
 * ==============================================================================
 * MODULE: Rename Of The Hotstring Case Tables
 * DESCRIPTION:
 * Renames the `*_vectors.json` tables of the hotstrings package to `*.cases.json`,
 * with every file that names one. It reads the tree it runs in, so it can be
 * replayed after the folders around the tables move.
 *
 *   node rename-hotstring-cases.cjs           says what it would do
 *   node rename-hotstring-cases.cjs --apply   does it, in a tree with no change
 *
 * Then: `npm run gen`, `npm run record:check-scans`, the gates, one commit, which can
 * delete this script. The move list, rename-hotstring-cases.moves.tsv beside it, is
 * written again by each run: an open branch follows by it, or by running the script
 * on itself before it merges the rename.
 *
 * FEATURES & RATIONALE:
 * 1. A table is found by its folder: each tracked folder that holds the marker
 *    table is one, the package's and its mounts.
 * 2. A name another folder also uses is changed where its own folder stands before
 *    it, or where it stands alone in a file that names no other folder's. Every
 *    other mention in a file about hotstrings is listed, for a person to read.
 * 3. A dated report keeps the names of its day.
 * 4. The gate that keeps the tables out of the Windows package knows them by their
 *    name: it learns the new one, or it would pass without looking at them.
 * 5. A file whose reviewed content is recorded by its SHA-256 (settings/data/features)
 *    gets its new one, only when the old one was the recorded one. So does a French
 *    README, which records the print of the English words it translates.
 * ==============================================================================
 */
'use strict';

const crypto = require('crypto');
const fs = require('fs');
const path = require('path');
const { execFileSync } = require('child_process');

const MARKER = 'collision_priority_vectors.json';
/** The table without a name of its own: the cases of the matcher. */
const UNNAMED = { 'vectors.json': 'matcher.cases.json' };
const HISTORY = /^(docs\/(audits|design|field-reports)\/|TODO|.*CHANGELOG)/;
/** Written again by its generator or its recorder. */
const GENERATED = /(^|\/)_generated\/|^tools\/(data|lint\/baselines)\//;
/** Name patterns of a gate, that no rewrite of a name can find. */
const PATTERNS = [
	[
		'/(?:^|\\/)(?:test_vectors|[^/]*_vectors)\\.(?:json|toml)$/',
		'/(?:^|\\/)(?:test_vectors|[^/]*_vectors|[^/]*\\.cases)\\.(?:json|toml)$/'
	]
];
/** The old and the new name of each table, one pair a line: their folders move too. */
const MOVES = __filename.replace(/\.cjs$/, '.moves.tsv');
/** What describes the move, its test included, is not rewritten by it. */
const OWN = `${path.basename(__filename, '.cjs')}.`;

const git = (...args) =>
	execFileSync('git', args, { encoding: 'utf8', maxBuffer: 1 << 28 })
		.split('\0')
		.filter(Boolean);
const renamed = (name) => UNNAMED[name] || name.replace(/_vectors\.json$/, '.cases.json');
const literal = (text) => text.replace(/[.*+?^${}()|[\]\\]/g, '\\$&');

const sha256 = (file) => crypto.createHash('sha256').update(fs.readFileSync(file)).digest('hex');
/** The tracked files that hold one of the texts, as written. */
const holding = (texts) => {
	try {
		return git('grep', '-lzIF', ...texts.flatMap((text) => ['-e', text]));
	} catch (error) {
		// Git answers 1 when no file holds any.
		if (error.status === 1) return [];
		throw error;
	}
};

/** Teaches the new names to the gates that know the tables by a pattern; gives their files. */
function rewritePatterns(apply) {
	const gates = [];
	for (const [from, to] of PATTERNS) {
		const files = holding([from]).filter((file) => !path.posix.basename(file).startsWith(OWN));
		if (files.length !== 1) throw new Error(`${from} is in ${files.length} file(s), not one`);
		gates.push(files[0]);
		console.log(`gate ${apply ? 'taught' : 'to teach'}: ${files[0]}`);
		if (apply)
			fs.writeFileSync(
				files[0],
				fs.readFileSync(files[0], 'utf8').replace(from, () => to)
			);
	}
	return gates;
}

/** Gives the French READMEs the print of the renamed words, when they were up to date. */
function restampReadmes(originals) {
	const { restampTranslations } = require('../lib/translation-prints.cjs');
	for (const file of git('ls-files', '-z', '*README.*.md'))
		if (!originals.has(file)) originals.set(file, fs.readFileSync(file, 'utf8'));
	const texts = new Map([...originals.keys()].map((file) => [file, fs.readFileSync(file, 'utf8')]));
	const written = new Map(texts);
	restampTranslations(texts, originals);
	for (const [file, text] of texts) if (text !== written.get(file)) fs.writeFileSync(file, text);
}

/** Carries a recorded content review over to the files only the rename changed. */
function carryReviews(before) {
	const moved = [...before].map(([file, old]) => [old, sha256(file)]);
	for (const file of holding(moved.map(([old]) => old))) {
		let text = fs.readFileSync(file, 'utf8');
		for (const [old, now] of moved) text = text.replaceAll(old, now);
		fs.writeFileSync(file, text);
		console.log(`review carried over in: ${file}`);
	}
}

/** @returns {{folders: string[], moves: string[][], names: string[], shared: Set<string>}} */
function plan(files) {
	const folders = files
		.filter((file) => path.posix.basename(file) === MARKER)
		.map((file) => path.posix.dirname(file));
	const isTable = (file) =>
		folders.includes(path.posix.dirname(file)) &&
		/(^|_)vectors\.json$/.test(path.posix.basename(file));
	const moves = files
		.filter(isTable)
		.map((file) => [file, `${path.posix.dirname(file)}/${renamed(path.posix.basename(file))}`]);
	for (const [, target] of moves)
		if (files.includes(target)) throw new Error(`${target} exists already`);
	const names = [...new Set(moves.map(([file]) => path.posix.basename(file)))];
	const elsewhere = new Set(
		files.filter((file) => !isTable(file)).map((file) => path.posix.basename(file))
	);
	return { folders, moves, names, shared: new Set(names.filter((name) => elsewhere.has(name))) };
}

/** Rewrites the names a line holds; `doubts` receives what it cannot decide. */
function rewriter({ folders, names, shared }) {
	const own = names.filter((name) => !shared.has(name));
	const any = (list) => list.map((name) => literal(name.replace(/\.json$/, ''))).join('|');
	// « \.json » is the name inside a regular expression.
	const unique = new RegExp(`(?<![A-Za-z0-9_])(${any(own)})(\\\\?)\\.json(?![A-Za-z0-9_])`, 'g');
	// The last folders of a table, in the ways a path is written: a/b, a\\b, 'a', 'b'.
	const tails = folders.map((folder) => folder.split('/').slice(-3));
	const gap = `(?:\\\\{0,2}/|\\\\{1,2}|['"]\\s*,\\s*['"])`;
	const before = [...tails.map((tail) => tail.slice(-1)), ...tails.map((tail) => tail)]
		.map((tail) => tail.map(literal).join(gap))
		.filter((tail) => /hotstrings/.test(tail));
	const packaged = `(?:hotstrings${gap}|(?<![A-Za-z0-9_/\\\\]))tests${gap}common${gap}unit`;
	const qualified = shared.size
		? new RegExp(
				`((?:${[...new Set([...before, packaged])].join('|')})${gap})(${any([...shared])})(\\\\?)\\.json(?![A-Za-z0-9_])`,
				'g'
			)
		: null;
	const bare = shared.size
		? new RegExp(`(?<![A-Za-z0-9_])(${any([...shared])})\\\\?\\.json(?![A-Za-z0-9_])`)
		: null;
	const foreign = shared.size
		? new RegExp(`[A-Za-z0-9_-]${gap}(${any([...shared])})\\\\?\\.json`)
		: null;
	const alone = bare && new RegExp(bare.source, 'g');
	const to = (stem, escape) => renamed(`${stem}.json`).replace(/\./g, `${escape}.`);
	const rewrite = (line, isOwnFile, doubts) => {
		let next = line.replace(unique, (_, stem, escape) => to(stem, escape));
		if (!qualified) return next;
		next = next.replace(qualified, (_, folder, stem, escape) => folder + to(stem, escape));
		if (bare.test(next) && isOwnFile) doubts.push(line.trim());
		return next;
	};
	/** A whole text: a name left alone is a hotstring table's when no other folder is named. */
	return (text, isOwnFile, doubts) => {
		const lines = text.split('\n').map((line, at) => {
			const unsure = [];
			const next = rewrite(line, isOwnFile, unsure);
			for (const one of unsure) doubts.push([at + 1, one]);
			return next;
		});
		if (doubts.length === 0 || lines.some((line) => foreign.test(line))) return lines.join('\n');
		doubts.length = 0;
		return lines.map((line) => line.replace(alone, (_, stem) => to(stem, ''))).join('\n');
	};
}

function main(argv) {
	const apply = argv.includes('--apply');
	if (argv.some((arg) => arg !== '--apply')) throw new Error('the only option is --apply');
	process.chdir(execFileSync('git', ['rev-parse', '--show-toplevel'], { encoding: 'utf8' }).trim());
	if (apply && git('status', '--porcelain', '-uno', '-z').length > 0)
		throw new Error('the tree has changes of its own: commit them first');
	const found = plan(git('ls-files', '-z'));
	if (found.moves.length === 0) {
		console.log('No table to rename: it is done.');
		return;
	}
	fs.writeFileSync(MOVES, found.names.map((name) => `${name}\t${renamed(name)}\n`).join(''));
	const rewrite = rewriter(found);
	const candidates = git('grep', '-lzIE', 'vectors\\\\?\\.json').filter(
		(file) => !HISTORY.test(file) && !path.posix.basename(file).startsWith(OWN)
	);
	const changed = [];
	const before = new Map();
	const originals = new Map();
	const doubts = [];
	for (const file of candidates) {
		const text = fs.readFileSync(file, 'utf8');
		const isOwnFile = /hotstrings/.test(file) || /hotstrings[/\\][^\s"]*vectors/.test(text);
		const unsure = [];
		const next = rewrite(text, isOwnFile && !GENERATED.test(file), unsure);
		for (const [at, line] of unsure) doubts.push(`${file}:${at}: ${line.slice(0, 160)}`);
		if (next === text) continue;
		changed.push(file);
		if (!apply) continue;
		before.set(file, sha256(file));
		originals.set(file, text);
		fs.writeFileSync(file, next);
	}
	const gates = rewritePatterns(apply);
	if (apply) {
		execFileSync(
			process.execPath,
			[
				require.resolve('prettier/bin/prettier.cjs', { paths: [process.cwd()] }),
				...['--write', '--ignore-unknown', '--log-level=warn', ...changed, ...gates]
			],
			{ stdio: 'inherit' }
		);
		restampReadmes(originals);
		carryReviews(before);
		for (const [from, to] of found.moves) execFileSync('git', ['mv', from, to]);
	}
	const verb = apply ? 'renamed' : 'to rename';
	console.log(`${found.moves.length} table(s) ${verb} in: ${found.folders.join(', ')}`);
	console.log(`${changed.length} file(s) ${apply ? 'rewritten' : 'to rewrite'}`);
	console.log(
		`${doubts.length} mention(s) to read by hand:\n${doubts.map((d) => `  ${d}`).join('\n')}`
	);
}

main(process.argv.slice(2));
