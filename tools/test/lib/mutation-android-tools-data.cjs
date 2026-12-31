// tools/test/lib/mutation-android-tools-data.cjs

/**
 * ==============================================================================
 * MODULE: Android Tools Shared Data
 * DESCRIPTION:
 * Small stand-ins of the data the phone keyboards share: the touch keyboard's
 * JSON files and the clipboard's, which the real make-data.cjs reads in the
 * sandbox for both tools.
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');

const products = require('#products');
const repoPaths = require('../../lib/repo-paths.cjs');

const TOUCH = `${repoPaths.rel('packages')}/features/touch-keyboard/catalog/common`;
// The sandbox names its folders by path id.
const CLIPBOARD = 'clipboard.package/catalog/common/clipboard.json';

const WRAPS = `${products.name('app', 'slug')}.shared/keyboard/data/wrap_symbols/wrap_symbols.json`;
const WRAPS_DATA = {
	groups: [
		{
			...{ i18n: 'menu.shortcuts.wrap_group_quotes', default_enabled: true },
			pairs: [{ left: '«', right: '»' }]
		}
	]
};

/** The two numbers a real tool packs the names of the emojis with: another width would read them wrong. */
const TUNING = JSON.parse(
	fs.readFileSync(
		repoPaths.abs('packages', 'features/touch-keyboard/catalog/common/tuning.json'),
		'utf8'
	)
);

const SHARED = {
	shapes: { key_width: 2 },
	arrangements: { names: ['azerty'] },
	look: { accent: '#0a0b0c', themes: [{ id: 'dark', name: 'Dark' }] },
	typing: { titles: ['M'] },
	practice: { words: ['est'] },
	themes: { groups: [{ id: 'light', name: 'Light' }] },
	morse: { dot: 100 },
	braille: { cells: ['a'] },
	emoji: { usual: 'a' },
	gestures: { androidOnly: ['a'] },
	tuning: { emojiNames: TUNING.emojiNames, hotstrings: { delay: 11 }, stats: { most: 0.5 } },
	texts: { stats: { empty: 'Rien' } },
	mail: { most: 1 },
	chords: { least: 2 },
	drawn: { elision: 20 },
	strikes: { kind: 'Which one' },
	loops: { letters: ['a'] },
	dates: { on: true },
	caps_word: { ends: [' '] },
	fresh_words: { soon: 'Bientôt' },
	dictation: { languages: [{ language: 'fr' }] },
	statistics: { periods: [{ days: 1, name: 'Today' }], figures: [{ id: 'keys', name: 'Keys' }] },
	'settings/choices': { sizes: [{ id: 'big', name: 'Big' }] },
	'settings/profiles': { profiles: [{ id: 'simple', set: ['sound'] }] }
};
const CLIPBOARD_DATA = { days: [{ count: 7, name: 'A week' }] };
const PAGES = {
	stored: [{ id: 'wallpaper', default: '' }],
	pages: {
		main: [
			{
				rows: [
					{ id: 'sound', type: 'switch' },
					{ id: 'height', type: 'slider', min: 1, max: 9, perMode: true },
					{ id: 'theme', type: 'choice', default: 'dark', choices: 'look.themes' },
					{ id: 'size', type: 'choice', default: 'big', choices: 'choices.sizes' },
					{ id: 'days', type: 'choice', default: 7, choices: 'clipboard.days' }
				]
			}
		]
	}
};

/** The rules of the files of the languages, and a list whose seal says who signed it. */
const LANGUAGE_CATALOG = `const POLICY = {
	catalog: { file: 'list.txt' },
	kinds: { words: { format: 1, by_language: true, parts: ['list'] } },
	usual_layouts: { sources: ['bare', 'registry'], ids: ['three'] }
};
module.exports = {
	loadPolicy: () => POLICY,
	buildPolicy: () => POLICY,
	addressOf: () => 'https://example.org/list.txt',
	seal: (policy, catalog, secret) =>
		Buffer.from('list of ' + catalog.of + (secret.includes('PRIVATE KEY') ? ', signed' : ''))
};
`;
/** The maker of these files: those of this build, or the published ones, for the languages asked. */
const LANGUAGE_BUILDER = `const fs = require('node:fs');
const path = require('node:path');
const taken = (list, languages) =>
	new Map([['list.txt', list], ...languages.map((language) => ['words.' + language + '.gz', Buffer.from(language)])]);
module.exports = {
	next: () => ({ catalog: { of: 'this build' }, files: taken(Buffer.from(''), ['fr', 'en']) }),
	carried: async (policy, key, languages, download) =>
		taken(await download('https://example.org/list.txt'), languages.length ? languages : ['fr', 'en']),
	readFrom: (folder) => async (address) => fs.readFileSync(path.join(folder, path.basename(address)))
};
if (require.main === module) {
	const [command, folder, ...languages] = process.argv.slice(2);
	if (command !== 'carry') throw new Error(command);
	fs.mkdirSync(folder);
	for (const [name, bytes] of taken(Buffer.from('published list'), languages.length ? languages : ['fr', 'en']))
		fs.writeFileSync(path.join(folder, name), bytes);
}
`;

/**
 * What the texts of the shortcuts, the workflows and the French spaces are made of, as it is: their rules hold these files to one
 * another, so stand-ins would only repeat them.
 */
const REAL = [
	['shortcuts', 'catalog/common/shortcut_sequences.json'],
	['workflows', 'catalog/common/steps.json'],
	['workflows', 'catalog/common/phone.json'],
	['actions', 'catalog/common/send_keys.json'],
	['actions', 'catalog/common/modifier_chords.json'],
	['actions', 'catalog/common/slot_roles.json'],
	['i18n.package', 'locales/fr.json'],
	['dictionary.package', 'catalog/common/constants.toml'],
	['dictionary.package', 'src', 'common/engine/learned_share.lua'],
	[`${products.name('app', 'slug')}.shared`, 'layouts/data/keycodes/key_names.json'],
	[`${products.name('app', 'slug')}.shared`, 'core/timing/data/constants.toml'],
	[`${products.name('app', 'slug')}.shared`, 'hotstrings/data/typography.json']
];

/** Plants the three tools of the files of the languages, which every build of the app loads. */
function plantLanguageFiles(plant) {
	plant('tools.lib/language-file-catalog.cjs', LANGUAGE_CATALOG);
	plant('tools.lib/language-file-contents.cjs', 'module.exports = { contents: () => [] };\n');
	plant('tools.build/build-language-files.cjs', LANGUAGE_BUILDER);
}

/**
 * Plants every shared data file of the sandbox.
 * @param {Function} plant The sandbox's writer.
 * @param {object[]} families The hotstring families offered, each {id, on}.
 */
function plantSharedData(plant, families = [{ id: 'fam', on: true }]) {
	const json = (file, value) => plant(file, JSON.stringify(value));
	for (const [name, value] of Object.entries(SHARED)) json(`${TOUCH}/${name}.json`, value);
	json(`${TOUCH}/hotstrings.json`, { families });
	json(`${TOUCH}/settings/pages.json`, PAGES);
	json(CLIPBOARD, CLIPBOARD_DATA);
	json(WRAPS, WRAPS_DATA);
	json('hotstrings/_generated/web/catalogue/index.json', {
		families: [{ id: 'fam' }, { id: 'french', language: 'fr' }]
	});
	json('updater.package/catalog/common/asset_signing.json', {
		...{ signature_bytes: 64, public_key_spki_base64: 'the published key' }
	});
	plantLanguageFiles(plant);
	for (const parts of REAL)
		plant(parts.join('/'), fs.readFileSync(repoPaths.abs(...parts), 'utf8'));
	plant(
		'tools.lib/zip-file.cjs',
		fs.readFileSync(repoPaths.abs('tools.lib', 'zip-file.cjs'), 'utf8')
	);
	// The packed words come from the one owner the computers share, run on the sandbox's catalog.
	plant(
		'tools.lib/published-words.cjs',
		fs.readFileSync(repoPaths.abs('tools.lib', 'published-words.cjs'), 'utf8').replace(
			"require('./repo-paths.cjs')",
			// The sandbox keeps the dictionary package where the features are.
			`{ abs: (anchor, ...parts) => require('../fake-paths.cjs').abs(...(anchor === 'dictionary.package' ? [${JSON.stringify(repoPaths.rel('dictionary.package'))}] : [anchor]), ...parts) }`
		)
	);
}

module.exports = { plantLanguageFiles, plantSharedData, TOUCH };
