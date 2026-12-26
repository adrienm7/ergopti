// tools/test/test-hotstring-conflicts.cjs

/**
 * ==============================================================================
 * MODULE: Hotstring Conflict Tags Are Current
 * DESCRIPTION:
 * Every bundled hotstring entry carries `conflicts = [...]` exactly when a word
 * of another language can fire it (tools/build/generators/tag-hotstring-conflicts.cjs).
 * The drivers drop such an entry for a user who also types that language
 * (`hotstrings.typed_languages`), so a missing tag breaks a word of that
 * language and a stale one hides a correction for nothing. This gate fails
 * like a formatter --check: rerun the tagger after a catalogue edit.
 *
 * It also proves the gate can fail: the rule is replayed on a small word list,
 * and a fixture with a missing, a stale, a misplaced and an unknown tag must
 * each be reported, then rewritten to the canonical spelling.
 * ==============================================================================
 */

'use strict';

const assert = require('assert');
const fs = require('fs');
const path = require('path');

const tagger = require('../build/generators/tag-hotstring-conflicts.cjs');
const wordLists = require('../lib/hotstrings/hotstring-word-lists.cjs');

const ROOT = path.resolve(__dirname, '..', '..');

/** The lookups of a word list without a file. */
const listOf = (words, forms) => wordLists.lookups(new Set(words.map(wordLists.fold)), forms);

const EN = listOf(['diner', 'diners', 'betel', 'unchained', 'chateau']);
const LISTS = new Map([['en', EN]]);
const LANGUAGES = new Set(['de', 'en', 'fr']);

// 1/ The firing-position rule.
const entry = (trigger, auto, word, output = 'x') => ({ trigger, output, auto, word });
assert.ok(tagger.firesInLanguage(entry('diner', false, true), EN), 'a whole word conflicts');
assert.ok(
	!tagger.firesInLanguage(entry('dine', false, true), EN),
	'a prefix alone does not, at an end character'
);
assert.ok(
	tagger.firesInLanguage(entry('iner', false, false), EN),
	'a word ending with a mid-word trigger conflicts'
);
assert.ok(
	tagger.firesInLanguage(entry('bete', true, true), EN),
	'an automatic word-start trigger conflicts with « betel »'
);
assert.ok(!tagger.firesInLanguage(entry('etel', true, true), EN), 'only at the word start');
assert.ok(
	tagger.firesInLanguage(entry('chaine', true, false), EN),
	'an automatic mid-word trigger inside « unchained »'
);
assert.ok(
	!tagger.firesInLanguage(entry('Diner', false, true, 'diner'), EN),
	'an identity mask is never tagged'
);
assert.ok(
	!tagger.firesInLanguage(entry('DiNer', false, true), EN),
	'a mixed-case trigger is never a word'
);
assert.ok(
	tagger.firesInLanguage(entry('DINER', false, true), EN),
	'an upper-case trigger is compared lowercased'
);
assert.deepStrictEqual(
	tagger.computeConflicts(entry('diner', false, true), 'en', LISTS),
	[],
	'never the pack’s own language'
);
assert.deepStrictEqual(tagger.computeConflicts(entry('diner', false, true), 'fr', LISTS), ['en']);

// 1b/ A list that declares its forms: what is typed around a word counts.
const FORMS = {
	endings: ["'s", "'"],
	punctuation: [','],
	words: ["don't"],
	kept: { "mp'": 'masked' },
	same_word: { google: 'the company' }
};
const dictionary = new Set(['ship', 'camp', 'parents', 'ram', 'google', 'accountant']);
const PROTECTED = {
	...listOf([...dictionary], FORMS),
	dictionary,
	forms: FORMS,
	common: new Map([
		['israel', 10],
		['francois', 2]
	])
};
assert.ok(tagger.firesInLanguage(entry("p'", true, false, 'ct'), PROTECTED), "ship's");
assert.ok(!tagger.firesInLanguage(entry("mp'", true, false, 'mct'), PROTECTED), 'a kept roll');
assert.ok(tagger.firesInLanguage(entry("nt'", true, false, "n't"), PROTECTED), "accountant's");
assert.ok(tagger.firesInLanguage(entry("s',", true, false, 's-j'), PROTECTED), "parents', and");
assert.ok(!tagger.firesInLanguage(entry("p'", true, false, 'ct'), listOf(['ship'])), 'no forms');
const capital = (trigger, recommended) => ({
	...entry(trigger, false, true, trigger.toUpperCase()),
	recommended
});
assert.ok(tagger.firesInLanguage(capital('ram', true), PROTECTED), 'ram is a word, not RAM');
assert.ok(!tagger.firesInLanguage(capital('ram', false), PROTECTED), 'a section left off is meant');
assert.ok(!tagger.firesInLanguage(capital('google', true), PROTECTED), 'Google in English too');
assert.ok(!tagger.firesInLanguage(capital('nasa', true), PROTECTED), 'NASA is no word');
const OWN = new Map([
	['israël', 8],
	['françois', 8]
]);
assert.ok(tagger.firesInLanguage(entry('israel', false, true, 'israël'), PROTECTED, OWN));
assert.ok(
	!tagger.firesInLanguage(entry('francois', false, true, 'françois'), PROTECTED, OWN),
	'four times as frequent in the pack’s language'
);

// 1c/ A mask takes a word out only when it completes on the same key.
const QI = new Map([['en', listOf(['iraqi', 'qatar'])]]);
const masks = [
	{ trigger: 'iraqi', word: true },
	{ trigger: 'qatar', word: true }
];
assert.deepStrictEqual(tagger.computeConflicts(entry('qi', true, false), 'fr', QI, masks), []);
assert.deepStrictEqual(tagger.computeConflicts(entry('qi', true, false), 'fr', QI), ['en']);
assert.deepStrictEqual(tagger.computeConflicts(entry('qa', true, false), 'fr', QI, masks), ['en']);

// 2/ The gate reports every kind of stale tag, then rewrites it canonically.
const FLAGS =
	'is_word = true, auto_expand = false, is_case_sensitive = false, final_result = false';
const fixture = [
	'[_meta]',
	'x = 1',
	'[[accents]]',
	`"diner" = { output = "dîner", ${FLAGS} }`,
	`"dinr" = { output = "dîner", ${FLAGS}, conflicts = ["en"] }`,
	`"diners" = { output = "dîners", conflicts = ["en"], ${FLAGS} }`,
	`"chateau" = { output = "château", ${FLAGS}, conflicts = ["xx"] }`,
	''
].join('\n');
const first = tagger.tagText(fixture, 'fr', LISTS, LANGUAGES, 'fixture.toml');
assert.strictEqual(
	first.problems.length,
	5,
	`five problems, got ${JSON.stringify(first.problems)}`
);
assert.match(first.problems[0], /fixture\.toml:4: diner should be tagged \["en"\]/);
assert.match(first.problems[1], /fixture\.toml:5: dinr should be tagged \[\]/);
assert.match(first.problems[2], /fixture\.toml:6: conflicts must be the last member/);
assert.match(first.problems[3], /fixture\.toml:7: invalid conflicts \["xx"\]/);
assert.match(first.problems[4], /fixture\.toml:7: chateau should be tagged \["en"\]/);
const lines = first.text.split('\n');
assert.strictEqual(lines[3], `"diner" = { output = "dîner", ${FLAGS}, conflicts = ["en"] }`);
assert.strictEqual(lines[4], `"dinr" = { output = "dîner", ${FLAGS} }`);
assert.strictEqual(lines[6], `"chateau" = { output = "château", ${FLAGS}, conflicts = ["en"] }`);
assert.strictEqual(lines[0], '[_meta]', 'a non-entry table is never touched');
const second = tagger.tagText(first.text, 'fr', LISTS, LANGUAGES, 'fixture.toml');
assert.deepStrictEqual(
	second.problems,
	[first.problems[2]],
	'a rewrite is idempotent; a misplaced tag stays refused'
);

// 3/ Every word list is pinned and licensed, the English one with its notice.
const sources = JSON.parse(
	fs.readFileSync(path.join(ROOT, 'tools/data/wordlists/sources.json'), 'utf8')
);
for (const source of sources.lists) {
	assert.ok(
		source.licence && source.attribution && /^[0-9a-f]{64}$/.test(source.sha256),
		source.path
	);
}
assert.ok(fs.existsSync(path.join(ROOT, 'tools/data/wordlists/en_12dicts_agid_licence.txt')));

// 4/ The committed catalogue is current.
const { problems, tags } = tagger.run({ check: true });
assert.deepStrictEqual(
	problems,
	[],
	`stale hotstring conflict tags; run: node tools/build/generators/tag-hotstring-conflicts.cjs\n${problems.slice(0, 20).join('\n')}`
);
assert.ok((tags.get('en') ?? 0) > 0, 'the catalogue has English conflicts (diner, chateau…)');

console.log(
	`hotstring conflict tags are current: ${[...tags]
		.sort()
		.map(([c, n]) => `${c} ${n}`)
		.join(', ')}`
);
