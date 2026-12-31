// tools/test/outside_lots/pages/package_entries.test.cjs

/**
 * ==============================================================================
 * MODULE: Package Entries Test
 * DESCRIPTION:
 * The site and other programs read our languages, emojis, tables, texts and models
 * through the entry of each package. Each entry is given a small catalog of its own
 * here, so that every rule of its reading is seen: what is kept, its order, and what
 * is refused by name.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const path = require('node:path');
const { test } = require('node:test');
const { at, withFiles } = require('../support/package_files.cjs');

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
	withFiles('features/dictionary', 'node/index.js', { ...DICTIONARY, ...files }, act);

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
		'node/index.js',
		{ [`${EMOJI}/list.txt`]: LIST, [`${EMOJI}/words.txt`]: NAMES, ...files },
		act
	);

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

test('the most frequent accents come first, and a comment refuses no word', () =>
	dictionary(
		{
			'words_fr.txt': WORDS.replace('noël noel', 'noel noël').replace('ete x', 'ete x #tag'),
			'refused.txt': '#tag\nx\n'
		},
		({ openDictionary }) => {
			const fr = openDictionary('fr');
			assert.deepEqual(fr.accents('noel'), ['noël', 'noel']);
			assert.deepEqual([fr.complete('#t'), fr.complete('x')], [['#tag'], []]);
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

test('a word typed with a straight apostrophe is followed as the curly one', () =>
	dictionary({ 'context.txt': CONTEXT.replace('^ a\t', '^ l’a\t') }, ({ openDictionary }) => {
		const fr = openDictionary('fr');
		assert.deepEqual([fr.next(["L'a"]), fr.next(['l’a'])], [['ete'], ['ete']]);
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
	withFiles('features/dictionary', 'node/index.js', alone, ({ listLanguages }) =>
		assert.equal(listLanguages().length, 1)
	);
});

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
	emoji(
		{ [`${EMOJI}/words.txt`]: NAMES.replace('pouce|œil', 'oeil strasse|') },
		({ searchEmoji }) => {
			const found = (text) => searchEmoji(text).map((one) => one.emoji);
			assert.deepEqual([found('Œil'), found('Straße'), found('chÂt')[0]], [['👍'], ['👍'], '🐱']);
		}
	));

test('the better an emoji answers, the sooner it comes, wherever the list has it', () => {
	const found = (names, text) => {
		const list = names.map((_, index) => `e${index}\tt`).join('\n');
		let answer;
		emoji(
			{ [`${EMOJI}/list.txt`]: `v\n${list}\n`, [`${EMOJI}/words.txt`]: `${names.join('\n')}\n` },
			({ searchEmoji }) => (answer = searchEmoji(text).map((one) => one.emoji))
		);
		return answer;
	};
	assert.deepEqual(found(['a|chaton', 'b|chat', 'chaton', 'grand chat', 'chat'], 'chat'), [
		'e4',
		'e3',
		'e2',
		'e1',
		'e0'
	]);
	assert.deepEqual(found(['chat grand', 'grand chat'], 'grand chat'), ['e1', 'e0']);
	assert.deepEqual(found(['grand chat', 'chat;grand'], 'chat grand'), ['e1', 'e0']);
	assert.deepEqual(found(['chat', 'chien'], 'mutated'), []);
});

test('the tables are the open ones that are here', () =>
	withFiles('analysis/corpus', 'node/index.js', TABLES, ({ listTables, readTable }) => {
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

test('a text is the one of its language, else the English, else the French', () =>
	withFiles(
		'services/i18n',
		'node/index.js',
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

test('the generator hands each layout to its part, with the keys beside it', () => {
	const part = (name) => require(at('layout/generator/src/common/kbd-dll', `${name}.cjs`));
	const doubles = [
		[part('klc'), 'fromKlc', (klc) => ({ klc })],
		[part('reader'), 'readDll', (dll, options) => ({ layout: { dll, options }, more: 1 })],
		[part('pe-writer'), 'writeDlls', (x86) => ({ x86, wow64: 2, x64: 3, arm64: 4, more: 5 })],
		[part('model'), 'check', (layout) => ({ checked: layout })],
		[part('source'), 'fromSource', (source, more) => ({ model: { source, more }, omitted: ['o'] })],
		[part('source'), 'toSource', (layout, more) => ({ layout, more })]
	].map(([owner, name, double]) => {
		const kept = owner[name];
		owner[name] = double;
		return () => (owner[name] = kept);
	});
	const physicalKeys = { KeyA: 1 };
	try {
		withFiles(
			'layout/generator',
			'node/index.js',
			{ 'data/physical_keys.json': physicalKeys },
			(entry) => {
				assert.deepEqual(entry.readKlc('k'), { klc: 'k' });
				assert.deepEqual(entry.readDll('d'), { dll: 'd', options: { foreign: true } });
				assert.deepEqual(entry.buildDlls(1), { x86: 1, wow64: 2, x64: 3, arm64: 4 });
				assert.deepEqual(entry.checkLayout('l'), { checked: 'l' });
				assert.deepEqual(entry.fromSource('s'), {
					layout: { source: 's', more: { physicalKeys } },
					omitted: ['o']
				});
				assert.deepEqual(entry.toSource('l', { id: 'i', name: 'n', other: 1 }), {
					layout: 'l',
					more: { id: 'i', name: 'n', physicalKeys }
				});
			}
		);
	} finally {
		for (const restore of doubles) restore();
	}
});
