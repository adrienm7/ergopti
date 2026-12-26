// tools/test/test-shortcut-typing.cjs

/**
 * The « typed with the Ergopti+ shortcuts » transform
 * (_shared/ui/layout_analysis/shortcut_typing/shortcut_typing.js): replays the shared vectors
 * (_shared/tests/corpus/layout_analysis/shortcut_typing_vectors.json) on the
 * generated catalogue, checks that expanding the stream through the same
 * hotstrings gives the clean text back (vectors, a seeded property test and a
 * slice of a built-in corpus), that only the enabled sections and the personal
 * hotstrings are used, the magic key's layout rule against
 * magic_key_vectors.json, and that the generated catalogue is current.
 */

'use strict';

const assert = require('assert');
const fs = require('fs');
const path = require('path');
const vm = require('vm');

const ROOT = path.resolve(__dirname, '../..');
const repoPaths = require('../lib/repo-paths.cjs');
const SHARED = path.join(ROOT, 'apps/ergoptia/src/_shared');
const MODULE = path.join(SHARED, 'ui/layout_analysis/shortcut_typing/shortcut_typing.js');
const FORWARD = path.join(SHARED, 'ui/layout_analysis/shortcut_typing/forward_typing.js');
const CATALOGUE = path.join(SHARED, 'ui/layout_analysis/_generated/hotstring_catalogue.js');
const VECTORS = path.join(SHARED, 'tests/corpus/layout_analysis/shortcut_typing_vectors.json');
const MAGIC_VECTORS = path.join(SHARED, 'tests/corpus/hotstrings/magic_key_vectors.json');
const COLLISION_VECTORS = path.join(
	SHARED,
	'tests/corpus/hotstrings/collision_priority_vectors.json'
);
const CORPORA = repoPaths.abs('analyzer', 'catalog', 'common', 'corpora.json');
const {
	buildCatalogue,
	buildSource
} = require('../codegen/hotstrings/codegen-hotstring-catalogue-js.cjs');
// The built-in corpus a slice of which is typed and expanded back.
const SLICE_CORPUS = 'fr_swann';
const SLICE_CHARS = 40000;
// The seeded property test's size.
const PROPERTY_RUNS = 300;
const PROPERTY_SEED = 20261126;

const sandbox = {};
vm.createContext(sandbox);
for (const file of [CATALOGUE, FORWARD, MODULE])
	vm.runInContext(fs.readFileSync(file, 'utf8'), sandbox, { filename: file });
const T = vm.runInContext('LAYOUT_SHORTCUT_TYPING', sandbox);
const C = vm.runInContext('LAYOUT_HOTSTRING_CATALOGUE', sandbox);

// Values made in the vm context have its prototypes: compare their JSON.
function same(actual, expected, message) {
	assert.strictEqual(JSON.stringify(actual), JSON.stringify(expected), message);
}

let failures = 0;
function check(name, fn) {
	try {
		fn();
		console.log(`  ok  ${name}`);
	} catch (error) {
		failures += 1;
		console.error(`  FAIL ${name}: ${error.message}`);
	}
}

/**
 * The registry of these sections and personal hotstrings. `options` may hold
 * the user's own end characters (`terminators`, slots {chars, consume}) and
 * `cascade_max_arrows`; the catalogue's defaults otherwise.
 */
function registry(sections, personal, options) {
	const own = options || {};
	return T.compile(
		T.catalogueMappings(C, sections).concat(T.personalMappings(personal || [], C.priority_tiers)),
		{
			terminators: own.terminators || C.terminators,
			cascadeMaxArrows: own.cascade_max_arrows || C.cascade_max_arrows
		}
	);
}

// 1/ The generated catalogue is the codegen's output.
check('generated catalogue is current', () => {
	assert.strictEqual(fs.readFileSync(CATALOGUE, 'utf8'), buildSource(buildCatalogue()));
});

// 2/ Shared vectors.
for (const v of JSON.parse(fs.readFileSync(VECTORS, 'utf8')).vectors)
	check(`vector ${v.id}`, () => {
		const reg = registry(v.sections, v.personal, v);
		const out = T.toTyped(v.text, reg);
		assert.strictEqual(out.typed, v.typed);
		same(out.undos, v.undos);
		assert.strictEqual(out.report.saved, v.saved);
		const used = {};
		for (const t of out.report.triggers) used[t.trigger] = (used[t.trigger] || 0) + t.count;
		const sorted = (o) => Object.fromEntries(Object.entries(o).sort());
		same(sorted(used), sorted(v.used));
		for (const trigger of v.absent || []) assert(!(trigger in used), `${trigger} used`);
		assert.strictEqual(T.expand(out.typed, reg, out.undos), v.text);
	});

// 3/ A disabled section is never used; a personal hotstring is.
check('only enabled sections and personal hotstrings', () => {
	const text = 'Elle a dit que c’est très bien, ma Studio Ergopti.';
	const enabled = ['french_magickey.abbreviations_everyday'];
	const personal = [{ trigger: 'se★', output: 'Studio Ergopti', is_word: true, auto_expand: true }];
	const out = T.toTyped(text, registry(enabled, personal));
	const sources = new Set(out.report.triggers.map((t) => t.source));
	same([...sources].sort(), [T.PERSONAL_SOURCE, ...enabled].sort());
	assert.throws(() => T.catalogueMappings(C, ['no_group.no_section']), /section_unknown/);
});

// 4/ Property: expanding the stream gives the text back, whatever is enabled.
check('expand(toTyped(text)) is the text (seeded)', () => {
	let seed = PROPERTY_SEED;
	const random = () => {
		seed = (seed * 1103515245 + 12345) % 2147483648;
		return seed / 2147483648;
	};
	const pick = (list) => list[Math.floor(random() * list.length)];
	const usable = C.sections.filter((s) => s.entries.length > 0);
	const outputs = usable
		.flatMap((s) => s.entries.map((e) => e[1]))
		.filter((o) => !/[{}\n\t\r]/.test(o));
	const filler = [
		'le',
		'la',
		'Ça',
		'élan',
		"l'ami",
		'qu’il',
		'c’est',
		',',
		'.',
		' ',
		' ',
		' ',
		'\n',
		':',
		'!',
		'MAIS'
	];
	for (let run = 0; run < PROPERTY_RUNS; run++) {
		const sections = usable.filter(() => random() < 0.3).map((s) => s.id);
		const reg = registry(sections, []);
		let text = '';
		const words = 3 + Math.floor(random() * 12);
		for (let w = 0; w < words; w++) {
			const word = random() < 0.5 ? pick(outputs) : pick(filler);
			text += (random() < 0.2 ? word.toUpperCase() : word) + pick([' ', ' ', '', ', ', '. ']);
		}
		const out = T.toTyped(text, reg);
		assert.strictEqual(
			T.expand(out.typed, reg, out.undos),
			text,
			`run ${run}: ${JSON.stringify(text)}`
		);
		assert(out.report.keystrokes === Array.from(out.typed).length + out.undos.length);
	}
});

// 5/ A slice of a built-in corpus with every section enabled.
check(`${SLICE_CORPUS} slice round trip, every section`, () => {
	const spec = JSON.parse(fs.readFileSync(CORPORA, 'utf8')).corpora.find(
		(c) => c.id === SLICE_CORPUS
	);
	const text = T.sourceText(
		fs.readFileSync(path.join(ROOT, repoPaths.expand(spec.file)), 'utf8'),
		spec
	).slice(0, SLICE_CHARS);
	const reg = registry(
		C.sections.map((s) => s.id),
		[]
	);
	const out = T.toTyped(text, reg);
	assert.strictEqual(T.expand(out.typed, reg, out.undos), text);
	assert(out.report.saved > 0, 'nothing saved');
});

// 6/ The magic key's character on a layout, as the drivers choose it.
check('layoutMagicChar replays magic_key_vectors.json', () => {
	const vectors = JSON.parse(fs.readFileSync(MAGIC_VECTORS, 'utf8'));
	assert.strictEqual(C.magic_key.fallback, vectors.fallback);
	for (const v of vectors.layout_default)
		assert.strictEqual(
			T.layoutMagicChar((code) => (code in v.base ? v.base[code] : null), C.magic_key),
			v.expected,
			v.id
		);
});

check('withMagicChar renames ★ and merges counts', () => {
	const tables = { chars: { '★': 2, ù: 1, a: 3 }, bigrams: { 'a★': 2 }, trigrams: { 'aa★': 1 } };
	assert.strictEqual(T.withMagicChar(tables, '★'), tables);
	const renamed = T.withMagicChar(tables, 'ù');
	same(renamed.chars, { ù: 3, a: 3 });
	same(renamed.bigrams, { aù: 2 });
	same(renamed.trigrams, { aaù: 1 });
});

// 7/ The cascade bound, the priority tiers and the catalogue's priorities.
check('compile refuses a cascade bound outside 1 to 10', () => {
	for (const bad of [0, 11, 2.5, undefined, '3'])
		assert.throws(
			() => T.compile([], { terminators: C.terminators, cascadeMaxArrows: bad }),
			/cascade_invalid/
		);
});

check('personalMappings needs the priority tiers', () => {
	assert.throws(() => T.personalMappings([], undefined), /tiers_missing/);
});

check('the catalogue carries the tiers, the cascade default and every section priority', () => {
	const tiers = JSON.parse(
		fs.readFileSync(path.join(SHARED, 'hotstrings/data/catalogue/priority.json'), 'utf8')
	);
	for (const tier of ['common', 'package', 'personal'])
		assert.strictEqual(C.priority_tiers[tier], tiers[tier], tier);
	assert.strictEqual(C.cascade_max_arrows, 3);
	for (const section of C.sections)
		assert(Number.isFinite(section.priority), `${section.id} has no priority`);
});

check(
	'a personal hotstring outranks a bundled one of the same length, its own priority aside',
	() => {
		const mappings = T.catalogueMappings(C, ['french_magickey.abbreviations_everyday']);
		assert(mappings.every((m) => m.priority === C.priority_tiers.common));
		const [personal] = T.personalMappings([{ trigger: 'x', output: 'y' }], C.priority_tiers);
		assert.strictEqual(personal.priority, C.priority_tiers.personal);
		const [own] = T.personalMappings(
			[{ trigger: 'x', output: 'y', priority: 7 }],
			C.priority_tiers
		);
		assert.strictEqual(own.priority, 7);
	}
);

// The three drivers' collision corpus (masks, the longer one first). The
// Studio always starts its buffer at a word start, so a vector set at an
// unknown buffer start has no model here and is skipped, as one that presses
// Backspace on a letter (here a Backspace only undoes an expansion) and one that
// runs an action, which writes no text to plan for.
for (const v of JSON.parse(fs.readFileSync(COLLISION_VECTORS, 'utf8')).vectors) {
	if (v.start_unknown === true || v.typed.includes('\b')) continue;
	if (v.rules.some((rule) => rule.action)) continue;
	check(`collision vector ${v.id}`, () => {
		const raw = v.rules.map((r) => ({
			trigger: r.trigger,
			output: r.replacement,
			is_word: r.word_start === true,
			auto_expand: r.auto === true,
			is_case_sensitive: r.case_sensitive === true,
			is_case_sensitive_strict: r.case_sensitive === true,
			final_result: r.final_result === true,
			priority: r.priority
		}));
		const reg = T.compile(T.personalMappings(raw, C.priority_tiers), {
			terminators: [{ chars: [' ', '\t', '\n'], consume: false }],
			cascadeMaxArrows: v.max_arrows
		});
		assert.strictEqual(T.expand(v.typed, reg), v.expect_screen, v.description);
	});
}

// 8/ A word list: each word typed alone with the space that ends it, weighted.
check('parseWordList reads « word count » lines and refuses the others', () => {
	same(
		T.parseWordList('de 5\n\nc’est 2\n').map((e) => [e.word, e.count, e.line]),
		[
			['de', 5, 1],
			['c’est', 2, 3]
		]
	);
	for (const bad of ['de', 'de 0', 'de 5 6', 'de  5'])
		assert.throws(() => T.parseWordList(bad), /word_list_line/, bad);
});

check('toTypedWords weights each word typed alone and sums the report', () => {
	const reg = registry(['french_magickey.abbreviations_everyday'], []);
	const entries = T.parseWordList('mais 10\nbonjour 3\ncôté 1');
	const out = T.toTypedWords(entries, reg);
	// « mais » typed alone ends with its space: m★ then the space.
	const word = T.toTyped('mais ', reg);
	assert.strictEqual(word.typed, 'm★ ');
	assert.strictEqual(out.ngrams.bigrams['m★'], 10);
	assert.strictEqual(out.ngrams.bigrams[' m'], 10);
	assert.strictEqual(out.ngrams.chars['★'], 13, 'mais and bonjour take the magic key');
	assert.strictEqual(out.ngrams.chars[' '], 14, 'one space per occurrence');
	let saved = 0;
	let characters = 0;
	for (const e of entries) {
		const r = T.toTyped(e.word + ' ', reg).report;
		saved += r.saved * e.count;
		characters += r.characters * e.count;
	}
	assert.strictEqual(out.report.saved, saved);
	assert.strictEqual(out.report.characters, characters);
	assert(out.report.saved > 0);
	const used = {};
	for (const t of out.report.triggers) used[t.trigger] = t.count;
	assert.strictEqual(used['m★'], 10);
});

check('a built-in word list types every word to its text back', () => {
	const spec = JSON.parse(fs.readFileSync(CORPORA, 'utf8')).corpora.find(
		(c) => c.id === 'fr_subtitles_words'
	);
	const entries = T.parseWordList(
		T.sourceText(fs.readFileSync(path.join(ROOT, repoPaths.expand(spec.file)), 'utf8'), spec)
	).slice(0, 3000);
	const reg = registry(
		C.sections.map((s) => s.id),
		[]
	);
	for (const { word } of entries) {
		const out = T.toTyped(word + ' ', reg);
		assert.strictEqual(T.expand(out.typed, reg, out.undos), word + ' ', word);
	}
	const words = T.toTypedWords(entries, reg);
	assert(words.report.saved > 0, 'nothing saved on the most frequent words');
});

// 9/ The job the Studio runs in a worker (shortcut_typing_worker.js) or on the page.
check('run types a text or a word list as toTyped and toTypedWords do', () => {
	const sections = ['french_magickey.abbreviations_everyday'];
	const mappings = T.catalogueMappings(C, sections);
	const options = { terminators: C.terminators, cascadeMaxArrows: C.cascade_max_arrows };
	const count = (typed) => ({ typed });
	const text = 'Mais c’est vrai. Mais non !';
	const reg = registry(sections, []);
	const direct = T.toTyped(text, reg);
	const job = T.run({ text, wordList: false, mappings, options }, count);
	assert.strictEqual(job.ngrams.typed, direct.typed);
	same(job.report, direct.report);
	// The text as written, the reference of each layout's presses saved.
	assert.strictEqual(job.plain.typed, text);
	const list = 'mais 4\nc’est 2';
	const words = T.run({ text: list, wordList: true, mappings, options }, count);
	const typedWords = T.toTypedWords(T.parseWordList(list), reg);
	same(words.ngrams, typedWords.ngrams);
	same(words.report, typedWords.report);
	// The words as written, each followed by its space, counted by the same
	// rule as the keys typed: the reference of each layout's presses saved.
	same(words.plain.chars, { m: 4, a: 4, i: 4, s: 6, ' ': 6, c: 2, '’': 2, e: 2, t: 2 });
	assert.strictEqual(words.plain.bigrams[' m'], words.ngrams.bigrams[' m']);
	assert.strictEqual(words.plain.trigrams['ais'], 4);
});

check('the worker answers a job and reports a refusal with its code', () => {
	const dir = path.join(SHARED, 'ui/layout_analysis/shortcut_typing');
	const scope = { posted: [] };
	scope.self = scope;
	scope.postMessage = (message) => scope.posted.push(message);
	scope.importScripts = (...files) => {
		for (const file of files)
			vm.runInContext(fs.readFileSync(path.join(dir, file), 'utf8'), scope, { filename: file });
	};
	vm.createContext(scope);
	vm.runInContext(fs.readFileSync(path.join(dir, 'shortcut_typing_worker.js'), 'utf8'), scope);
	const mappings = T.catalogueMappings(C, ['french_magickey.abbreviations_everyday']);
	const options = { terminators: C.terminators, cascadeMaxArrows: C.cascade_max_arrows };
	scope.onmessage({
		data: { id: 7, job: { text: 'Mais oui', wordList: false, mappings, options } }
	});
	assert.strictEqual(scope.posted[0].id, 7);
	assert.strictEqual(scope.posted[0].result.report.saved, 2);
	assert.strictEqual(
		scope.posted[0].result.ngrams.chars['★'],
		1,
		'the engine counts the keys typed'
	);
	scope.onmessage({
		data: { id: 8, job: { text: 'de', wordList: true, mappings, options } }
	});
	assert.strictEqual(scope.posted[1].id, 8);
	assert.strictEqual(scope.posted[1].error.code, 'word_list_line');
});

check('undo without a fire is refused', () => {
	assert.throws(() => T.expand('ab', registry([], []), [0]), /undo_without_fire/);
});

// 10/ The option the Comparer, the editor's panel and the Optimiser share
// (shortcut_option.js): the hotstrings read, the refusals, and each layout's
// presses saved.
const OPTION_FILES = [
	'_generated/analysis_data.js',
	'analysis_engine.js',
	'_generated/hotstring_catalogue.js',
	'shortcut_typing/forward_typing.js',
	'shortcut_typing/shortcut_typing.js',
	'shortcut_typing/shortcut_option.js'
];
const page = {};
page.window = page;
// No worker in a vm: the typer runs the job on the « page », as an inlined one does.
page.LAYOUT_ANALYSIS_FILES = { siblingUrl: () => null };
vm.createContext(page);
for (const file of OPTION_FILES)
	vm.runInContext(fs.readFileSync(path.join(SHARED, 'ui/layout_analysis', file), 'utf8'), page, {
		filename: file
	});
const O = vm.runInContext('LAYOUT_SHORTCUT_OPTION', page);
const E = vm.runInContext('LAYOUT_ANALYSIS', page);
const libraryLayout = (id) => E.libraryLayouts().find((layout) => layout.id === id);
const pending = [];
function checkAsync(name, fn) {
	pending.push(
		fn().then(
			() => console.log(`  ok  ${name}`),
			(error) => {
				failures += 1;
				console.error(`  FAIL ${name}: ${error.message}`);
			}
		)
	);
}
const refusalOf = async (promise) => {
	try {
		await promise;
	} catch (error) {
		return error.code;
	}
	return null;
};

checkAsync(
	'the option reads the host, or the ticked sections, with the same refusals',
	async () => {
		const ticked = ['not.a_section', 'french_magickey.abbreviations_everyday'];
		const visitor = await O.activeHotstrings({}, ticked);
		same(
			visitor.sections,
			['french_magickey.abbreviations_everyday'],
			'unknown sections are dropped'
		);
		assert.strictEqual(visitor.fromHost, false);
		const host = await O.activeHotstrings(
			{
				loadHotstrings: async () => ({ sections: ['english_magickey.abbreviations'], personal: [] })
			},
			ticked
		);
		same(host.sections, ['english_magickey.abbreviations'], 'a host overrides the ticks');
		assert.strictEqual(host.cascadeMaxArrows, C.cascade_max_arrows);
		const failing = {
			loadHotstrings: async () => {
				throw new Error('down');
			}
		};
		assert.strictEqual(await refusalOf(O.activeHotstrings(failing, [])), 'hotstrings_unreadable');
		const malformed = { loadHotstrings: async () => ({ sections: 'all' }) };
		assert.strictEqual(await refusalOf(O.activeHotstrings(malformed, [])), 'hotstrings_unreadable');
		assert.strictEqual(await refusalOf(O.corpusText({ host: true })), 'corpus_already_typed');
		assert.strictEqual(await refusalOf(O.corpusText({ text: '  ' })), 'corpus_text_unavailable');
		const typer = O.createTyper();
		const none = await typer.type({
			id: 'custom',
			corpus: { text: 'Mais oui' },
			host: {},
			ticked: []
		});
		assert.strictEqual(none.typed, null, 'no section enabled types as written');
	}
);

checkAsync('each layout saves its own presses, magic key and modifiers included', async () => {
	const typer = O.createTyper();
	// A trigger and its output need not cost the same presses as their
	// characters: Ergopti types its magic key ★ with a modifier.
	const text = 'C’est vrai. Mais c’est cool, c’est sûr.';
	const { typed } = await typer.type({
		id: 'custom',
		corpus: { text },
		host: {},
		ticked: ['french_magickey.abbreviations_everyday']
	});
	assert.ok(typed.report.saved > 0, 'nothing replaced');
	const again = await typer.type({
		id: 'custom',
		corpus: { text },
		host: {},
		ticked: ['french_magickey.abbreviations_everyday']
	});
	assert.strictEqual(again.typed, typed, 'the same text and hotstrings are not typed again');
	const options = { keyboard: 'iso' };
	const savingOf = (layout) => {
		const result = E.analyse(layout, O.tablesFor(typed, layout), options);
		const plain = E.analyse(layout, O.plainTables(typed), options);
		return { result, plain, saving: O.layoutSaving(layout, result, plain, typed.report) };
	};
	const azerty = libraryLayout('azerty');
	assert.strictEqual(O.magicCharOf(azerty), 'ù');
	const a = savingOf(azerty);
	assert.strictEqual(O.untypeable(azerty, a.result), null);
	assert.strictEqual(
		a.saving.saved,
		a.plain.coverage.presses - a.result.coverage.presses - typed.report.undos
	);
	const ergopti = libraryLayout('ergopti');
	assert.strictEqual(O.magicCharOf(ergopti), '★');
	const e = savingOf(ergopti);
	assert.ok(
		e.saving.saved > 0 && e.saving.saved !== typed.report.saved,
		`the presses saved on Ergopti (${e.saving.saved}) are the characters saved (${typed.report.saved})`
	);
	// QWERTY types the magic key with « ; »: typeable, its own saving.
	const qwerty = libraryLayout('qwerty');
	assert.strictEqual(O.magicCharOf(qwerty), ';');
	const q = savingOf(qwerty);
	assert.ok(q.saving && q.saving.saved > 0);
	// A layout without the magic key's character: its left-out presses would
	// count as saved, so it has no saving and is named instead.
	const bare = Object.assign({}, qwerty, {
		id: 'bare',
		name: 'Bare',
		rows: Object.fromEntries(
			Object.entries(qwerty.rows).map(([code, cells]) => [
				code,
				cells.map((c) => (c === ';' ? null : c))
			])
		)
	});
	bare.rows.KeyQ = qwerty.rows.KeyQ;
	const b = savingOf(E.layoutFromRows(bare));
	same(O.untypeable(bare, b.result), { name: 'Bare', char: ';', count: typed.report.replaced });
	assert.strictEqual(b.saving, null);
});

Promise.all(pending).then(() => {
	if (failures) {
		console.error(`test-shortcut-typing: ${failures} failure(s)`);
		process.exit(1);
	}
	console.log('test-shortcut-typing: all checks passed');
});
