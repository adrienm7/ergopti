// tools/test/test-mutation-android-tools-assets.cjs

/**
 * ==============================================================================
 * MODULE: Android Keyboard Assets Test
 * DESCRIPTION:
 * Runs make-assets.mjs on a small repository: one JSON per layout and their
 * index, the drawn boards, the dictionaries, the scores and the copied files,
 * all under out/, and the inputs it refuses.
 *
 * ROOT CAUSE ENCODED:
 * The phone only knows what these files say: a level, a dead key or a dictionary
 * word lost here is lost on every phone, and no build step notices.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const crypto = require('node:crypto');
const fs = require('node:fs');
const path = require('node:path');
const zlib = require('node:zlib');
const {
	assetsSandbox,
	item,
	APP,
	CATALOG,
	LANGUAGES,
	SHARED_ID,
	STYLE
} = require('./lib/mutation-android-tools-assets.cjs');

const DEAD = '\u0001';
const data = {
	library_sources: {
		lib: { name: 'Library', licence_id: 'MIT' },
		bare: { name: 'Bare' }
	},
	layouts: [
		{
			id: 'one.a-b_1',
			name: 'One',
			language: 'fr',
			source: 'lib',
			rows: {
				KeyQ: ['q', null, { dead: 'circ' }, { other: 1 }, 'fifth'],
				KeyW: ['', undefined],
				Enter: ['x'],
				Tab: ['x']
			},
			dead: {
				circ: { a: 'â', 'dead:circ': '^', e: null, x: { dead: 'again' }, y: {} }
			}
		},
		{ id: 'two', name: 'Two', source: 'bare', rows: {} },
		{ id: 'three', name: 'Three', language: 'en', origin: 'reference', rows: {} },
		{ id: 'four', name: 'Four', rows: {} }
	],
	boards: {
		iso: {
			keys: {
				KeyA: { x: 1, y: 2, row: 0 },
				KeyB: { x: 3.5, y: 4, row: 4 },
				Space: { x: 5, y: 6, row: 3 },
				Thumb: { x: 7, y: 8, row: 5 }
			}
		},
		empty: { keys: {} }
	}
};
const box = assetsSandbox({
	offered: [{ id: 'fam', on: true }],
	presets: { recommended: ['fam'] },
	families: { fam: [item('a', 'b')] },
	data
});
const { asset, plant } = box;
plant(`${APP}/out/assets/stale.txt`, 'from the last build');
const before = box.snapshot();
const made = box.make();
assert.equal(made.status, 0, made.stderr);
assert.equal(made.stdout, '4 layouts, 1 hotstrings on by default.\n');

// ===============================
// ======= 1/ The layouts ========
// ===============================

const layout = (id) => JSON.parse(asset(`layouts/${id}.json`));
assert.deepEqual(layout('one.a-b_1'), {
	name: 'One',
	language: 'fr',
	source: 'Library · MIT',
	rows: { KeyQ: ['q', null, `${DEAD}circ`, null], KeyW: ['', null] },
	dead: { circ: { a: 'â', [`${DEAD}circ`]: '^', x: `${DEAD}again` } }
});
assert.deepEqual(layout('two'), { name: 'Two', source: 'Bare', rows: {}, dead: {} });
assert.equal(layout('three').source, 'Référence système');
assert.equal(layout('four').source, 'Ergopti');
assert.deepEqual(JSON.parse(asset('index.json')), [
	['one.a-b_1', 'One', 'fr', 'Library · MIT'],
	['two', 'Two', '', 'Bare'],
	['three', 'Three', 'en', 'Référence système'],
	['four', 'Four', '', 'Ergopti']
]);
assert.deepEqual(JSON.parse(asset('boards.json')), {
	iso: ['KeyA 1 2 0', 'KeyB 3.5 4 4'],
	empty: []
});

// ===============================
// ======= 2/ The words ==========
// ===============================

/** A file of words: the length of the list, the list without its completions, then the context. */
const words = (file) => zlib.gunzipSync(fs.readFileSync(file)).toString('utf8');
const packedWords = (list, folder) => `${list.length}\n${list}context of ${folder}\n`;
/** The files a list of downloads names, each with its size and its digest, and where they are. */
const listed = () => {
	const [place, ...lines] = asset('words/downloads.tsv').trimEnd().split('\n');
	return { place, files: lines.map((text) => text.split('\t')) };
};
/** Every language has its file where the list says, whole, and nothing else lies there. */
const checkWords = (folder, ending, place) => {
	const list = listed();
	assert.equal(list.place, place);
	assert.deepEqual(
		list.files,
		LANGUAGES.map(([language]) => {
			const name = `app-asset_stem-android-words-${language}${ending}`;
			const packed = fs.readFileSync(path.join(folder, name));
			const digest = crypto.createHash('sha256').update(packed).digest('hex');
			return [language, name, String(packed.length), digest];
		})
	);
	for (const [language, name] of LANGUAGES)
		assert.equal(
			words(path.join(folder, `app-asset_stem-android-words-${language}${ending}`)),
			packedWords(`@words\n${language}\n@end\n@completions\n@end\n@next\nkept\n@end\n`, name)
		);
};
const languages = box.at(APP, 'out', 'languages');
checkWords(languages, '.gz', 'none');
assert.equal(fs.readdirSync(languages).length, LANGUAGES.length);
assert.equal(asset('words/charset.txt'), 'abc\n');
assert.equal(asset('words/context.toml'), 'weight = 1\n');

const line = (id, language, numbers) => [id, language, ...numbers].join('\t');
const first = ['10.13', '1.00', '2.00', '3.00', '4.00', '5.00', '6.00'];
const second = ['11.13', '2.00', '3.00', '4.00', '5.00', '6.00', '7.00'];
assert.equal(
	asset('scores.tsv'),
	[
		line('fr_wikipedia_1m-a', 'fr', first),
		line('b', 'fr', second),
		line('en_wikipedia_1m-a', 'en', first),
		line('b', 'en', second)
	].join('\n')
);
assert.equal(
	asset('emoji-styles.tsv'),
	`https://example.org/fonts-1/\n${[STYLE.id, STYLE.file, STYLE.bytes, STYLE.sha256, STYLE.name, STYLE.credit, STYLE.share].join('\t')}\n`
);
assert.equal(asset('emoji-styles.webp'), 'pictures of the styles');
assert.equal(asset('emoji-styles-license.txt'), 'who drew them');
for (const name of ['list', 'words', 'license'])
	assert.equal(asset(`emoji-${name}.txt`), `content of emoji ${name}\n`);
// The pages of settings, each choice with its list in place of the list's name.
const choice = (id, fallback, ...choices) => ({ id, type: 'choice', default: fallback, choices });
assert.deepEqual(JSON.parse(asset('settings.json')), {
	main: [
		{
			rows: [
				{ id: 'sound', type: 'switch' },
				{ id: 'height', type: 'slider', min: 1, max: 9, perMode: true },
				choice('theme', 'dark', { id: 'dark', name: 'Dark' }),
				choice('size', 'big', { id: 'big', name: 'Big' }),
				choice('days', 7, { id: 7, name: 'A week' })
			]
		}
	]
});

// ===================================
// ======= 3/ Only out/ written ======
// ===================================

const after = box.snapshot();
assert.ok(!(`${APP}/out/assets/stale.txt` in after), 'the last build leaves nothing');
delete before[`${APP}/out/assets/stale.txt`];
for (const [file, text] of Object.entries(before))
	assert.equal(after[file], text, `${file} must be left as it was`);
assert.deepEqual(
	Object.keys(after).filter((file) => !(file in before) && !file.startsWith(`${APP}/out/`)),
	[]
);
assert.equal(box.make().status, 0, 'a second run replaces the first');

// A release says where the files are; an app built by hand carries them, under a name aapt leaves as it is.
fs.writeFileSync(path.join(languages, 'former.gz'), 'of the last build');
assert.equal(box.make({ ANDROID_RELEASE_TAG: 'v1' }).status, 0);
checkWords(languages, '.gz', 'https://example.org/v1/');
assert.equal(fs.existsSync(path.join(languages, 'former.gz')), false);
assert.equal(box.make({ ANDROID_CARRY_WORDS: '1' }).status, 0);
checkWords(box.at(APP, 'out', 'assets', 'words'), '.packed', 'asset:words/');

// A build on a fresh checkout, with no out/ at all.
fs.rmSync(box.at(APP, 'out'), { recursive: true });
assert.equal(box.make().status, 0);

// A dictionary of completions alone starts with their mark.
plant(`${CATALOG}/common/dictionaries/fr.txt`, '\n@completions\nx\n@end\n');
assert.equal(box.make().status, 0);
const alone = '\n@completions\n@end\n';
const french = path.join(languages, 'app-asset_stem-android-words-fr.gz');
assert.equal(words(french), packedWords(alone, 'french'));

// ===============================
// ======= 4/ The refusals =======
// ===============================

const refused = (message) => {
	const child = box.make();
	assert.notEqual(child.status, 0, message);
	assert.ok(child.stderr.includes(message), `${message}\n${child.stderr}`);
	assert.equal(child.stdout, '');
};
for (const id of ['../up', 'a/', '/a', 'a b', '']) {
	plant(
		`${SHARED_ID}/ui/layout_analysis/_generated/analysis_data.js`,
		`const LAYOUT_ANALYSIS_DATA = ${JSON.stringify({ ...data, layouts: [{ id, rows: {} }] })};`
	);
	refused(`Error: layout id: ${id}`);
}
for (const text of [
	'@words\na\n@end\n',
	'@completions\nnever closed\n',
	'@end\n@completions\nnever closed\n'
]) {
	plant(`${CATALOG}/common/dictionaries/fr.txt`, `\n${text}`);
	refused('Error: dictionary: its completions were not found');
}

console.log('android tools assets: ok');
