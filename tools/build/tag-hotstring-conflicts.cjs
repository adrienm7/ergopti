// tools/build/tag-hotstring-conflicts.cjs

/**
 * ==============================================================================
 * MODULE: Hotstring Language Conflict Tagger
 * DESCRIPTION:
 * Computes the `conflicts` tag of every bundled hotstring entry and writes it
 * into the catalogue, or checks that the committed tags are current (--check).
 * A tag lists the languages in which typing a word would fire the entry: the
 * French circumflex rule `diner` → `dîner` conflicts with English « diner ».
 * The drivers drop an entry whose tag meets the languages the user also types
 * (`hotstrings.typed_languages`, per application in
 * `hotstrings.typed_languages_apps`), so a missing tag lets a correction break
 * a word of another language and a stale one hides a correction for nothing.
 *
 * THE RULE (where in a word the entry can fire):
 *   - end character, word start only: the trigger is a whole word;
 *   - end character, anywhere: a word ends with the trigger;
 *   - automatic, word start only: a word starts with the trigger;
 *   - automatic, anywhere: a word contains the trigger.
 * Triggers are compared lowercased, NFC, with ’ read as '. A trigger whose case
 * is neither lower, upper nor title case (`OUi`) is never a word, and an entry
 * whose output is its own trigger (an identity mask that stops a shorter rule)
 * is never tagged: dropping the mask would let the rule it masks fire. A
 * language pack is never tagged with its own language, which it is written for.
 *
 * Word lists: tools/data/wordlists/sources.json, pinned by SHA-256, so the CI
 * gate (tools/test/test-hotstring-conflicts.cjs) never needs the network.
 *
 * USAGE:
 *     node tools/build/tag-hotstring-conflicts.cjs           write the tags
 *     node tools/build/tag-hotstring-conflicts.cjs --check   fail on a stale tag
 * Rerun it after any catalogue edit (a rebase that moves entries included).
 * ==============================================================================
 */

'use strict';

const crypto = require('crypto');
const fs = require('fs');
const path = require('path');
const { parse } = require('smol-toml');
const { LEAF } = require('../lib/_generated/config_keys.cjs');

const repoPaths = require('../lib/repo-paths.cjs');
const catalogue = require('../lib/hotstring-catalogue.cjs');

const ROOT = repoPaths.REPO_ROOT;
const SHARED = path.join(ROOT, 'apps', 'ergoptia', 'src', '_shared');
const CATALOGUE = catalogue.COMMON_DIR;
const REGISTRY = path.join(ROOT, 'packages', 'layout', 'layouts', 'catalog', 'common');
const LOCALE_NAMES = path.join(SHARED, 'core', 'i18n', 'data', 'locale_names.json');
const SOURCES = path.join(ROOT, 'tools', 'data', 'wordlists', 'sources.json');
const MANIFEST = path.join(SHARED, 'settings', 'data', 'features', 'manifest.toml');

// Catalogue files that hold no [[section]] entries.
const NOT_ENTRY_FILES = new Set(['_index.toml', 'defaults.toml']);
const ARRAY_HEADER = /^\[\[([^[\]]+)\]\]\s*$/;
const TABLE_HEADER = /^\[[^[]/;
const ENTRY_LINE = /^("(?:[^"\\]|\\.)*")\s*=\s*(\{.*\})\s*$/;
// The canonical spelling: the last member, codes sorted, one space after commas.
const CONFLICTS_TAIL = /,\s*conflicts\s*=\s*\[([^\]]*)\]\s*\}$/;
const CONFLICTS_ANYWHERE = /(^|[{,])\s*conflicts\s*=/;
const WORD_MARKERS = /[%!+]+$/;

/**
 * The closed set of language codes a tag may hold: the shipped locales.
 * @returns {Set<string>} Locale codes.
 */
function knownLanguages() {
	return new Set(Object.keys(JSON.parse(fs.readFileSync(LOCALE_NAMES, 'utf8')).locales));
}

/**
 * Folds a text for comparison with a word list.
 * @param {string} text Trigger or word.
 * @returns {string} Lowercased NFC text with typographic apostrophes as '.
 */
function fold(text) {
	// Most words are ASCII; normalising 250,000 of them dominated the run.
	if (/^[\x20-\x7e]*$/.test(text)) return text.toLowerCase();
	return text.normalize('NFC').toLowerCase().replace(/[’ʼ]/g, "'");
}

/**
 * Reads one word list into the three lookups the rule needs.
 * @param {{language: string, path: string, format: string, sha256: string}} source List entry.
 * @returns {{words: Set<string>, sorted: string[], reversed: string[], joined: string}} Lookups.
 */
function readWordList(source) {
	// A list names its file as a template of the paths manifest ({corpus}/...).
	const bytes = fs.readFileSync(path.join(ROOT, repoPaths.expand(source.path)));
	const digest = crypto.createHash('sha256').update(bytes).digest('hex');
	if (digest !== source.sha256) {
		throw new Error(`${source.path}: SHA-256 ${digest} differs from sources.json`);
	}
	const words = new Set();
	for (const raw of bytes.toString('utf8').split('\n')) {
		const line = raw.trim();
		if (!line) continue;
		let word;
		if (source.format === 'words') word = line.replace(WORD_MARKERS, '');
		else if (source.format === 'counted') word = line.split(' ')[0];
		else throw new Error(`${source.path}: unknown format ${source.format}`);
		if (word) words.add(fold(word));
	}
	const sorted = [...words].sort();
	const reversed = sorted.map((w) => [...w].reverse().join('')).sort();
	// One newline-joined text answers « some word contains » with one native search.
	return { words, sorted, reversed, joined: sorted.join('\n') };
}

/**
 * Loads every word list of sources.json, keyed by language code.
 * @param {Set<string>} languages Allowed codes.
 * @returns {Map<string, object>} Language → lookups.
 */
function loadWordLists(languages) {
	const lists = new Map();
	for (const source of JSON.parse(fs.readFileSync(SOURCES, 'utf8')).lists) {
		if (!languages.has(source.language)) {
			throw new Error(`sources.json: ${source.language} is not a shipped locale`);
		}
		if (lists.has(source.language))
			throw new Error(`sources.json: two lists for ${source.language}`);
		lists.set(source.language, readWordList(source));
	}
	// The setting offers exactly the languages a tag can name.
	const rows = parse(fs.readFileSync(MANIFEST, 'utf8')).features.hotstrings;
	const offered = rows.find((row) => row.id === LEAF.TYPED_LANGUAGES)?.enum_values ?? [];
	if ([...lists.keys()].sort().join(',') !== [...offered].sort().join(',')) {
		throw new Error(
			`hotstrings.typed_languages offers ${offered.join(', ')} but the word lists are ${[...lists.keys()].join(', ')}`
		);
	}
	return lists;
}

/**
 * The word list of one language, as sources.json pins it.
 * @param {string} language Locale code.
 * @returns {object} Lookups as readWordList returns them.
 * @throws {Error} When no list is declared for the language.
 */
function wordList(language) {
	const { lists } = JSON.parse(fs.readFileSync(SOURCES, 'utf8'));
	const source = lists.find((entry) => entry.language === language);
	if (!source) throw new Error(`sources.json: no word list for ${language}`);
	return readWordList(source);
}

/**
 * Whether some string of a sorted array starts with a prefix.
 * @param {string[]} sorted Sorted strings.
 * @param {string} prefix Prefix.
 * @returns {boolean} True when one does.
 */
function hasPrefix(sorted, prefix) {
	let lo = 0;
	let hi = sorted.length;
	while (lo < hi) {
		const mid = (lo + hi) >> 1;
		if (sorted[mid] < prefix) lo = mid + 1;
		else hi = mid;
	}
	return lo < sorted.length && sorted[lo].startsWith(prefix);
}

/**
 * Whether a trigger's case can be a word's: lower, upper or title case.
 * @param {string} trigger Trigger as written.
 * @returns {boolean} False for a mixed case such as `OUi`.
 */
function caseCanBeWord(trigger) {
	const lower = trigger.toLowerCase();
	if (trigger === lower || trigger === trigger.toUpperCase()) return true;
	const chars = [...trigger];
	return (
		chars[0] !== chars[0].toLowerCase() &&
		chars.slice(1).join('') === chars.slice(1).join('').toLowerCase()
	);
}

/**
 * Whether typing one language's words can fire an entry.
 * @param {{trigger: string, output: string, auto: boolean, word: boolean}} entry Entry.
 * @param {{words: Set<string>, sorted: string[], reversed: string[]}} list Word list.
 * @returns {boolean} True when a word of the list fires it.
 */
function firesInLanguage(entry, list) {
	if (!caseCanBeWord(entry.trigger)) return false;
	const trigger = fold(entry.trigger);
	if (!trigger || fold(entry.output) === trigger) return false;
	if (!entry.auto && entry.word) return list.words.has(trigger);
	if (!entry.auto) return hasPrefix(list.reversed, [...trigger].reverse().join(''));
	if (entry.word) return hasPrefix(list.sorted, trigger);
	return list.joined.includes(trigger);
}

/**
 * Computes an entry's tag.
 * @param {object} entry Entry fields (trigger, output, auto, word).
 * @param {string|null} ownLanguage The pack's language, never tagged.
 * @param {Map<string, object>} lists Word lists by language.
 * @returns {string[]} Sorted language codes.
 */
function computeConflicts(entry, ownLanguage, lists) {
	const codes = [];
	for (const [language, list] of lists) {
		if (language !== ownLanguage && firesInLanguage(entry, list)) codes.push(language);
	}
	return codes.sort();
}

/**
 * Lists every bundled hotstring file with the language it is written for.
 * @returns {{file: string, language: string|null}[]} Files in a stable order.
 */
function catalogueFiles() {
	const index = parse(fs.readFileSync(path.join(CATALOGUE, '_index.toml'), 'utf8'));
	const packs = index.languages ?? {};
	const languageOfGroup = (group) => {
		for (const id of packs.order ?? []) {
			if (group.startsWith(`${id}_`)) return packs[id].locale;
		}
		return null;
	};
	const files = [];
	for (const name of fs.readdirSync(CATALOGUE).sort()) {
		if (name.endsWith('.toml') && !NOT_ENTRY_FILES.has(name)) {
			files.push({ file: path.join(CATALOGUE, name), language: null });
		}
	}
	for (const id of packs.order ?? []) {
		const folder = catalogue.packDir(id);
		for (const name of fs.readdirSync(folder).sort()) {
			if (name.endsWith('.toml'))
				files.push({ file: path.join(folder, name), language: packs[id].locale });
		}
	}
	for (const extension of fs.readdirSync(REGISTRY).sort()) {
		const manifestPath = path.join(REGISTRY, extension, 'manifest.toml');
		if (!fs.existsSync(manifestPath)) continue;
		const bindings =
			parse(fs.readFileSync(manifestPath, 'utf8')).extension?.hotstring_bindings ?? {};
		for (const stem of Object.keys(bindings).sort()) {
			const file = path.join(REGISTRY, extension, 'hotstrings', `${stem}.toml`);
			if (fs.existsSync(file))
				files.push({ file, language: languageOfGroup(bindings[stem].category) });
		}
	}
	return files;
}

/**
 * Renders a tag the way the catalogue writes it.
 * @param {string[]} codes Sorted codes.
 * @returns {string} `conflicts = ["de", "en"]`.
 */
function renderConflicts(codes) {
	return `conflicts = [${codes.map((c) => `"${c}"`).join(', ')}]`;
}

/**
 * Validates and rewrites one hotstring file.
 * @param {string} text File content.
 * @param {string|null} ownLanguage The pack's language.
 * @param {Map<string, object>} lists Word lists.
 * @param {Set<string>} languages Allowed codes.
 * @param {string} label File label for messages.
 * @returns {{text: string, problems: string[], tags: Map<string, number>}} Result.
 */
function tagText(text, ownLanguage, lists, languages, label) {
	const problems = [];
	const tags = new Map();
	const lines = text.split('\n');
	let inEntries = false;
	for (let i = 0; i < lines.length; i++) {
		const line = lines[i];
		if (ARRAY_HEADER.test(line)) {
			inEntries = true;
			continue;
		}
		if (TABLE_HEADER.test(line)) {
			inEntries = false;
			continue;
		}
		if (!inEntries) continue;
		const match = ENTRY_LINE.exec(line);
		if (!match) continue;
		const where = `${label}:${i + 1}`;
		const value = parse(`x = ${match[2]}`).x;
		const trigger = parse(`x = ${match[1]}`).x;
		let body = match[2];
		if (value.conflicts !== undefined) {
			const tail = CONFLICTS_TAIL.exec(body);
			if (!tail) {
				problems.push(`${where}: conflicts must be the last member of ${trigger}`);
				continue;
			}
			const written = value.conflicts;
			const bad = written.filter((c) => typeof c !== 'string' || !languages.has(c));
			if (bad.length || written.length === 0)
				problems.push(`${where}: invalid conflicts ${JSON.stringify(written)}`);
			body = body.slice(0, tail.index) + ' }';
		} else if (CONFLICTS_ANYWHERE.test(body.replace(/"(?:[^"\\]|\\.)*"/g, '""'))) {
			problems.push(`${where}: unreadable conflicts on ${trigger}`);
			continue;
		}
		const codes = computeConflicts(
			{
				trigger,
				output: value.output ?? '',
				auto: value.auto_expand === true,
				word: value.is_word === true
			},
			ownLanguage,
			lists
		);
		for (const code of codes) tags.set(code, (tags.get(code) ?? 0) + 1);
		const next = codes.length ? `${body.replace(/\s*\}$/, '')}, ${renderConflicts(codes)} }` : body;
		const rewritten = `${match[1]} = ${next}`;
		if (rewritten !== line) {
			problems.push(`${where}: ${trigger} should be tagged ${JSON.stringify(codes)}`);
			lines[i] = rewritten;
		}
	}
	return { text: lines.join('\n'), problems, tags };
}

/**
 * Tags or checks every bundled file.
 * @param {{check: boolean}} options Mode.
 * @returns {{problems: string[], tags: Map<string, number>, files: number}} Summary.
 */
function run({ check }) {
	const languages = knownLanguages();
	const lists = loadWordLists(languages);
	const problems = [];
	const tags = new Map();
	const files = catalogueFiles();
	for (const { file, language } of files) {
		const label = path.relative(ROOT, file).split(path.sep).join('/');
		const original = fs.readFileSync(file, 'utf8');
		const result = tagText(original, language, lists, languages, label);
		problems.push(...result.problems);
		for (const [code, count] of result.tags) tags.set(code, (tags.get(code) ?? 0) + count);
		if (!check && result.text !== original) fs.writeFileSync(file, result.text, 'utf8');
	}
	return { problems, tags, files: files.length };
}

if (require.main === module) {
	const check = process.argv.includes('--check');
	if (!check) run({ check: false });
	// After a write only what the tagger cannot rewrite remains (a misplaced tag).
	const { problems, tags, files } = run({ check: true });
	const summary =
		[...tags]
			.sort()
			.map(([c, n]) => `${c} ${n}`)
			.join(', ') || 'none';
	if (problems.length) {
		for (const problem of problems.slice(0, 50)) console.error(`  ${problem}`);
		if (problems.length > 50) console.error(`  … and ${problems.length - 50} more`);
		console.error(
			`\n${problems.length} stale hotstring conflict tags. Run: node tools/build/tag-hotstring-conflicts.cjs`
		);
		process.exit(1);
	}
	console.log(
		`${check ? 'Checked' : 'Tagged'} ${files} hotstring files; entries tagged per language: ${summary}`
	);
}

module.exports = {
	caseCanBeWord,
	catalogueFiles,
	computeConflicts,
	firesInLanguage,
	fold,
	readWordList,
	run,
	tagText,
	wordList
};
