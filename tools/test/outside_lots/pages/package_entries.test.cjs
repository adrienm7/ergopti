// tools/test/outside_lots/pages/package_entries.test.cjs

/**
 * ==============================================================================
 * MODULE: Package Entries Test
 * DESCRIPTION:
 * The site and other programs read our languages, emojis, tables, texts, models
 * and hotstrings through the entry of each package. Each entry is given a small
 * catalog of its own here, so that every rule of its reading is seen: what is
 * kept, its order, and what is refused by name.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { test } = require('node:test');
const { pathToFileURL } = require('node:url');
const repoPaths = require('../../../lib/repo-paths.cjs');
const { pageScripts, plain } = require('../support/page_scripts.cjs');

const at = (...names) => path.join(repoPaths.REPO_ROOT, 'packages', ...names);

/**
 * Loads an entry whose package holds these files and no other.
 * @param {string} folder The package, below packages/.
 * @param {string} entry Its entry, below the package.
 * @param {Record<string, any>} files Texts, or values written as JSON.
 * @param {(entry: object, reads: string[]) => void} act
 */
function withFiles(folder, entry, files, act) {
	const file = at(folder, entry);
	const { readFileSync, existsSync } = fs;
	const kept = require.cache[file];
	const reads = [];
	const own = (name) => {
		const place = path.relative(at(folder), String(name)).split(path.sep).join('/');
		return place.startsWith('src/') || place.startsWith('..') ? null : place;
	};
	delete require.cache[file];
	fs.existsSync = (name) => (own(name) === null ? existsSync(name) : own(name) in files);
	fs.readFileSync = (name, ...rest) => {
		const place = own(name);
		if (place === null) return readFileSync(name, ...rest);
		assert.ok(place in files, `${place} is read`);
		reads.push(place);
		return typeof files[place] === 'string' ? files[place] : JSON.stringify(files[place]);
	};
	try {
		act(require(file), reads);
	} finally {
		Object.assign(fs, { readFileSync, existsSync });
		delete require.cache[file];
		if (kept) require.cache[file] = kept;
	}
}

// =============================
// ======= 1/ Dictionary =======
// =============================

const OWNED = '{dictionary.package}/';
const WORDS = `frequent and rare
@frequent
70\tÉté a
55\tœuvre ete x
40\têtre noël
@lexicon
e\tÉté ete œuvre être
n\tnoël noel aß æther

`;
const CONTEXT = `@words
1:ete a
2:x être noël
@pairs
^\t9:0 1;8:2
a\t5:3
@triples
^ a\t7:4 0
`;
const language = (code, more = {}) => ({
	language: code,
	title: `Title ${code}`,
	output: { words: 9 },
	spdx: 'MIT',
	attribution: `by ${code}`,
	path: `${OWNED}words_${code}.txt`,
	...more
});
const context = (code) => ({
	language: code,
	attribution: `context ${code}`,
	context: { path: `${OWNED}context.txt` },
	never_suggested: `${OWNED}refused.txt`
});
const DICTIONARY = {
	'catalog/common/dictionaries/sources.json': { dictionaries: [language('fr')] },
	'catalog/languages/words_sources.json': { dictionaries: [language('en')] },
	'catalog/languages/context_sources.json': { languages: [context('en'), context('fr')] },
	'words_fr.txt': WORDS,
	'context.txt': CONTEXT,
	'refused.txt': '# x\nx\n\nnoël\n'
};
const dictionary = (files, act) =>
	withFiles('features/dictionary', 'src/node/index.js', { ...DICTIONARY, ...files }, act);

test('a dictionary knows its words, their frequency and their accents', () =>
	dictionary({}, ({ openDictionary }, reads) => {
		const fr = openDictionary('fr');
		assert.deepEqual(fr.info, {
			code: 'fr',
			title: 'Title fr',
			words: 9,
			license: 'MIT',
			credit: 'by fr',
			contextCredit: 'context fr'
		});
		assert.ok(!reads.includes('words_fr.txt'), 'the words are read when they are asked for');
		assert.deepEqual([fr.has('ETE'), fr.has('Noël'), fr.has('absent')], [true, true, false]);
		assert.deepEqual([fr.frequency('X'), fr.frequency('a'), fr.frequency('noel')], [5.5, 7, 0]);
		assert.deepEqual(fr.accents('NOEL'), ['noël', 'noel']);
		assert.deepEqual(fr.accents('oeuvre'), ['œuvre']);
		assert.deepEqual([fr.accents('ass'), fr.accents('aether')], [['aß'], ['æther']]);
		assert.deepEqual(fr.accents('none'), []);
		assert.equal(reads.filter((name) => name === 'words_fr.txt').length, 1);
	}));

test('a word is completed by the most frequent ones that may be offered', () =>
	dictionary(
		{ 'words_fr.txt': WORDS.replace('œuvre ete x', 'œuvre ete x etage éteindre etat') },
		({ openDictionary }) => {
			const fr = openDictionary('fr');
			assert.deepEqual(fr.complete('ét'), ['Été', 'ete', 'etage', 'éteindre', 'etat']);
			assert.deepEqual(fr.complete('ét', 2), ['Été', 'ete']);
			assert.deepEqual(fr.complete('ét', 0), []);
			assert.deepEqual([fr.complete('x'), fr.complete('NO')], [[], []]);
			assert.deepEqual(fr.complete('', 100).length, 8);
			assert.equal(fr.complete('').length, 5);
		}
	));

test('the next word follows the two before, else the last, else the start', () =>
	dictionary({}, ({ openDictionary }) => {
		const fr = openDictionary('fr');
		assert.deepEqual(fr.next([]), ['ete', 'a']);
		assert.deepEqual(fr.next(['a']), ['ete', 'être']);
		assert.deepEqual(fr.next(['z', 'a']), ['être']);
		assert.deepEqual(fr.next(['a'], 1), ['ete']);
		assert.deepEqual(fr.next(['none']), []);
	}));

test('the languages are the installed ones, and each has its context', () => {
	dictionary({}, ({ listLanguages, openDictionary }) => {
		assert.deepEqual(
			listLanguages().map(({ code }) => code),
			['fr', 'en']
		);
		assert.throws(() => openDictionary('xx'), {
			message: '@ergopti/dictionary: unknown language « xx »'
		});
	});
	const refuses = (files, message) =>
		dictionary(files, ({ listLanguages }) => assert.throws(() => listLanguages(), { message }));
	refuses(
		{ 'catalog/languages/context_sources.json': { languages: [context('fr')] } },
		'@ergopti/dictionary: no context for en'
	);
	refuses(
		{
			'catalog/languages/words_sources.json': {
				dictionaries: [language('en', { path: 'elsewhere/words.txt' })]
			}
		},
		'@ergopti/dictionary: elsewhere/words.txt is elsewhere'
	);
	const alone = { ...DICTIONARY };
	delete alone['catalog/languages/words_sources.json'];
	withFiles('features/dictionary', 'src/node/index.js', alone, ({ listLanguages }) =>
		assert.equal(listLanguages().length, 1)
	);
});

// =========================
// ======= 2/ Emojis =======
// =========================

const EMOJI = 'catalog/common/emoji';
const LIST = `versions
# People
😀\tgrin
👍\tthumb\t👍🏻 👍🏿
# Animals
🐱\tcat
🐈\tcat two
🐶\tdog
`;
const NAMES = `sourire;grand sourire|joie rire
pouce|œil bien
chat;tête de chat|félin
grand chat|animal
chaton|chien animaux
`;
const emoji = (files, act) =>
	withFiles(
		'features/touch-keyboard',
		'src/node/index.js',
		{ [`${EMOJI}/list.txt`]: LIST, [`${EMOJI}/words.txt`]: NAMES, ...files },
		act
	);

test('the emojis keep their group, their tones and their names', () =>
	emoji({}, ({ listEmoji, LANGUAGES }, reads) => {
		assert.deepEqual([...LANGUAGES], ['fr', 'en', 'de', 'es', 'it', 'pt', 'nl']);
		const list = listEmoji();
		assert.deepEqual(list.slice(0, 3), [
			{
				emoji: '😀',
				group: 'People',
				title: 'grin',
				tones: [],
				names: ['sourire', 'grand sourire']
			},
			{ emoji: '👍', group: 'People', title: 'thumb', tones: ['👍🏻', '👍🏿'], names: ['pouce'] },
			{ emoji: '🐱', group: 'Animals', title: 'cat', tones: [], names: ['chat', 'tête de chat'] }
		]);
		listEmoji();
		assert.equal(reads.length, 2, 'they are read once');
	}));

test('an emoji is found by its name, then a word of it, then their starts', () =>
	emoji({}, ({ searchEmoji }) => {
		const found = (...given) => searchEmoji(...given).map((one) => one.emoji);
		assert.deepEqual(found(' CHAT '), ['🐱', '🐈', '🐶']);
		assert.deepEqual(found('grand'), ['😀', '🐈']);
		assert.deepEqual(found('grand sourire'), ['😀']);
		assert.deepEqual(found('chat animal'), ['🐈']);
		assert.deepEqual(found('rire'), ['😀']);
		assert.deepEqual(found('ani'), ['🐈', '🐶']);
		assert.deepEqual(found('chien  an'), ['🐶']);
		assert.deepEqual([found(''), found('  '), found('none')], [[], [], []]);
		assert.deepEqual(found('chat', 1), ['🐱']);
		assert.deepEqual(found('pou'), ['👍']);
	}));

test('twenty emojis are found at most, and a missing word is told', () => {
	const many = Array.from({ length: 25 }, (_, index) => index);
	emoji(
		{
			[`${EMOJI}/list.txt`]: `v\n${many.map((index) => `e${index}\tt`).join('\n')}\n`,
			[`${EMOJI}/words.txt`]: `${many.map(() => 'same').join('\n')}\n`
		},
		({ searchEmoji, listEmoji }) => {
			assert.equal(searchEmoji('same').length, 20);
			assert.equal(searchEmoji('same', 100).length, 25);
			assert.deepEqual([listEmoji()[0].group, searchEmoji('same')[0].emoji], ['', 'e0']);
		}
	);
	for (const words of [`${NAMES}more\n`, NAMES.split('\n').slice(1).join('\n')])
		emoji({ [`${EMOJI}/words.txt`]: words }, ({ listEmoji }) =>
			assert.throws(() => listEmoji(), {
				message: '@ergopti/touch-keyboard: the emojis and their words differ in number'
			})
		);
});

test('a letter of another script is folded the way it is typed', () =>
	emoji({ [`${EMOJI}/words.txt`]: NAMES.replace('pouce', 'oeil strasse') }, ({ searchEmoji }) => {
		const found = (text) => searchEmoji(text).map((one) => one.emoji);
		assert.deepEqual([found('Œil'), found('Straße'), found('chÂt')[0]], [['👍'], ['👍'], '🐱']);
	}));

// =========================
// ======= 3/ Tables =======
// =========================

const { REGISTER_PATH, LANGUAGES } = require(at('analysis/corpus/src/common/index.js'));
const REGISTER = path.relative(at('analysis/corpus'), REGISTER_PATH).split(path.sep).join('/');
const row = (name, licence = 'CC BY 4.0') => ({
	title: `T ${name}`,
	licence,
	attribution: 'A',
	url: 'U',
	more: 1
});
const COUNTS = {
	format: 'ergopti-count-table',
	words: { a: 1 },
	chars: { b: 2 },
	bigrams: { c: 3 },
	trigrams: { d: 4 }
};
const [one, other] = LANGUAGES;
const key = (code, name) => `catalog/languages/${code}/frequency/${name}`;
const TABLES = {
	[REGISTER]: {
		files: {
			[key(one, 'letters.json')]: row('letters'),
			[key(other, 'words.txt')]: row('words', 'CC BY-SA 3.0'),
			[key(one, 'odd.json')]: row('odd'),
			[key(one, 'closed.json')]: row('closed', 'CC BY-NC 4.0'),
			[key(one, 'bare.json')]: row('bare', 'CC BY'),
			[key(one, 'absent.json')]: row('absent'),
			[key(one, 'other.csv')]: row('csv'),
			[`x/${key(one, 'letters.json')}`]: row('x')
		}
	},
	[key(one, 'letters.json')]: { ...COUNTS, more: 1 },
	[key(other, 'words.txt')]: 'the 12\n\nof 3\n',
	[key(one, 'odd.json')]: { format: 'other' },
	[key(one, 'closed.json')]: COUNTS,
	[key(one, 'bare.json')]: COUNTS,
	[key(one, 'other.csv')]: 'x',
	[`x/${key(one, 'letters.json')}`]: COUNTS
};

test('the tables are the open ones that are here', () =>
	withFiles('analysis/corpus', 'src/node/index.js', TABLES, ({ listTables, readTable }) => {
		const info = (code, name, licence, letters) => ({
			id: `${code}/${name}`,
			language: code,
			title: `T ${name}`,
			licence,
			attribution: 'A',
			url: 'U',
			letters
		});
		const all = [
			info(one, 'letters', 'CC BY 4.0', true),
			info(other, 'words', 'CC BY-SA 3.0', false),
			info(one, 'odd', 'CC BY 4.0', true)
		];
		assert.deepEqual(listTables(), all);
		assert.deepEqual(listTables(other), [all[1]]);
		assert.throws(() => listTables('xx'), {
			message: `@ergopti/corpus: unknown language « xx » (${LANGUAGES.join(', ')})`
		});
		const { format, ...counts } = COUNTS;
		assert.equal(format, 'ergopti-count-table');
		assert.deepEqual(readTable(`${one}/letters`), counts);
		assert.deepEqual(readTable(`${other}/words`), {
			words: { the: 12, of: 3 },
			chars: {},
			bigrams: {},
			trigrams: {}
		});
		assert.throws(() => readTable(`${one}/odd`), {
			message: `@ergopti/corpus: ${one}/odd is no count table`
		});
		assert.throws(() => readTable(`${one}/closed`), {
			message: `@ergopti/corpus: unknown table « ${one}/closed »; see listTables()`
		});
	}));

// ========================
// ======= 4/ Texts =======
// ========================

test('a text is the one of its language, else the English, else the French', () =>
	withFiles(
		'services/i18n',
		'src/node/index.js',
		{
			'catalog/common/locale_order.json': { order: ['de', 'fr', 'en'] },
			'catalog/common/locale_names.json': {
				locales: { de: { name: 'Deutsch' }, fr: { name: 'Français' }, en: { name: 'English' } }
			},
			'locales/de.json': { a: 'Ä', b: '', c: 7, named: 'x {@App} {@app_name2} {@app name} {b}' },
			'locales/en.json': { b: 'B', named: 'no' },
			'locales/fr.json': { b: 'no', c: 'C' }
		},
		({ listLocales, createTranslator }, reads) => {
			assert.deepEqual(listLocales(), [
				{ code: 'de', name: 'Deutsch' },
				{ code: 'fr', name: 'Français' },
				{ code: 'en', name: 'English' }
			]);
			assert.throws(() => createTranslator('xx'), {
				message: '@ergopti/i18n: unknown language « xx »'
			});
			const german = createTranslator('de', { names: { App: 'One', app_name2: 'Two' } });
			assert.deepEqual(['a', 'b', 'c', 'none'].map(german.get), ['Ä', 'B', 'C', 'none']);
			assert.deepEqual(['a', 'b', 'c', 'none'].map(german.has), [true, true, true, false]);
			assert.equal(german.get('named'), 'x One Two {@app name} {b}');
			assert.equal(reads.filter((name) => name === 'locales/de.json').length, 1);
			const bare = createTranslator('de');
			assert.throws(() => bare.get('named'), { message: '@ergopti/i18n: no name for {@App}' });
			assert.equal(createTranslator('fr').get('b'), 'no');
		}
	));

// =========================
// ======= 5/ Models =======
// =========================

test('the models are the ones a computer can hold', () => {
	const entry = at('services/ai/src/common/index.js');
	const catalog = (name) => at('services/ai/catalog/common', name);
	const needs = (ram) => ({ download_gb: ram / 2, ram_gb: ram });
	const doubles = {
		[catalog('api_providers.json')]: {
			provider_order: ['b', 'a'],
			providers: {
				a: { label: 'A', format: 'f', more: 1 },
				b: { label: 'B', base_url: 'u', default_model: 'm', format: 'g' }
			}
		},
		[catalog('local_servers.json')]: {
			server_order: ['s'],
			servers: { s: { label: 'S', base_url: 'v', more: 1 } }
		},
		[catalog('models.json')]: [
			{
				label: 'Maker',
				families: [
					{
						label: 'Family',
						models: [
							{
								name: 'small',
								type: 'chat',
								urls: ['x'],
								hardware_requirements: { mlx: needs(4), ollama: needs(8) }
							},
							{ name: 'big', type: 'chat', urls: [], hardware_requirements: { mlx: needs(64) } },
							{ name: 'unknown', type: 'chat', urls: [] }
						]
					}
				]
			}
		]
	};
	const kept = {};
	for (const file of [entry, ...Object.keys(doubles)]) {
		kept[file] = require.cache[file];
		delete require.cache[file];
		if (doubles[file]) require.cache[file] = { id: file, loaded: true, exports: doubles[file] };
	}
	try {
		const { listProviders, listLocalServers, listModels } = require(entry);
		assert.deepEqual(listProviders(), [
			{ id: 'b', label: 'B', baseUrl: 'u', defaultModel: 'm', format: 'g' },
			{ id: 'a', label: 'A', baseUrl: null, defaultModel: null, format: 'f' }
		]);
		assert.deepEqual(listLocalServers(), [{ id: 's', label: 'S', baseUrl: 'v' }]);
		const names = (given) => listModels(given).map(({ name }) => name);
		assert.deepEqual(listModels({ maxRamGb: 4 }), [
			{
				name: 'small',
				maker: 'Maker',
				family: 'Family',
				type: 'chat',
				memory: { mlx: { downloadGb: 2, ramGb: 4 }, ollama: { downloadGb: 4, ramGb: 8 } },
				urls: ['x']
			}
		]);
		assert.deepEqual(names(), ['small', 'big']);
		assert.deepEqual(names({ engine: 'ollama' }), ['small']);
		assert.deepEqual(names({ engine: 'ollama', maxRamGb: 4 }), []);
		assert.deepEqual(names({ engine: 'mlx', maxRamGb: 64 }), ['small', 'big']);
		assert.deepEqual(names({ maxRamGb: 3 }), []);
	} finally {
		for (const [file, module] of Object.entries(kept))
			if (module) require.cache[file] = module;
			else delete require.cache[file];
	}
});

// =============================
// ======= 6/ Hotstrings =======
// =============================

/** A catalog of hotstrings in a folder of its own, written as JSON. */
function hotstrings(act) {
	const root = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-catalog-'));
	const write = (name, value) => {
		const file = path.join(root, name);
		fs.mkdirSync(path.dirname(file), { recursive: true });
		fs.writeFileSync(file, typeof value === 'string' ? value : JSON.stringify(value));
	};
	const rule = (output, more) => ({ output, is_word: true, auto_expand: false, ...more });
	write('common/catalogue/_index.toml', {
		menu: { categories_order: ['magickey', 'symbols'] },
		languages: { order: ['french'], french: { locale: 'fr', categories_order: ['mail'] } }
	});
	write('common/catalogue/magickey.toml', {
		_meta: { sections_order: ['one', 'in_code'], sections: { one: { en: 'One' } } },
		one: [
			{ a: rule('A'), b: rule('B', { is_case_sensitive: true, conflicts: ['x'] }) },
			{ c: rule('C', { is_case_sensitive_strict: true, auto_expand: true, is_word: false }) }
		]
	});
	write('common/catalogue/symbols.toml', {
		_meta: { sections_order: ['keys', 'names'] },
		keys: [{ k: rule('a{Enter}') }],
		names: [{ n: rule('a{Left 2}') }]
	});
	write('languages/french/mail.toml', {
		_meta: { sections_order: ['pro'] },
		pro: [{ m: rule('M') }]
	});
	const licenses = { 'symbols.keys': { license: 'L', credit: 'C', url: 'U' } };
	return Promise.resolve(act({ root, write, licenses })).finally(() =>
		fs.rmSync(root, { recursive: true, force: true })
	);
}
const own = { license: 'MIT', credit: 'Ergopti', url: null };
const INFOS = [
	{ id: 'magic_key.one', language: null, title: { en: 'One' }, count: 3, ...own },
	{ id: 'symbols.keys', language: null, title: {}, count: 1, license: 'L', credit: 'C', url: 'U' },
	{ id: 'symbols.names', language: null, title: {}, count: 1, ...own },
	{ id: 'french_mail.pro', language: 'fr', title: {}, count: 1, ...own }
];

/** What both entries of the hotstrings answer for that catalog. */
function holds({ listSections, readSection }) {
	assert.deepEqual(listSections(), INFOS);
	assert.deepEqual(listSections('fr'), [INFOS[3]]);
	assert.deepEqual(listSections(null), INFOS.slice(0, 3));
	assert.throws(() => listSections('xx'), { message: 'hotstring catalog: no section in « xx »' });
	const rule = (trigger, output, more) => ({
		trigger,
		output,
		wordStart: true,
		immediate: false,
		caseSensitive: false,
		conformCase: true,
		conflicts: [],
		...more
	});
	assert.deepEqual(readSection('magic_key.one'), [
		rule('a', 'A'),
		rule('b', 'B', { conformCase: false, conflicts: ['x'] }),
		rule('c', 'C', { wordStart: false, immediate: true, caseSensitive: true, conformCase: false })
	]);
	assert.throws(() => readSection('magic_key.in_code'), {
		message: 'hotstring catalog: unknown section « magic_key.in_code »; see listSections()'
	});
	for (const [id, output] of [
		['symbols.keys', 'a{Enter}'],
		['symbols.names', 'a{Left 2}']
	])
		assert.throws(() => readSection(id), {
			message: `hotstring catalog: ${id} presses a key in "${output}"`
		});
}

test('a catalog of hotstrings lists its sections and reads their rules', () =>
	hotstrings(async ({ root, licenses }) => {
		const file = at('features/hotstrings/src/node/catalog.js');
		const { createCatalog } = await import(pathToFileURL(file).href);
		holds(createCatalog({ root, parse: JSON.parse, licenses }));
	}));

test('the installed package reads the catalog beside it', () =>
	hotstrings(async ({ root, write, licenses }) => {
		const from = at('features/hotstrings/src');
		for (const name of ['node/catalog.js', 'node/installed_catalog.js'])
			write(`src/${name}`, fs.readFileSync(path.join(from, name), 'utf8'));
		for (const name of fs.readdirSync(path.join(from, 'web')))
			if (name.endsWith('.js'))
				write(`src/web/${name}`, fs.readFileSync(path.join(from, 'web', name), 'utf8'));
		write('package.json', { type: 'module' });
		write('src/node/smol-toml.cjs', 'exports.parse = JSON.parse;');
		write('src/node/section_licenses.json', { sections: licenses });
		holds(await import(pathToFileURL(path.join(root, 'src/node/installed_catalog.js')).href));
	}));

// ==================================
// ======= 7/ In the browser ========
// ==================================

test('the names of the keys are read both ways, and nothing is guessed', async () => {
	const file = at('features/tap-hold/src/web/keys.js');
	const { createKeyNames } = await import(pathToFileURL(file).href);
	const names = createKeyNames({
		catalog: [
			{ id: 'caps_lock', code: 'CapsLock' },
			{ id: 'alt_left', code: 'AltLeft' }
		],
		modifier_keys: { alt_left: { role: 'alt' } }
	});
	assert.deepEqual(['CapsLock', 'KeyA'].map(names.keyOfCode), ['caps_lock', 'KeyA']);
	assert.deepEqual(['caps_lock', 'x'].map(names.codeOfKey), ['CapsLock', 'x']);
	assert.deepEqual(['alt_left', 'caps_lock'].map(names.modifierRole), ['alt', null]);
	assert.deepEqual([...names.catalogIds], ['caps_lock', 'alt_left']);
	assert.ok(Object.isFrozen(names));
	for (const odd of ['', undefined, 7]) {
		assert.throws(() => names.keyOfCode(odd), {
			name: 'TypeError',
			message: 'a KeyboardEvent.code is required'
		});
		assert.throws(() => names.codeOfKey(odd), {
			name: 'TypeError',
			message: 'a key name is required'
		});
	}
	for (const odd of [
		undefined,
		{ modifier_keys: {} },
		{ catalog: 'x', modifier_keys: {} },
		{ catalog: [] }
	])
		assert.throws(() => createKeyNames(odd), {
			message: 'createKeyNames needs the generated TAP_HOLD_DATA'
		});
	const entry = await import(pathToFileURL(at('features/tap-hold/src/web/index.js')).href);
	const preset = { a: { tap: 'b' } };
	const copy = entry.recommendedBindings({ preset });
	assert.deepEqual(copy, preset);
	assert.notEqual(copy.a, preset.a, 'the caller may change its own');
	assert.deepEqual(entry.recommendedBindings(), entry.TAP_HOLD_DATA.preset);
	for (const odd of [null, {}])
		assert.throws(() => entry.recommendedBindings(odd), {
			name: 'TypeError',
			message: 'the data has no preset'
		});
});

test('the sums ask the shared core in its own memory', async () => {
	const { openSums } = await import(pathToFileURL(at('core/ergopti-core/src/web/index.mjs')).href);
	const memory = { buffer: new ArrayBuffer(8192) };
	const asked = [];
	const core = (version, answer) => ({
		memory,
		ergopti_core_abi_version: () => version,
		ergopti_buffer: (size) => (asked.push(size), size === 4096 ? 100 : 5000),
		ergopti_sum(input, written, separator, output, capacity) {
			const text = Buffer.from(memory.buffer, input, written).toString();
			asked.push([text, separator, capacity]);
			if (typeof answer === 'number') return answer;
			return new TextEncoder().encodeInto(answer, new Uint8Array(memory.buffer, output)).written;
		}
	});
	const { instantiate } = WebAssembly;
	const open = async (...given) => {
		WebAssembly.instantiate = async (bytes) => {
			assert.equal(bytes, 'bytes');
			return { instance: { exports: core(...given) } };
		};
		try {
			return await openSums('bytes');
		} finally {
			WebAssembly.instantiate = instantiate;
		}
	};
	const sums = await open(1, '62,5 €');
	assert.equal(sums.sum('é 1+1=', ','), '62,5 €');
	assert.deepEqual(asked, [4096, 64, ['é 1+1=', 44, 64]]);
	assert.equal(sums.sum('x'.repeat(4096), ','), '62,5 €');
	assert.throws(() => sums.sum('x'.repeat(4097), ','), {
		message: 'a text over 4096 bytes reached the sums'
	});
	assert.equal((await open(1, -1)).sum('1', '.'), null);
	assert.equal((await open(1, 0)).sum('1', '.'), '');
	const refused = await open(1, -2);
	assert.throws(() => refused.sum('1', '.'), { message: 'the shared core refused the call: -2' });
	await assert.rejects(open(2, ''), {
		message: 'the shared core speaks interface 2, this adapter 1'
	});
});

// ==================================
// ======= 8/ Trying a layout =======
// ==================================

test('a layout is typed as its rows and its dead keys say', () => {
	const file = path.join(repoPaths.REPO_ROOT, 'apps/lab/src/common/layout_try/typing.js');
	const { create, LEVELS } = pageScripts([file])('LAYOUT_TRY_TYPING');
	assert.deepEqual(plain(LEVELS), ['base', 'shift', 'altgr', 'shift_altgr']);
	const layout = {
		id: 'mine',
		rows: {
			KeyA: ['a', 'A', 'æ', 'Æ'],
			KeyI: ['i', 'İ', '1', '1'],
			KeyE: ['e', 'E'],
			Quote: [{ dead: 'hat' }, { dead: 'dots' }, null, ''],
			KeyX: [{ dead: 'none' }],
			Space: [' ']
		},
		dead: {
			hat: { ' ': '^', a: 'â', 'dead:dots': { dead: 'both' }, e: { dead: 'lost' } },
			dots: { a: 'ä', 'dead:hat': 'x' },
			both: { ' ': '~', a: 'ấ' }
		}
	};
	const typist = create(layout);
	const press = (code, held) => plain(typist.press(code, held));
	const typed = (text, pending = null) => ({ owned: true, text, pending });
	assert.deepEqual(press('KeyA'), typed('a'));
	assert.deepEqual(press('KeyA', { shift: true }), typed('A'));
	assert.deepEqual(press('KeyA', { altgr: true }), typed('æ'));
	assert.deepEqual(press('KeyA', { altgr: true, shift: true }), typed('Æ'));
	assert.deepEqual(press('KeyA', { caps: true }), typed('A'));
	assert.deepEqual(press('KeyA', { caps: true, altgr: true }), typed('Æ'));
	assert.deepEqual(press('KeyA', { caps: true, shift: true }), typed('A'));
	assert.deepEqual(press('KeyI', { caps: true }), typed('i'), 'Caps Lock shifts plain letters');
	assert.deepEqual(press('KeyI', { caps: true, altgr: true }), typed('1'));
	assert.deepEqual(press('Quote', { caps: true }), typed('', 'hat'));
	assert.equal(typist.pending(), '^');
	assert.deepEqual(press('Enter'), { owned: false, text: '', pending: 'hat' });
	assert.deepEqual(press('KeyA'), typed('â'));
	assert.equal(typist.pending(), null);
	press('Quote');
	assert.deepEqual(press('KeyI'), typed('^i'), 'without a rule, both are typed');
	press('Quote');
	assert.deepEqual(press('Quote', { altgr: true }), typed('', 'hat'), 'an empty key types nothing');
	assert.deepEqual(press('Quote', { altgr: true, shift: true }), typed('', 'hat'));
	assert.deepEqual(press('Quote', { shift: true }), typed('', 'both'));
	assert.deepEqual(press('KeyA'), typed('ấ'));
	press('Quote', { shift: true });
	assert.equal(typist.pending(), '');
	assert.deepEqual(press('Quote'), typed('x'));
	press('Quote', { shift: true });
	assert.deepEqual(press('Quote', { shift: true }), typed('', 'dots'));
	assert.deepEqual(press('KeyI'), typed('i'));
	press('Quote');
	assert.deepEqual(press('Quote'), typed('^', 'hat'));
	typist.reset();
	assert.deepEqual(press('Space'), typed(' '));
	const undeclared = (name) => ({
		message: `layout try: mine names the undeclared dead key ${name}`
	});
	assert.throws(() => press('KeyX'), undeclared('none'));
	press('Quote');
	assert.throws(() => press('KeyE'), undeclared('lost'));
	press('Quote');
	assert.throws(() => press('KeyX'), undeclared('none'));
	assert.deepEqual([typist.owns('KeyA'), typist.owns('toString')], [true, false]);
	assert.deepEqual(
		['base', 'shift', 'altgr', 'shift_altgr'].map((level) => typist.legend('Quote', level)),
		['^', '', '', '']
	);
	assert.deepEqual([typist.legend('KeyA', 'altgr'), typist.legend('Enter', 'base')], ['æ', '']);
	assert.throws(() => typist.legend('KeyA', 'other'), { message: 'layout try: no level other' });
	assert.deepEqual(
		[undefined, { shift: true }, { altgr: true }, { shift: true, altgr: true }].map(typist.level),
		plain(LEVELS)
	);
	assert.deepEqual(plain(create({ id: 'bare', rows: { KeyA: ['a'] } }).press('KeyA')), typed('a'));
	for (const odd of [undefined, { rows: {} }, { id: 'x' }, { id: 'x', rows: 'y' }])
		assert.throws(() => create(odd), { message: 'layout try: a layout needs an id and its rows' });
});
