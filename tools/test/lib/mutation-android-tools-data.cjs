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

const products = require('#products');
const fs = require('node:fs');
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
	texts: { stats: { empty: 'Rien' }, settings: { missing: '{name}, not on {system}' } },
	mail: { most: 1 },
	chords: { least: 2 },
	drawn: { elision: 20 },
	strikes: { kind: 'Which one' },
	loops: { letters: ['a'] },
	dates: { on: true },
	caps_word: { ends: [' '] },
	dictation: { languages: [{ language: 'fr' }] },
	statistics: { periods: [{ days: 1, name: 'Today' }], figures: [{ id: 'keys', name: 'Keys' }] },
	situations: {
		...{ limit: { steady: 2 }, drawing: { high: 5 }, table: 'phone.situations', mark: '@' },
		situations: [{ id: 'narrow', name: 'Narrow' }],
		...{ usual: {}, pages: ['main'] }
	},
	'settings/choices': { sizes: [{ id: 'big', name: 'Big' }] },
	'settings/profiles': { profiles: [{ id: 'simple', set: ['sound'] }] },
	'settings/config': {
		table: 'phone',
		stamp: '_meta.schema_version',
		desktop: [{ id: 'sound', path: 'keys.sound' }],
		groups: [{ begins: 'family_', table: 'hotstrings.groups' }],
		apart: ['mine'],
		apartBegins: ['own_'],
		own: ['last']
	}
};
const CLIPBOARD_DATA = { days: [{ count: 7, name: 'A week' }] };
/** One page, which the only button of the bar opens. */
const MENU = {
	menu: [{ id: 'main', title: 'Main', help: 'All of it', words: 'everything', pages: [] }],
	buttons: ['main']
};
const PAGES = {
	stored: [{ id: 'wallpaper', default: '' }],
	...MENU,
	pages: {
		main: [
			{
				rows: [
					{ id: 'sound', type: 'switch' },
					{ id: 'height', type: 'slider', min: 1, max: 9, perMode: true },
					{ id: 'wideFrom', type: 'slider', min: 3, max: 8, perMode: true },
					{ id: 'theme', type: 'choice', default: 'dark', choices: 'look.themes' },
					{ id: 'size', type: 'choice', default: 'big', choices: 'choices.sizes' },
					{ id: 'days', type: 'choice', default: 7, choices: 'clipboard.days' }
				]
			}
		]
	}
};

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
	[`${products.name('app', 'slug')}.shared`, 'settings/data/config_schema/migrations.toml'],
	[`${products.name('app', 'slug')}.shared`, 'hotstrings/data/typography.json']
];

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
	for (const parts of REAL)
		plant(parts.join('/'), fs.readFileSync(repoPaths.abs(...parts), 'utf8'));
	// The pages of a phone come from the one owner both phones share, as it is: it reads the sandbox's files.
	plant(
		'tools.lib/menu/phone-pages.cjs',
		`module.exports = require(${JSON.stringify(repoPaths.abs('tools.lib', 'menu', 'phone-pages.cjs'))});\n`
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

module.exports = { MENU, plantSharedData, TOUCH };
