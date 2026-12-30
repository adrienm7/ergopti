// tools/maintainer/rename-app-names.cjs

/**
 * ==============================================================================
 * MODULE: Application Name Codemod
 * DESCRIPTION:
 * Gives the application its own name wherever a text, an identifier or an
 * internal variable still calls it by the layout's name. The rules of
 * product-name-occurrences.cjs say what each occurrence means; this command
 * rewrites the ones whose rule names a `step`, one area at a time, so each area
 * is one commit.
 *
 * FEATURES & RATIONALE:
 * 1. It can be replayed: the names it writes are no occurrence any more, so a
 *    second run finds nothing, and a run on a newer tree only takes what that
 *    tree added.
 * 2. A name is one thing in the whole tree. An identifier is renamed at each of
 *    its places or nowhere: one place that keeps it (a pinned binary, a user's
 *    file, the layout) holds back all the others.
 * 3. A name that shipped code writes between quotes can reach a user's disk, a
 *    service or another version. Each one is renamed only once a person listed
 *    it in `reviewed_literals`; a new one is held back and printed.
 * 4. The names of the files stay, but for the folders a step lists: a name that
 *    a tracked file carries is held back, so no text points at a missing file.
 *
 * USAGE:
 *   node rename-app-names.cjs [--step=text] [--apply] [--verbose]
 * rename-app-names.md, in the tooling pages, documents it.
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const path = require('node:path');
const { spawnSync } = require('node:child_process');
const repoPaths = require('../lib/repo-paths.cjs');
const products = require('../lib/product/products.cjs');
const { gitPaths } = require('../lib/host/git-paths.cjs');
const { followDigests } = require('../lib/digest-follow.cjs');
const { restampTranslations } = require('../lib/translation-prints.cjs');
const inventory = require('../audit/product-name-occurrences.cjs');
const rules = require('../audit/product-name-rules.cjs');

/** What each hold-back reason means, as the report prints it. */
const HELD = Object.freeze({
	split: 'another place keeps this name',
	pattern: 'a pattern spells it with an escaped dash, which no rule reads as this name',
	file: 'a tracked file or folder carries this name',
	collision: 'the new name already means something else in one of its files',
	prefix: 'code builds longer names from this one, and one of them is kept',
	unreviewed: 'shipped code writes it between quotes and no one reviewed it',
	string: 'another place reads the same quoted text as something else'
});
/** The reasons a person must read: each asks for a review or an edit by hand. */
const TO_READ = ['prefix', 'unreviewed', 'string'];
/** A name in a Lua pattern or a regular expression, with a mark before its dashes. */
const ESCAPED = /[a-z]\w*(?:[%\\]?-\w+)*[%\\]-\w*(?:[%\\]?-\w+)*/gi;
const QUOTES = '"\'`';

/**
 * The spellings of the application to replace, longest first, each with its new
 * spelling: the retired application names, then the layout's own name.
 * @param {object} manifest The products manifest.
 * @returns {[string, string][]}
 */
function replacements(manifest) {
	const app = manifest.products.app;
	const layout = manifest.products.layout.current;
	const pairs = new Map([
		[layout.display, app.current.display],
		[layout.slug, app.current.slug],
		[layout.slug.toUpperCase(), app.current.env_prefix]
	]);
	for (const former of app.former.filter((entry) => !entry.folder_only))
		for (const [field, value] of Object.entries(former))
			if (typeof app.current[field] === 'string') pairs.set(value, app.current[field]);
	return [...pairs].sort((a, b) => b[0].length - a[0].length);
}

/**
 * The new spelling of the name an occurrence starts with.
 * @param {string} segment The identifier from the hit to its end.
 * @param {[string, string][]} pairs What replacements() answers.
 * @returns {{from: string, to: string}}
 */
function renamed(segment, pairs) {
	const found = pairs.find(([from]) => segment.startsWith(from));
	if (!found) throw new Error(`"${segment}" starts with no spelling of the application.`);
	return { from: found[0], to: found[1] };
}

/** The names that patterns spell with an escaped dash, each with one place. */
function patternNames(texts, layout) {
	const names = new Map();
	for (const [file, text] of texts)
		for (const { 0: spelled, index } of text.matchAll(ESCAPED)) {
			const at = spelled.toLowerCase().indexOf(layout);
			if (at === -1) continue;
			const lineNo = text.slice(0, index).split('\n').length;
			names.set(spelled.slice(at).replace(/[%\\]/g, ''), { file, lineNo });
		}
	return names;
}

/**
 * The quoted string of one line that holds a hit.
 * @param {string} text The file.
 * @param {number} index Where the hit starts.
 * @returns {{text: string, at: number}|null} What is between the quotes and where the hit is in it,
 *   or null outside a string.
 */
function quotedText(text, index) {
	const start = text.lastIndexOf('\n', index) + 1;
	let open = null;
	let from = start;
	for (let at = start; at < index; at++) {
		const char = text[at];
		if (char === '\\') at++;
		else if (open ? char === open : QUOTES.includes(char)) {
			open = open ? null : char;
			from = at + 1;
		}
	}
	if (open === null) return null;
	let end = index;
	while (end < text.length && text[end] !== open && text[end] !== '\n')
		end += text[end] === '\\' ? 2 : 1;
	return { text: text.slice(from, end), at: index - from };
}

/** A quoted text with the place of the name in it: one text can hold both meanings. */
function stringKey({ text, at }) {
	return `${text} @${at}`;
}

/**
 * The quoted texts that one place takes for the application and another does
 * not. A program compares such texts (a title and its test), so a step that
 * judges each place alone would rename one half.
 * @param {{hit: object, rule: object|null}[]} all Every occurrence.
 * @param {{compiled: object, texts: Map<string, string>}} world
 * @returns {Map<string, {reason: string, places: string[]}>} By stringKey().
 */
function splitStrings(all, { compiled, texts }) {
	const strings = new Map();
	for (const { hit, rule } of all) {
		// A record told by its path quotes the past and compares with nothing.
		if (rule && rule.record && !rule.segment) continue;
		const string = quotedText(texts.get(hit.file), hit.index);
		// The bare name has both meanings by nature: the rules alone judge it.
		if (string === null || string.text.trim() === hit.segment) continue;
		const key = stringKey(string);
		const entry = strings.get(key) || { taken: [], kept: [] };
		const taken = Boolean(rule && rule.step && compiled.byPlace.has(rule.step));
		(taken ? entry.taken : entry.kept).push(`${hit.file}:${hit.lineNo}`);
		strings.set(key, entry);
	}
	return new Map(
		[...strings]
			.filter(([, { taken, kept }]) => taken.length && kept.length)
			.map(([key, { kept }]) => [key, { reason: 'string', places: kept }])
	);
}

/**
 * Every occurrence of the tree with its rule, by file.
 * @param {object} compiled The compiled rules.
 * @param {string} root The checkout read.
 * @returns {{hit: object, rule: object|null}[]}
 */
function collect(compiled, root) {
	const all = [];
	inventory.scan(compiled, (hit, rule) => all.push({ hit, rule }), root);
	return all;
}

/**
 * Every name of the tree with the places that rename it and those that keep it.
 * @param {{hit: object, rule: object|null}[]} all Every occurrence.
 * @param {Set<string>} byPlace The steps that judge each place alone.
 * @returns {Map<string, {taken: object[], kept: object[], identifier: boolean}>}
 */
function namePlaces(all, byPlace) {
	const names = new Map();
	for (const { hit, rule } of all) {
		if (rule && rule.record) continue;
		// The name from the hit on: `_ErgoptiX`, `kErgoptiX` and `\nergoptiX` hold the
		// same one as `ErgoptiX`, and a step renames it in all of them or in none.
		const entry = names.get(hit.segment) || { taken: [], kept: [], identifier: false };
		const step = rule && rule.step;
		(step ? entry.taken : entry.kept).push(hit);
		// A sentence never decides for an identifier of the same spelling.
		if (step && !byPlace.has(step)) entry.identifier = true;
		names.set(hit.segment, entry);
	}
	return names;
}

/** The places whose file already uses the new spelling of a name. */
function clashes(name, taken, { pairs, texts }) {
	const { from, to } = renamed(name, pairs);
	const target = rules.escapeRegExp(to + name.slice(from.length));
	const used = new RegExp(`(?<![\\w-])${target}(?![\\w-])`, 'u');
	return taken.filter((hit) => used.test(texts.get(hit.file)));
}

/** The places where shipped code quotes a name that no person reviewed. */
function unreviewedPlaces(name, taken, { compiled, texts }) {
	if (compiled.reviewed.some((re) => re.test(name))) return [];
	const matching = (list, file) => list.some((re) => re.test(file));
	return taken.filter(
		(hit) =>
			matching(compiled.shipped, hit.file) &&
			!matching(compiled.shippedNot, hit.file) &&
			quotedText(texts.get(hit.file), hit.index) !== null
	);
}

/**
 * Why one name stays, with the places that say so; the first reason wins.
 * @returns {[string, object[]]|null} Null when the name is free to change.
 */
function holdReason(name, { taken, kept }, world) {
	if (kept.length) return ['split', kept];
	if (world.patterns.has(name)) return ['pattern', [world.patterns.get(name)]];
	if (world.carried.has(name)) return ['file', taken];
	const clash = clashes(name, taken, world);
	if (clash.length) return ['collision', clash];
	const unreviewed = unreviewedPlaces(name, taken, world);
	return unreviewed.length ? ['unreviewed', unreviewed] : null;
}

/** The parts of the tracked paths, with and without their extension. */
function carriedNames(tracked) {
	const parts = new Set(tracked.flatMap((file) => file.split('/')));
	return new Set([...parts, ...[...parts].map((part) => part.replace(/\.[^.]*$/, ''))]);
}

/**
 * The names that stay as they are in this run, each with its reason.
 * @param {{hit: object, rule: object|null}[]} all Every occurrence.
 * @param {{compiled: object, pairs: [string, string][], texts: Map<string, string>, tracked: string[]}} input
 * @returns {Map<string, {reason: string, places: string[]}>}
 */
function heldBack(all, { compiled, pairs, texts, tracked }) {
	const places = namePlaces(all, compiled.byPlace);
	const patterns = patternNames(texts, pairs.at(-1)[0].toLowerCase());
	const world = { compiled, pairs, texts, patterns, carried: carriedNames(tracked) };
	const held = new Map();
	const hold = (name, reason, hits) =>
		held.set(name, { reason, places: hits.map((hit) => `${hit.file}:${hit.lineNo}`) });
	const wanted = [...places].filter(([, { taken, identifier }]) => identifier && taken.length);
	for (const [name, entry] of wanted) {
		const found = holdReason(name, entry, world);
		if (found) hold(name, ...found);
	}
	// `"NAME_" .. key` builds names this command cannot read: the prefix follows
	// the names it can build, and stays when one of them stays.
	const keeps = [...places].filter(([name, entry]) => entry.kept.length || held.has(name));
	for (const [name] of wanted.filter(([key]) => /[_-]$/.test(key) && !held.has(key))) {
		const built = keeps.find(([kept]) => kept.length > name.length && kept.startsWith(name));
		if (built) hold(name, 'prefix', [...built[1].kept, ...built[1].taken].slice(0, 1));
	}
	return held;
}

/** The steps of the rules that a run takes: those asked for, or all. */
function wantedSteps(raw, asked) {
	const known = raw.steps.map((step) => step.id);
	const unknown = asked.find((step) => !known.includes(step));
	if (unknown !== undefined)
		throw new Error(`Unknown step "${unknown}". The steps are ${known.join(', ')}.`);
	return raw.steps.filter((step) => !asked.length || asked.includes(step.id));
}

/** The title and the rule lines of a section banner, as the convention lint reads them. */
const BANNER_TITLE = /^(?:;|---?) ={5,7} .+ ={5,7}$/;
const BANNER_RULE = /^(?:;|---?) =+$/;

/**
 * Gives the rule lines of each renamed section title the new length of that title.
 * @param {string} before The text before the renames.
 * @param {string} after The text after them, with the same lines.
 * @returns {string}
 */
function fitBanners(before, after) {
	const old = before.split('\n');
	const lines = after.split('\n');
	for (const [at, title] of lines.entries()) {
		if (title.length === old[at].length || !BANNER_TITLE.test(title)) continue;
		for (const step of [-1, 1])
			for (let k = at + step; BANNER_RULE.test(lines[k] ?? ''); k += step)
				lines[k] = lines[k].replace(/=+$/, '').padEnd(title.length, '=');
	}
	return lines.join('\n');
}

/**
 * The texts with every given hit under its new spelling.
 * @param {object[]} hits
 * @param {Map<string, string>} originals
 * @param {[string, string][]} pairs What replacements() answers.
 * @returns {Map<string, string>} The changed files only.
 */
function rewrite(hits, originals, pairs) {
	const texts = new Map();
	// From the end, so an earlier hit of the same file keeps its index.
	for (const hit of [...hits].sort((a, b) => b.index - a.index)) {
		const { from, to } = renamed(hit.segment, pairs);
		const text = texts.get(hit.file) ?? originals.get(hit.file);
		texts.set(hit.file, text.slice(0, hit.index) + to + text.slice(hit.index + from.length));
	}
	for (const [file, text] of texts) texts.set(file, fitBanners(originals.get(file), text));
	return texts;
}

/**
 * Computes the renamed texts without touching the disk.
 * @param {{root?: string, steps?: string[], raw: object, manifest?: object}} input The checkout, the
 *   steps taken (all when empty), the parsed rules and the products manifest.
 * @returns {{texts: Map<string, string>, counts: Record<string, number>,
 *   held: Map<string, {reason: string, places: string[]}>, moves: Map<string, string>}}
 */
function plan({ root = repoPaths.REPO_ROOT, steps = [], raw, manifest = products.manifest }) {
	const compiled = rules.compileRules(raw, manifest);
	const wanted = wantedSteps(raw, steps);
	const pairs = replacements(manifest);
	const originals = new Map();
	const all = collect(compiled, root);
	for (const { hit } of all)
		if (!originals.has(hit.file))
			originals.set(hit.file, fs.readFileSync(path.join(root, hit.file), 'utf8'));
	const tracked = gitPaths(root, ['ls-files', '-z']);
	const held = heldBack(all, { compiled, pairs, texts: originals, tracked });
	const strings = splitStrings(all, { compiled, texts: originals });
	const chosen = new Set(wanted.map((step) => step.id));
	const stays = ({ hit, rule }) => {
		if (!compiled.byPlace.has(rule.step)) return held.has(hit.segment);
		const string = quotedText(originals.get(hit.file), hit.index);
		return string !== null && strings.has(stringKey(string));
	};
	const taken = all.filter((entry) => entry.rule && chosen.has(entry.rule.step) && !stays(entry));
	const counts = {};
	for (const { rule } of taken) counts[rule.step] = (counts[rule.step] || 0) + 1;
	const texts = rewrite(
		taken.map(({ hit }) => hit),
		originals,
		pairs
	);
	for (const [key, entry] of strings) held.set(key, entry);
	return { texts, originals, counts, held, moves: folderMoves(wanted, pairs, tracked, root) };
}

/**
 * The folders a step renames, from their path in the rules.
 * @returns {Map<string, string>} The new path of each folder that exists.
 */
function folderMoves(steps, pairs, tracked, root) {
	const moves = new Map();
	for (const folder of steps.flatMap((step) => step.folders || [])) {
		const from = rules.expandPath(folder);
		if (!tracked.some((file) => file.startsWith(`${from}/`))) continue;
		const base = path.posix.basename(from);
		const { from: old, to } = renamed(base, pairs);
		const target = path.posix.join(path.posix.dirname(from), to + base.slice(old.length));
		if (fs.existsSync(path.join(root, target)))
			throw new Error(`${from} and ${target} both exist: one of them must go first.`);
		moves.set(from, target);
	}
	return moves;
}

/**
 * The texts of the tree that can pin a rewritten file by its digest or its print.
 * The rewritten files match too: Git refuses a search that finds nothing.
 */
function pinHolders(root, names) {
	const holders = new Map();
	const pattern = ['[0-9a-fA-F]{64}', 'translates: ', ...names].join('|');
	const files = gitPaths(root, ['grep', '-z', '-l', '-I', '-i', '-E', '-e', pattern]);
	for (const file of files) holders.set(file, fs.readFileSync(path.join(root, file), 'utf8'));
	return holders;
}

/**
 * Prints what a run renames and what it leaves.
 * @param {ReturnType<typeof plan>} result
 * @param {boolean} verbose Whether every name held back is printed.
 */
function report({ texts, counts, held, moves }, verbose) {
	for (const [step, count] of Object.entries(counts)) console.log(`  ${step}: ${count} names`);
	console.log(`  files: ${texts.size}`);
	for (const [from, to] of moves) console.log(`  ${from} -> ${to}`);
	for (const [reason, meaning] of Object.entries(HELD)) {
		const names = [...held].filter(([, entry]) => entry.reason === reason);
		if (!names.length) continue;
		console.log(`Held back, ${meaning}: ${names.length}`);
		if (verbose || TO_READ.includes(reason))
			for (const [name, { places }] of names) console.log(`  ${name}\t${places[0]}`);
	}
}

/** Writes the renamed texts, then moves the folders. */
function apply({ texts, moves }, root) {
	for (const [file, text] of texts) fs.writeFileSync(path.join(root, file), text);
	for (const [from, to] of moves) {
		const moved = spawnSync('git', ['mv', '--', from, to], { cwd: root, encoding: 'utf8' });
		if (moved.error) throw moved.error;
		if (moved.status !== 0) throw new Error(`git mv ${from} failed: ${moved.stderr}`);
	}
}

/** The steps and the flags of a command line. */
function parseArguments(argv) {
	const steps = [];
	const flags = new Set();
	for (const arg of argv) {
		if (arg.startsWith('--step=')) steps.push(arg.slice('--step='.length));
		else if (arg === '--apply' || arg === '--verbose') flags.add(arg);
		else throw new Error(`Unknown argument ${arg}.`);
	}
	return { steps, flags };
}

/**
 * Runs one command line.
 * @param {string[]} argv Arguments after the script.
 * @param {{root?: string}} [input] The checkout read and written.
 */
function main(argv, { root = repoPaths.REPO_ROOT } = {}) {
	const { steps, flags } = parseArguments(argv);
	const raw = rules.readRules(root);
	const result = plan({ root, steps, raw });
	console.log(flags.has('--apply') ? 'Renaming:' : 'Dry run (add --apply to act):');
	if (result.texts.size) {
		const originals = new Map([
			...pinHolders(root, [products.name('layout', 'slug')]),
			...result.originals
		]);
		restampTranslations(result.texts, originals);
		followDigests(result.texts, originals);
	}
	report(result, flags.has('--verbose'));
	if (!flags.has('--apply') || !(result.texts.size || result.moves.size)) return;
	apply(result, root);
	console.log('Then: npm run gen, npm run format, and the gates of verify-change.');
	for (const { subject } of wantedSteps(raw, steps)) console.log(`Commit subject: ${subject}`);
}

if (require.main === module) {
	try {
		main(process.argv.slice(2));
	} catch (error) {
		console.error(`rename-app-names: ${error.message}`);
		process.exitCode = 1;
	}
}

module.exports = { HELD, main, plan, quotedText, replacements };
