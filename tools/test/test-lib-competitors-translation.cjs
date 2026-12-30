// tools/test/test-lib-competitors-translation.cjs

/**
 * ==============================================================================
 * MODULE: Competitors Translation Test
 * DESCRIPTION:
 * Translates planted comparisons: which sentences the website shows, which need a
 * translation, what a version keeps, and what a translation is refused for.
 *
 * ROOT CAUSE ENCODED:
 * A sentence the site shows but this list forgets stays in English on a French
 * page, and the gate that reads the list says nothing.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const repoPaths = require('../lib/repo-paths.cjs');
const translation = require('../lib/site/competitors/competitors-translation.cjs');

const PACKAGED = `${repoPaths.rel('packages')}/features/alpha`;
const product = (extra) => ({
	name: 'Planted',
	url: 'https://planted.example.org/',
	version: 'Planted 2.1',
	checked: '2026-12-21',
	platforms: ['web', 'macos', 'firmware', 'service'],
	category: 'remapper',
	price: 'free',
	...extra
});
const entry = (id, extra) => ({
	id,
	features: [],
	better: [],
	taken: [],
	differences: [],
	...extra
});
const file = (dir, ...competitors) => ({
	dir,
	module: path.posix.basename(dir),
	file: { competitors }
});
const said = {
	summary: 'Summary.',
	better: ['Better.'],
	differences: ['Different.'],
	notes: 'Noted.',
	taken: [{ what: 'Taken.', ref: 'branch:x' }]
};
const references = [
	{ label: 'Label.', url: 'https://x.example.org/', why: 'Why.' },
	{ label: 'Two.', url: 'https://y.example.org/' }
];

/** The problems translating with the given texts by folder raises, without their title. */
function problems(files, texts = {}) {
	try {
		translation.translate(files, new Map(Object.entries(texts)), 'fr');
		return [];
	} catch (error) {
		const [title, ...lines] = error.message.split('\n  ');
		assert.equal(title, 'invalid translations:', error.stack);
		return lines;
	}
}
const missing = (dir, ...texts) =>
	texts.map((text) => `${dir}/competitors.fr.json: « ${text} » is missing`);

// An application shows what compares; a package shows its whole README.
const app = file('apps/beta', entry('one', { product: product({ references }), ...said }));
assert.deepEqual(
	problems([app]),
	missing('apps/beta', 'Summary.', 'Better.', 'Different.', 'free')
);
const pack = file(PACKAGED, entry('one', { product: product({ references }), ...said }));
assert.deepEqual(
	problems([pack]),
	missing(
		PACKAGED,
		'Summary.',
		'Better.',
		'Different.',
		'free',
		'Noted.',
		'Taken.',
		'Label.',
		'Why.',
		'Two.'
	)
);
const uncategorised = product({ references, category: undefined });
assert.deepEqual(
	problems([file('apps/beta', entry('one', { product: uncategorised, ...said }))]),
	[]
);
assert.equal(
	problems([file(PACKAGED, entry('one', { product: uncategorised, ...said }))]).length,
	9
);
assert.deepEqual(
	problems([file('apps/site', entry('one', { product: product(), ...said }))]),
	[],
	'the module that judges web sites is not compared'
);
assert.equal(
	problems([file(`x/${PACKAGED}`, entry('one', { product: uncategorised, ...said }))]).length,
	0
);

// Our own side is shown with the family it belongs to, but for the web sites'.
const ours = { description: 'Ours.', strengths: ['Quick.'], weaknesses: [], best_for: 'All.' };
const withOurs = (dir) => ({ ...file(dir), file: { competitors: [], ours } });
assert.deepEqual(
	problems([withOurs('apps/beta')]),
	missing('apps/beta', 'Ours.', 'Quick.', 'All.')
);
assert.deepEqual(problems([withOurs('apps/site')]), []);

// The product's own words are translated beside the product, not where it is named.
assert.deepEqual(
	problems([
		file('apps/beta', entry('one', { product: product({ category: undefined }) })),
		file(PACKAGED, entry('one', { product_ref: 'apps/beta', better: ['Better.'] }))
	]),
	[...missing('apps/beta', 'free'), ...missing(PACKAGED, 'Better.')]
);

// A version is translated by its words only.
for (const [version, words, expected] of [
	['Planted 2.1', null, 'Planted 2.1'],
	['Planted v1.13.0 (git tag)', 'git tag', 'Planted v1.13.0 (MOTS)'],
	['Planted v1.13.0 (Git 2)', null, 'Planted v1.13.0 (Git 2)'],
	['Planted (web app)', null, 'Planted (web app)'],
	['no version is published', 'no version is published', 'MOTS'],
	['Planted beta', 'Planted beta', 'MOTS'],
	['Planted tag', 'Planted tag', 'MOTS'],
	['Planted 2.1 (tag) more', 'Planted 2.1 (tag) more', 'MOTS 2,1'],
	['Planted 2b (git tag)', 'git tag', 'Planted 2b (MOTS)'],
	['Planted null 2', null, 'Planted null 2'],
	['Planted versions', null, 'Planted versions'],
	['Nothing 3', null, 'Nothing 3'],
	['Alphabeta 3', null, 'Alphabeta 3']
]) {
	const files = [
		file('apps/beta', entry('one', { product: product({ version, price: undefined }) }))
	];
	assert.deepEqual(problems(files), words ? missing('apps/beta', words) : [], version);
	const texts = words ? { [words]: /\d/.test(words) ? 'MOTS 2,1' : 'MOTS' } : {};
	const all = translation.translate(files, new Map([['apps/beta', texts]]), 'fr');
	assert.equal(all[version], expected, version);
}
// A dollar sign of the translation is text, and the words are sorted.
const remark = [
	file('apps/zed', entry('two', { product: product({ version: 'Zed 1', price: 'zero' }) })),
	file('apps/beta', entry('one', { product: product({ version: 'B 2 (tag)', price: 'free' }) }))
];
assert.deepEqual(
	Object.entries(
		translation.translate(
			remark,
			new Map([
				['apps/zed', { zero: 'nul' }],
				['apps/beta', { free: 'gratuit', tag: '$& x' }]
			]),
			'fr'
		)
	),
	[
		['B 2 (tag)', 'B 2 ($& x)'],
		['Zed 1', 'Zed 1'],
		['free', 'gratuit'],
		['tag', '$& x'],
		['zero', 'nul']
	]
);
// A version whose words no page shows needs no translation, and gets none.
assert.deepEqual(
	translation.translate(
		[
			file(
				'apps/beta',
				entry('one', { product: product({ category: undefined, version: 'Beta 1 (tag)' }) })
			)
		],
		new Map(),
		'fr'
	),
	{}
);

const label = 'apps/beta/competitors.fr.json: « free »';
const one = [file('apps/beta', entry('one', { product: product() }))];
for (const [text, problem] of [
	[5, 'is empty'],
	['', 'is empty'],
	['  ', 'is empty'],
	['vous rien', 'addresses the reader (« vous »)'],
	['2 euros et 1', 'says « 1 2 » where the English says «  »'],
	['gratuit', null]
])
	assert.deepEqual(
		problems(one, { 'apps/beta': { free: text } }),
		problem ? [`${label} ${problem}`] : [],
		String(text)
	);
assert.deepEqual(problems(one, { 'apps/beta': { free: 'gratuit', more: 'plus' } }), [
	'apps/beta/competitors.fr.json: « more » translates nothing the site shows'
]);
assert.deepEqual(
	problems([file('apps/beta', entry('one', { product: product({ price: '12 euros' }) }))], {
		'apps/beta': { '12 euros': '1 ou 2 euros' }
	}),
	['apps/beta/competitors.fr.json: « 12 euros » says « 1 2 » where the English says « 12 »'],
	'two figures are not one'
);
assert.deepEqual(
	problems([file('apps/beta', entry('one', { product: product({ price: '12,000 euros' }) }))], {
		'apps/beta': { '12,000 euros': '12 000 euros' }
	}),
	[],
	'each language sets its thousands apart in its own way'
);
const both = [
	file('apps/beta', entry('one', { product: product() })),
	file('apps/gamma', entry('two', { product: product() }))
];
assert.deepEqual(
	problems(both, { 'apps/beta': { free: 'gratuit' }, 'apps/gamma': { free: 'libre' } }),
	['apps/gamma/competitors.fr.json: « free » is translated otherwise by another module']
);
assert.deepEqual(
	problems(both, { 'apps/beta': { free: 'gratuit' }, 'apps/gamma': { free: 'gratuit' } }),
	[]
);

// The section speaks French, and refuses a sentence it has no translation of.
const texts = { free: 'gratuit', 'Planted 2.1': 'Planted 2.1' };
for (const text of [
	'Summary.',
	'Better.',
	'Different.',
	'Noted.',
	'Taken.',
	'Label.',
	'Why.',
	'Two.'
])
	texts[text] = `fr ${text}`;
const section = (licence) =>
	translation.translatedSection(
		pack,
		new Map([['one', product({ references, licence })]]),
		'fr',
		texts
	);
const { heading, markdown } = section('proprietary');
assert.equal(heading, 'Concurrents');
const [intro, ...lines] = markdown.split('\n');
assert.match(intro, /\(competitors\.json\).*\(competitors\.fr\.json\)/);
assert.deepEqual(lines, [
	'',
	'- **[Planted](https://planted.example.org/)**, comparé dans sa version Planted 2.1, le 2026-12-21 (web, macOS, micrologiciel de clavier, service en ligne ; propriétaire, gratuit).',
	'  - fr Summary.',
	'  - [fr Label.](https://x.example.org/) : fr Why.',
	'  - [fr Two.](https://y.example.org/)',
	'  - Fait mieux : fr Better.',
	'  - Repris : fr Taken. (branch x)',
	'  - Différence voulue : fr Different.',
	'  - fr Noted.'
]);
for (const [licence, words] of [
	['open-source', 'libre'],
	['source-available', 'code consultable'],
	['public-domain', 'domaine public'],
	[undefined, 'licence non indiquée']
])
	assert.ok(section(licence).markdown.includes(`; ${words}, gratuit)`), words);
const shared = file('apps/gamma', entry('one', { product_ref: 'apps/beta' }));
assert.ok(
	translation
		.translatedSection(shared, new Map([['one', product()]]), 'fr', texts)
		.markdown.includes('Faits communs : [apps/beta](../beta/competitors.json).')
);
delete texts['Better.'];
assert.throws(() => section(), /no fr for « Better\. »/);

// Read from disk: every language, and an absent file translates nothing.
assert.deepEqual(translation.LANGUAGES, ['fr']);
assert.equal(translation.translationFile('apps/x', 'de'), 'apps/x/competitors.de.json');
const real = { exists: fs.existsSync, read: fs.readFileSync };
const disk = new Map([
	[path.join(repoPaths.REPO_ROOT, 'apps/beta/competitors.fr.json'), '{"free":"gratuit"}']
]);
fs.existsSync = (name) => disk.has(name);
fs.readFileSync = (name) => disk.get(name);
try {
	assert.deepEqual(
		translation.loadTranslations([
			...one,
			file('apps/gamma', entry('two', { product: product({ price: undefined }) }))
		]),
		{ fr: { 'Planted 2.1': 'Planted 2.1', free: 'gratuit' } }
	);
} finally {
	Object.assign(fs, { existsSync: real.exists, readFileSync: real.read });
}
console.log('[OK] competitors translation: every shown sentence is translated, or named.');
