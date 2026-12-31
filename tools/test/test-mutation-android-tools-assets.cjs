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
	ONE_SHOT_MS,
	SHARED_ID,
	STYLE,
	TOUCH,
	BOARD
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
assert.equal(made.stdout, '5 layouts, 1 hotstrings on by default.\n');

// ===============================
// ======= 1/ The layouts ========
// ===============================

/** The lines of a pack: a name, then a layout. */
const lines = (letter) =>
	asset(`layouts/${letter}.txt`)
		.trimEnd()
		.split('\n')
		.map((line) => line.split('\t'));
assert.deepEqual(
	lines('t').map(([id]) => id),
	['three', 'two'],
	'That of a system comes before those of the library: reading ends at the one sought'
);
/** What layout() of Packs.java reads: the parts of a layout, its lists, then their values. */
const [NOTHING, PART, LIST, VALUE] = ['\u001c', '\u001d', '\u001e', '\u001f'];
const text = (id) => lines(id[0]).find(([name]) => name === id)[1];
const layout = (id) => {
	const [name, language, ...lists] = text(id).split(PART);
	const [rows, dead] = lists.map((list) =>
		list ? list.split(LIST).map((v) => v.split(VALUE)) : []
	);
	return { name, language, rows, dead };
};
assert.deepEqual(layout('one.a-b_1'), {
	...{ name: 'One', language: 'fr' },
	rows: [
		['KeyQ', 'q', NOTHING, `${DEAD}circ`, NOTHING],
		['KeyW', '', NOTHING, NOTHING, NOTHING]
	],
	dead: [['circ', 'a', 'â', `${DEAD}circ`, '^', 'x', `${DEAD}again`]]
});
assert.deepEqual(layout('two'), { name: 'Two', language: '', rows: [], dead: [] });
/** The signs that open a group of letters to guess, and a part of a letter. */
const [GROUP, SIGNAL] = ['\u0002', '\u0003'];
const { columns, rows: high, row, most, guess } = BOARD;
assert.deepEqual(JSON.parse(text('big-one')), {
	...{ name: 'Big one', language: 'fr', source: 'Two thumbs' },
	rows: {
		k0: ['a', null, '1', null],
		k0n: ['b', null, null, null],
		k0s: [null, null, '2', null],
		k1: [`${GROUP}cd`, null, null, null],
		k2: [`${SIGNAL}.`, null, `${SIGNAL}-`, null]
	},
	dead: {},
	board: {
		...{ columns, rows: high, row, most, guess },
		keys: [{ x: 0 }, { x: 1 }, { x: 2 }, { x: 3, does: 'space' }]
	}
});
assert.deepEqual(JSON.parse(asset('index.json')), [
	['big-one', 'Big one', 'fr', 'Two thumbs'],
	['one.a-b_1', 'One', 'fr', 'Library · MIT'],
	['two', 'Two', '', 'Bare'],
	['three', 'Three', 'en', 'Référence système'],
	['four', 'Four', '', 'Ergopti']
]);
assert.deepEqual(JSON.parse(asset('boards.json')), {
	iso: ['KeyA 1 2 0', 'KeyB 3.5 4 4'],
	empty: []
});

/** The weights of the pen, as Pen.java reads them: two texts, the size between the layers, then each layer. */
const pen = fs.readFileSync(box.at(`${APP}/out/assets/pen.bin`));
const real = (value) => {
	const bytes = Buffer.alloc(4);
	bytes.writeFloatBE(value);
	return [...bytes];
};
assert.deepEqual(
	[...pen],
	[
		...[0, 3, ...Buffer.from('aé')],
		...[0, 2, ...Buffer.from('12')],
		...[0, 0, 0, 2],
		...[0.5, 1, 2, 3].flatMap(real),
		...[1, 2],
		...[4, 5].flatMap(real),
		3
	]
);
assert.equal(box.read(`${APP}/out/pen.tsv`), '1\t5 5\t21\na\t0 0 1 1;2 2\téa');

/** The codes of braille go to the phone without their comments; what the reader says of the words goes to its test. */
assert.deepEqual(JSON.parse(box.asset('braille/xx.json')), { id: 'letters' });
assert.deepEqual(JSON.parse(box.asset('braille/xx_contracted.json')), { id: 'words' });
assert.equal(
	box.read(`${APP}/out/braille.tsv`),
	[
		'xx_contracted\t1 2\tletters words 4 2\tletters words unread 2',
		'xx_contracted\t0\t\t',
		'xx_contracted\tletters words\tletters words 4 2\tletters words unread 2'
	].join('\n')
);
assert.equal(box.read(`${APP}/out/braille-likely.tsv`), 'xx_contracted\tone\t4');
// The code, its contractions and its words are drawn from; both readers then say what each row is.
assert.equal(
	box.read(`${APP}/out/braille-mixed.tsv`),
	'xx_contracted\tletters words 2\tletters words 7 3\tletters words unread 3\nxx_contracted\t0\t\t'
);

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
assert.equal(
	asset('words/context.toml'),
	'weight = 1\nsign = "#"\n',
	'the comments of the rules stay out of the package'
);
for (const [language, folder] of LANGUAGES)
	assert.equal(asset(`words/never_${language}.txt`), `coarse in ${folder}\n`);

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
/** The texts of a zip file, by the list at its end, which is all a reader trusts. */
const unzipped = (zip) => {
	const end = zip.length - 22;
	assert.equal(zip.readUInt32LE(end), 0x06054b50, 'the file ends with its summary');
	const texts = {};
	let at = zip.readUInt32LE(end + 16);
	assert.equal(at + zip.readUInt32LE(end + 12), end, 'its list lies just before');
	for (let left = zip.readUInt16LE(end + 10); left > 0; left--) {
		const [size, whole] = [zip.readUInt32LE(at + 20), zip.readUInt32LE(at + 24)];
		const name = zip.subarray(at + 46, at + 46 + zip.readUInt16LE(at + 28)).toString();
		const entry = zip.readUInt32LE(at + 42);
		assert.equal(zip.readUInt32LE(entry), 0x04034b50, name);
		const from = entry + 30 + zip.readUInt16LE(entry + 26);
		const text = zlib.inflateRawSync(zip.subarray(from, from + size));
		assert.deepEqual([text.length, zlib.crc32(text)], [whole, zip.readUInt32LE(at + 16)], name);
		texts[name] = text.toString();
		at += 46 + name.length;
	}
	return texts;
};
// The pictures come in one file, which the app downloads: it holds where that is and what it must be.
const picturesFolder = box.at(APP, 'out', 'pictures');
const PACK = 'app-asset_stem-android-pictures.zip';
const pack = fs.readFileSync(path.join(picturesFolder, PACK));
assert.deepEqual(fs.readdirSync(picturesFolder), [PACK]);
// The complete app holds the same file, which the light one has nowhere.
assert.deepEqual(fs.readFileSync(box.at(APP, 'out', 'complete-only', 'pictures.zip')), pack);
assert.equal(fs.existsSync(box.at(APP, 'out', 'assets', 'pictures.zip')), false);
const packDigest = crypto.createHash('sha256').update(pack).digest('hex');
const packLine = ['pictures', PACK, pack.length, packDigest].join('\t');
assert.equal(asset('pictures.tsv'), `none\n${packLine}\n`);
assert.deepEqual(unzipped(pack), {
	'emoji-styles.webp': 'pictures of the styles',
	'scenes/sea.txt': 'a drawn sea'
});
assert.equal(asset('emoji-styles-license.txt'), 'who drew them');
for (const name of ['list', 'license'])
	assert.equal(asset(`emoji-${name}.txt`), `content of emoji ${name}\n`);
// Each word once, in order, then its places: eight to an emoji, the last one for its keywords.
const names = fs.readFileSync(box.at(APP, 'out', 'assets', 'emoji-names.bin'));
const head = 5 * 4;
assert.deepEqual(
	Array.from({ length: head / 4 }, (_, i) => names.readInt32BE(4 * i)),
	[2, 4, 'bluefeulammele'.length, 4, 8],
	'emojis, words, letters, bytes of the counts, places'
);
assert.deepEqual(
	[...names.subarray(head, -'bluefeulammele'.length)],
	[
		...[0, 0, 0, 0], // the high byte of the first place of « blue », « feu », « flamme » and « le »
		...[0, 0, 1, 0], // the letters each shares with the one before
		...[4, 3, 5, 2], // the letters each adds
		...[1, 3, 1, 3], // how many places each has
		...[7 - 0, 8 - 7, 1 - 0, 1 - 1], // the way to the next places of « feu », then of « le », twice in one name
		...[9, 0, 7, 0] // the low byte of the first place
	]
);
assert.equal(names.subarray(-'bluefeulammele'.length).toString(), 'bluefeulammele');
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

// ======================================
// ======= 3/ The tap-hold cases =======
// ======================================

assert.equal(box.read(`${APP}/out/tap-dance.json`), 'vectors of the dances');
assert.equal(box.read(`${APP}/out/home-row.json`), 'vectors of the home row');
const cases = box.read(`${APP}/out/tap-hold-cases.jsonl`).trimEnd().split('\n').map(JSON.parse);
const [plain, other, ...played] = cases;
const released = [
	...['layer nav false', 'layer_key nav KeyA up', 'one_shot_shift none', 'one_shot_shift 7'],
	...['action copy', 'text é']
];
assert.deepEqual(plain, {
	...{ id: 'plain', bindings: { space: { hold: 'shift' } }, lone: 500, timeout: ONE_SHOT_MS },
	...{ events: [['down', 'space', 0]], strokes: ['+space'] },
	answers: [['mask', 'down space@0'], released]
});
assert.deepEqual(
	[other.lone, other.strokes, other.answers],
	[0, ['b'], [['up KeyA@5'], released]],
	'Android answers as Linux where the systems differ'
);
assert.equal(played.length, 4000);
for (const { id, events } of played) {
	const down = new Set();
	let last = 0;
	for (const [type, key, at] of events) {
		assert.ok(at >= last, `${id}: time runs forward`);
		assert.equal(down.has(key), type !== 'down', `${id}: ${type} ${key}`);
		if (type === 'down') down.add(key);
		if (type === 'up') down.delete(key);
		last = at;
	}
}

// ===================================
// ======= 4/ Only out/ written ======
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
assert.equal(asset('pictures.tsv'), `https://example.org/v1/\n${packLine}\n`);
assert.equal(fs.existsSync(path.join(languages, 'former.gz')), false);
assert.equal(box.make({ ANDROID_CARRY_WORDS: '1' }).status, 0);
checkWords(box.at(APP, 'out', 'assets', 'words'), '.packed', 'asset:words/');
assert.equal(asset('pictures.tsv'), `asset:\n${packLine}\n`);
assert.deepEqual(
	fs.readFileSync(box.at(APP, 'out', 'assets', PACK)),
	pack,
	'the same bytes each time'
);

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
// ======= 5/ The refusals =======
// ===============================

const refused = (message) => {
	const child = box.make();
	assert.notEqual(child.status, 0, message);
	assert.ok(child.stderr.includes(message), `${message}\n${child.stderr}`);
	assert.equal(child.stdout, '');
};
// A line without its bar, or with more names than languages.
for (const line of ['a;b', '1;2;3;4;5;6;7;8|c']) {
	plant(`${TOUCH}/emoji/words.txt`, `a|b\n${line}\n`);
	refused(`Error: emoji names, line 2: ${line}`);
}
plant(`${TOUCH}/emoji/words.txt`, 'a|b\n');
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
