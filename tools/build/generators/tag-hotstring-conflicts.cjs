// tools/build/generators/tag-hotstring-conflicts.cjs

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
 * is never tagged: dropping the mask would let the rule it masks fire, and a
 * word where a mask completes on the same key (`arrêt`) counts for no rule. A
 * language pack is never tagged with its own language, which it is written for.
 *
 * A list that declares `forms` (English, protected by default) goes further:
 *   - its words are typed with each ending too (parents', ship's), the extra
 *     words (don't) and one closing punctuation mark after them;
 *   - an entry that only changes capitals conflicts when its trigger is a word
 *     (ram, RAM), in a section the recommended set turns on: a section left off
 *     says it is risky, and whoever ticks it means it. `same_word` names the
 *     spellings that are right in the language as well, each with its reason;
 *   - `kept` names the rolls whose English words are masked or repaired instead
 *     (build-english-roll-masks.cjs), each with its reason;
 *   - `common` adds the frequent words no dictionary holds (Israel, Haiti). It
 *     mixes in French words, so one conflicts only when it is at least half as
 *     frequent there as its correction is in the pack's own language.
 *
 * Word lists: tools/data/wordlists/sources.json, pinned by SHA-256, so the CI
 * gate (tools/test/test-hotstring-conflicts.cjs) never needs the network.
 *
 * USAGE:
 *     node tools/build/generators/tag-hotstring-conflicts.cjs           write the tags
 *     node tools/build/generators/tag-hotstring-conflicts.cjs --check   fail on a stale tag
 * Rerun it after any catalogue edit (a rebase that moves entries included).
 * ==============================================================================
 */

'use strict';

const fs = require('fs');
const path = require('path');
const { parse } = require('smol-toml');
const { LEAF } = require('../../lib/_generated/config_keys.cjs');

const repoPaths = require('../../lib/repo-paths.cjs');
const catalogue = require('../../lib/hotstrings/hotstring-catalogue.cjs');
const {
	SOURCES,
	fold,
	readWordList,
	withoutMasked
} = require('../../lib/hotstrings/hotstring-word-lists.cjs');

const ROOT = repoPaths.REPO_ROOT;
const SHARED = path.join(ROOT, 'apps', 'ergoptia', 'src', '_shared');
const CATALOGUE = catalogue.COMMON_DIR;
const REGISTRY = path.join(ROOT, 'packages', 'layout', 'layouts', 'catalog', 'common');
const LOCALE_NAMES = path.join(SHARED, 'core', 'i18n', 'data', 'locale_names.json');
const MANIFEST = path.join(SHARED, 'settings', 'data', 'features', 'manifest.toml');

// Catalogue files that hold no [[section]] entries.
const NOT_ENTRY_FILES = new Set(['_index.toml', 'defaults.toml']);
const ARRAY_HEADER = /^\[\[([^[\]]+)\]\]\s*$/;
const TABLE_HEADER = /^\[[^[]/;
const ENTRY_LINE = /^("(?:[^"\\]|\\.)*")\s*=\s*(\{.*\})\s*$/;
// The canonical spelling: the last member, codes sorted, one space after commas.
const CONFLICTS_TAIL = /,\s*conflicts\s*=\s*\[([^\]]*)\]\s*\}$/;
const CONFLICTS_ANYWHERE = /(^|[{,])\s*conflicts\s*=/;

/**
 * The closed set of language codes a tag may hold: the shipped locales.
 * @returns {Set<string>} Locale codes.
 */
function knownLanguages() {
	return new Set(Object.keys(JSON.parse(fs.readFileSync(LOCALE_NAMES, 'utf8')).locales));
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
 * @param {{trigger: string, output: string, auto: boolean, word: boolean,
 *   recommended?: boolean}} entry Entry.
 * @param {object} list Word list, as readWordList returns it.
 * @param {Map<string, number>} [own] Frequencies of the pack's own language.
 * @returns {boolean} True when a word of the list fires it.
 */
function firesInLanguage(entry, list, own) {
	if (!caseCanBeWord(entry.trigger)) return false;
	const trigger = fold(entry.trigger);
	if (!trigger) return false;
	if (fold(entry.output) === trigger) return changesCapitals(entry, trigger, list);
	if (list.forms && Object.hasOwn(list.forms.kept, trigger)) return false;
	if (matchesWord(entry, trigger, list)) return true;
	if (!list.forms) return false;
	// parents', then its comma: an automatic trigger may end on the punctuation.
	const closed = trigger.slice(0, -1);
	if (entry.auto && closed && list.forms.punctuation.includes(trigger.at(-1)))
		if (matchesWord({ auto: false, word: entry.word }, closed, list)) return true;
	return own !== undefined && replacesCommonWord(entry, trigger, list.common, own);
}

/**
 * Whether an entry only gives capitals to an ordinary word (ram, RAM).
 * @param {{trigger: string, output: string, recommended?: boolean}} entry Entry.
 * @param {string} trigger Folded trigger.
 * @param {object} list Word list.
 * @returns {boolean} False for a mask, which changes nothing.
 */
function changesCapitals(entry, trigger, { forms, dictionary }) {
	if (!forms || entry.recommended !== true) return false;
	if (entry.output.replace(/[’ʼ]/g, "'") === entry.trigger) return false;
	return dictionary.has(trigger) && !Object.hasOwn(forms.same_word, trigger);
}

/**
 * Whether an entry changes a frequent word that its own language needs less.
 * @param {{output: string, auto: boolean, word: boolean}} entry Entry.
 * @param {string} trigger Folded trigger.
 * @param {Map<string, number>} common Frequent words of the other language.
 * @param {Map<string, number>} own Frequencies of the pack's language.
 * @returns {boolean} True when one is at least half as frequent as its correction.
 */
function replacesCommonWord(entry, trigger, common, own) {
	const output = fold(entry.output);
	const changes = (word) => {
		if (entry.word) return entry.auto ? word.startsWith(trigger) : word === trigger;
		return entry.auto ? word.includes(trigger) : word.endsWith(trigger);
	};
	for (const [word, frequency] of common)
		if (changes(word) && frequency >= (own.get(word.replace(trigger, output)) ?? 0) / 2)
			return true;
	return false;
}

/**
 * Whether some word of a list fires a trigger, by its firing position.
 * @param {{auto: boolean, word: boolean}} entry When and where it fires.
 * @param {string} trigger Folded trigger.
 * @param {object} list Lookups.
 * @returns {boolean} True when one does.
 */
function matchesWord(entry, trigger, list) {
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
 * @param {{trigger: string, word: boolean}[]} [masks] The file's masks, as tagText reads them.
 * @returns {string[]} Sorted language codes.
 */
function computeConflicts(entry, ownLanguage, lists, masks = []) {
	const codes = [];
	// Only a mask that completes on the same key takes the entry's place.
	const over = masks.filter((mask) => mask.trigger.endsWith(fold(entry.trigger)));
	const own = lists.get(ownLanguage)?.frequency;
	for (const [language, list] of lists) {
		if (language === ownLanguage || !firesInLanguage(entry, list, own)) continue;
		if (over.length === 0 || firesInLanguage(entry, withoutMasked(list, over), own))
			codes.push(language);
	}
	return codes.sort();
}

/**
 * Lists every bundled hotstring file with the language it is written for.
 * @returns {{file: string, language: string|null, group: string}[]} Files in a
 *   stable order, with the manifest group their sections are declared under.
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
			files.push({
				file: path.join(CATALOGUE, name),
				language: null,
				group: name === 'magickey.toml' ? LEAF.MAGIC_KEY : path.basename(name, '.toml')
			});
		}
	}
	for (const id of packs.order ?? []) {
		const folder = catalogue.packDir(id);
		for (const name of fs.readdirSync(folder).sort()) {
			if (name.endsWith('.toml'))
				files.push({
					file: path.join(folder, name),
					language: packs[id].locale,
					group: `${id}_${path.basename(name, '.toml')}`
				});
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
				files.push({
					file,
					language: languageOfGroup(bindings[stem].category),
					group: bindings[stem].feature_section.replace('hotstrings.', '')
				});
		}
	}
	return files;
}

/**
 * The sections the recommended set turns on.
 * @returns {Set<string>} `group.section` identities.
 */
function recommendedSections() {
	const on = new Set();
	for (const row of parse(fs.readFileSync(MANIFEST, 'utf8')).features.hotstrings)
		for (const [group, sections] of Object.entries(row))
			for (const section of Array.isArray(sections) ? sections : [])
				if (section?.recommended?.enabled === true) on.add(`${group}.${section.id}`);
	return on;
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
 * @param {(section: string) => boolean} [recommended] Whether the recommended set turns a section on.
 * @returns {{text: string, problems: string[], tags: Map<string, number>}} Result.
 */
function tagText(text, ownLanguage, lists, languages, label, recommended = () => false) {
	const problems = [];
	const tags = new Map();
	const lines = text.split('\n');
	const masks = Object.values(parse(text))
		.filter(Array.isArray)
		.flat()
		.flatMap((block) => Object.entries(block))
		.filter(([trigger, rule]) => rule.output === trigger)
		.map(([trigger, rule]) => ({ trigger: fold(trigger), word: rule.is_word === true }));
	let section = null;
	for (let i = 0; i < lines.length; i++) {
		const line = lines[i];
		if (ARRAY_HEADER.test(line)) {
			section = ARRAY_HEADER.exec(line)[1];
			continue;
		}
		if (TABLE_HEADER.test(line)) {
			section = null;
			continue;
		}
		if (section === null) continue;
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
				word: value.is_word === true,
				recommended: recommended(section)
			},
			ownLanguage,
			lists,
			masks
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
	const on = recommendedSections();
	for (const { file, language, group } of files) {
		const label = path.relative(ROOT, file).split(path.sep).join('/');
		const original = fs.readFileSync(file, 'utf8');
		const result = tagText(original, language, lists, languages, label, (section) =>
			on.has(`${group}.${section}`)
		);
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
			`\n${problems.length} stale hotstring conflict tags. Run: node tools/build/generators/tag-hotstring-conflicts.cjs`
		);
		process.exit(1);
	}
	console.log(
		`${check ? 'Checked' : 'Tagged'} ${files} hotstring files; entries tagged per language: ${summary}`
	);
}

module.exports = {
	catalogueFiles,
	computeConflicts,
	firesInLanguage,
	recommendedSections,
	run,
	tagText
};
