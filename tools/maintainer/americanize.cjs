// tools/maintainer/americanize.cjs

/**
 * ==============================================================================
 * MODULE: American English Codemod
 * DESCRIPTION:
 * Rewrites the British spellings of the whole tree in one replayable change:
 * comments, documents, sentences of the code, names, one-word variables and file
 * names, each class apart. It commits nothing. Dry run by default.
 *
 * FEATURES & RATIONALE:
 * 1. Every decision comes from the tracked tree and {tools.lint}/american-english.toml,
 *    so the same command gives the same kind of change on any later tree, and
 *    nothing on a second run.
 * 2. A name is one name everywhere: it is respelled in every file or in none. It
 *    stays when a file of [names.held_by] holds it, when [names.kept] lists it, or
 *    when its American form already means something else beside it.
 * 3. A test or a mutation list quotes code and logs. A quotation follows the line it
 *    comes from; one no line explains is left as written and reported.
 * 4. The digests, the translation prints and the ratchet baselines that point at a
 *    rewritten or moved file follow it (the libraries of rename-product.cjs).
 *
 * USAGE:
 *   node americanize.cjs [--class=<a,b>] [--area=<path prefix>] [--report=<file>] [--apply | --check]
 * Classes: comments, documents, sentences, names, variables, files. --area limits the
 * comments and documents, which stand alone; the other classes cross the areas.
 * --check changes nothing and fails while something is left to respell.
 * {docs}/tooling/americanize.md documents it.
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const path = require('node:path');
const { spawnSync } = require('node:child_process');
const Moves = require('../lib/americanize/moves.cjs');
const {
	ahkCollisions,
	chooseNames,
	comparedNames,
	freeWords
} = require('../lib/americanize/names.cjs');
const { factsOf } = require('../lib/americanize/facts.cjs');
const {
	applyEdits,
	changedLines,
	inOrder,
	quotationEdits
} = require('../lib/americanize/quotations.cjs');
const { isCode, isProduct, readTree } = require('../lib/americanize/surfaces.cjs');
const { followDigests } = require('../lib/digest-follow.cjs');
const { britishNames } = require('../lib/english-names.cjs');
const { readText } = require('../lib/quality/literal-ratchet.cjs');
const repoPaths = require('../lib/repo-paths.cjs');
const { restampTranslations } = require('../lib/translation-prints.cjs');

const CLASSES = ['comments', 'documents', 'sentences', 'names', 'variables', 'files'];

/** Parses the command line. */
function parseArgs(argv) {
	const options = { classes: CLASSES, area: '', report: null, apply: false, check: false };
	for (const argument of argv) {
		const [, flag, value] = /^--([a-z]+)(?:=(.+))?$/.exec(argument) ?? [];
		if (flag === 'apply') options.apply = true;
		else if (flag === 'check') options.check = true;
		else if (flag === 'class' && value) options.classes = value.split(',');
		else if (flag === 'area' && value) options.area = value;
		else if (flag === 'report' && value) options.report = value;
		else throw new Error(`${argument} is no usage`);
	}
	const unknown = options.classes.find((name) => !CLASSES.includes(name));
	if (unknown) throw new Error(`${unknown} is no class (${CLASSES.join(', ')})`);
	return options;
}

/** The edits of the one-word variables of a file, unless the word is free everywhere. */
function variableEdits(file, { variables }, { free, taken }) {
	const stays = (word) => free.has(word) || (file.endsWith('.ahk') && taken.has(word));
	return variables
		.filter(({ name }) => !stays(name.toLowerCase()))
		.map(({ index, name, american, shorthand }) => ({
			index,
			from: name,
			to: shorthand ? `${name}: ${american}` : american,
			class: 'variables'
		}));
}

/** The edits of one file, before its quotations. */
function ownEdits(file, text, fact, { wants, renamed, free, taken, folders }) {
	const own = fact.prose.filter((edit) => wants(edit.class));
	for (const { index, name } of renamed.size ? britishNames(text) : [])
		if (renamed.has(name)) own.push({ index, from: name, to: renamed.get(name), class: 'names' });
	if (isCode(file))
		for (const { index, name, american } of fact.words)
			if (free.has(name.toLowerCase()))
				own.push({ index, from: name, to: american, class: 'names' });
	if (wants('variables')) own.push(...variableEdits(file, fact, { free, taken }));
	own.push(...Moves.folderEdits(text, folders));
	return inOrder(own);
}

/** Plans the whole change without touching the tree. */
async function plan(options) {
	const { files, texts, compared } = readTree();
	return decide(options, { files, texts, compared, facts: await factsOf(texts) });
}

/**
 * Decides every edit and move of a tree already read.
 * @param {{classes: string[], area: string}} options
 * @param {object} tree files, texts and compared (see readTree), facts (see readFacts)
 */
function decide(options, { files, texts, compared = new Map(), facts }) {
	const wants = (name) => options.classes.includes(name);
	const moves = wants('files') ? Moves.planMoves(files) : new Map();
	const stems = Moves.stemsOf(moves);
	// Without the class « files », every file keeps its name and the code that spells it.
	const staying = Moves.stayingStems(files, moves, stems);
	const comparing = comparedNames(compared);
	const free = wants('names') ? freeWords(facts, comparing) : new Set();
	const { renamed, kept } =
		wants('names') || wants('files')
			? chooseNames(facts, { texts, stems, staying, comparing, free }, wants('names'))
			: { renamed: new Map(), kept: new Map() };
	const choice = {
		wants,
		renamed,
		free,
		taken: ahkCollisions(facts),
		folders: Moves.oneWordFolders(moves)
	};
	const edits = new Map();
	for (const [file, fact] of facts)
		if (file.startsWith(options.area))
			edits.set(file, ownEdits(file, texts.get(file), fact, choice));
	const left = [];
	const crossing = ['sentences', 'names', 'variables'].some(wants);
	const lines = crossing ? changedLines(texts, edits) : null;
	const result = new Map();
	for (const [file, own] of edits) {
		if (crossing && !isProduct(file)) {
			const quoted = quotationEdits(facts.get(file).quoted, own, lines);
			for (const piece of quoted.left) left.push({ file, piece });
			own.splice(0, own.length, ...inOrder([...own, ...quoted.edits]));
		}
		if (own.length) result.set(file, applyEdits(texts.get(file), own));
	}
	restampTranslations(result, texts);
	// A planted file or a corpus keeps its words, not the digest of a file that changed.
	followDigests(result, new Map([...texts, ...compared]));
	return { edits, free, kept, left, moves, renamed, texts: result };
}

/** Runs git at the root and returns its output. */
function git(...command) {
	const run = spawnSync('git', command, {
		cwd: repoPaths.REPO_ROOT,
		encoding: 'utf8',
		maxBuffer: 1 << 28
	});
	if (run.status !== 0) throw new Error(`git ${command[0]} failed: ${run.stderr}`);
	return run.stdout;
}

/** Writes the change in a clean tree; stages and commits nothing but the moves. */
function apply({ moves, texts }) {
	if (git('status', '--porcelain').trim()) throw new Error('commit or discard your changes first');
	const at = (file) => path.join(repoPaths.REPO_ROOT, file);
	for (const [file, { to }] of moves)
		if (fs.existsSync(at(to)))
			throw new Error(`${to} already exists, ${file} cannot take its name`);
	for (const [file, text] of texts) {
		if (/\r|\u00E2\u20AC/.test(text) && !/\r|\u00E2\u20AC/.test(readText(file)))
			throw new Error(`${file}: the rewrite would damage the text`);
		fs.writeFileSync(at(file), text, 'utf8');
	}
	Moves.movedBaselines(moves);
	Moves.movedCheckReads(moves);
	for (const [file, { to }] of moves) {
		fs.mkdirSync(path.dirname(at(to)), { recursive: true });
		git('mv', '--', file, to);
	}
}

/** Prints the counts by class. */
function summary({ edits, kept, left, moves, renamed, texts }) {
	const counts = {};
	for (const found of edits.values())
		for (const edit of found) counts[edit.class] = (counts[edit.class] ?? 0) + 1;
	for (const [name, count] of Object.entries(counts).sort()) console.log(`  ${name}: ${count}`);
	console.log(`  distinct names respelled: ${renamed.size}, kept: ${kept.size}`);
	console.log(`  files moved: ${moves.size}, files rewritten: ${texts.size}`);
	console.log(`  quotations no line explains: ${left.length}`);
}

async function main(argv) {
	const options = parseArgs(argv);
	const planned = await plan(options);
	console.log(options.apply ? 'americanize:' : 'americanize (dry run, --apply writes it):');
	summary(planned);
	if (options.report)
		fs.writeFileSync(
			options.report,
			`${JSON.stringify(
				{
					renamed: Object.fromEntries(planned.renamed),
					words: [...planned.free].sort(),
					kept: Object.fromEntries(planned.kept),
					moves: Object.fromEntries([...planned.moves].map(([file, { to }]) => [file, to])),
					left: planned.left
				},
				null,
				'\t'
			)}\n`
		);
	if (options.apply) apply(planned);
	if (options.check && (planned.texts.size > 0 || planned.moves.size > 0))
		throw new Error('British spellings are left: --apply rewrites them, --report lists them');
}

if (require.main === module)
	main(process.argv.slice(2)).catch((error) => {
		console.error(`americanize: ${error.message}`);
		process.exitCode = 1;
	});

module.exports = { CLASSES, decide, parseArgs };
