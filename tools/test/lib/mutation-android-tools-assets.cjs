// tools/test/lib/mutation-android-tools-assets.cjs

/**
 * ==============================================================================
 * MODULE: Android Assets Sandbox
 * DESCRIPTION:
 * The sandbox of make-assets.mjs: small dictionaries and data files, and
 * stand-ins of the ranking, the catalogue and the web engine, which answer from
 * what they were asked so that the written cases show it.
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const repoPaths = require('../../lib/repo-paths.cjs');
const { plantSharedData, TOUCH } = require('./mutation-android-tools-data.cjs');
const { sandbox, toolSource } = require('./mutation-android-tools-sandbox.cjs');

const APP = 'ergoptia.android';
const PACKAGES = repoPaths.rel('packages');
const FEATURES = `${PACKAGES}/features`;
const CATALOG = `${FEATURES}/dictionary/catalog`;
const HOTSTRINGS = `${FEATURES}/hotstrings`;
// The sandbox names its folders by path id.
const SHARED_ID = 'ergoptia.shared';
const BUILD_ID = 'tools.build';
const CODEGEN_ID = 'tools.codegen';

const CATALOGUE = `export const defaultSelection = (index, preset) => new Set(index.presets[preset]);
export const catalogueHotstrings = (index, families, selection) =>
	selection.flatMap((entry) => {
		const [family, section] = entry.split('.');
		return families[family].items.filter((item) => !section || item.section === section);
	});
export const matcherOptions = (index) => index.options;
`;
const MATCHER = `export class HotstringMatcher {
	constructor(list: unknown[], options: { tag: string }) {
		this.tag = options.tag + list.length;
		this.last = 'never';
	}
	applied(key: string) {
		this.last = key === '\\u0000' ? 'fresh' : 'stale';
	}
	match(before: string, key: string) {
		const state = this.last;
		this.last = 'used';
		if (key === ' ') return null;
		if (key === '.') return { deleteCount: 0, insert: '' };
		return { deleteCount: before.length, insert: this.tag + '\\t' + state, restore: before + '\\n' };
	}
}
`;
const PLACEHOLDERS = `export const expandOutput = (output: string) => ({
	text: output.replace('{date}', 'today'),
	cursor: output.includes('{cursor}') ? 0 : null
});
`;
const RANKING = `const metric = (base) => [base, base + 1];
module.exports = {
	defaultRanking: (corpus) => ({
		ids: [corpus + '-a', 'b'],
		columns: {
			total: metric(10.126),
			metrics: {
				sfb: metric(1), lsb: metric(2), distance: metric(3), alternation: metric(4),
				roll_in: metric(5), unsupported: metric(6), ignored: metric(9)
			}
		}
	})
};
`;
/** A net that likes the last letters best, and shapes of two letters. */
const PEN_NET = `module.exports = {
	featuresOf: (strokes) => strokes.flat(),
	Net: {
		of: ({ letters, digits }) => ({
			middle: (features) => features,
			scores: () => [...(letters + digits)].map((_, i) => i),
			setOf: (i) => (i < letters.length ? [0, letters.length] : [letters.length])
		})
	}
};
`;
const PEN_SHAPES = "module.exports = { a: ['0 0 1 1', '2 2'], 1: ['5 5'] };\n";
const PEN = {
	...{ letters: 'aé', digits: '12' },
	first: { bias: [0.5, 1], scales: [2, 3], weights: Buffer.from([1, 2]).toString('base64') },
	second: { bias: [4], scales: [5], weights: Buffer.from([3]).toString('base64') }
};
/** Two codes of braille, and a reader that says what it was given: the code, its contractions, a likelihood, the cells. */
const BRAILLE_WORDS = `module.exports = {
	FILES: { xx: 'braille_xx', xx_contracted: 'braille_xx_contracted' },
	CASES: { xx_contracted: { likely: { one: 4 }, cells: [['1 2', 'one'], ['0', '']] } },
	BrailleWords: class {
		constructor(base, more, weigh) {
			this.said = [base.id, more.id, weigh ? weigh('one') + weigh('none') : 'unread'];
		}
		read(cells) {
			return cells[0] === '0' ? null : [...this.said, cells.length].join(' ');
		}
	}
};
`;
/** One row for both codes, two more from their words, and how likely these are. */
const BRAILLE_MIXED = `module.exports = {
	swept: (base, more) => [base.id + ' ' + more.id],
	mixed: (base, more, cells) => [base.id + ' ' + more.id + ' ' + cells.length, '0'],
	weigh: (word) => word.length
};
`;
/** How long the Shift of one letter waits for it, in the time of the played keys. */
const ONE_SHOT_MS = 2000;
/** An engine that answers with what it was asked, then with one event of each other kind. */
const TAP_HOLD = `export const TAP_HOLD_DATA = {
	catalog: [{ id: 'caps_lock' }, { id: 'space' }],
	hold_picker: { modifiers: ['ctrl', 'shift'] },
	timings: { one_shot_timeout_ms: ${ONE_SHOT_MS} }
};
export const createOneShotResult = () => null;
export const createTapHoldEngine = () => ({
	tick: (at) => (at > 0 ? [] : [{ type: 'mask' }]),
	process: ({ type, key, at }) => [{ type, key: key + '@' + at }],
	releaseAll: () => [
		{ type: 'layer', layer: 'nav', active: false },
		{ type: 'layer_key', layer: 'nav', key: 'KeyA', edge: 'up' },
		{ type: 'one_shot_shift', until: Infinity },
		{ type: 'one_shot_shift', until: 7 },
		{ type: 'action', action: 'copy' },
		{ type: 'text', text: 'é' }
	]
});
`;
/** Two decision vectors: the second says what Linux does otherwise. */
const DECISIONS = {
	vectors: [
		{
			...{ id: 'plain', bindings: { space: { hold: 'shift' } }, lone_tap_max_ms: 500 },
			...{ events: [['down', 'space', 0]], expected: { strokes: ['+space'] } }
		},
		{
			...{ id: 'other', bindings: {}, events: [['up', 'KeyA', 5]] },
			...{ expected: { strokes: ['a'] }, divergences: { linux: { strokes: ['b'] } } }
		}
	]
};
/** A board of big keys with one key of each kind: a letter with slides, letters to guess, a signal, an action. */
const BOARD = {
	...{ id: 'big-one', name: 'Big one', hint: 'Two thumbs', languages: ['fr', 'en'] },
	...{ columns: 2, rows: 2, row: 60, most: 3, guess: true },
	keys: [
		{ x: 0, tap: 'a', slides: { n: 'b' }, numbers: { tap: '1', s: '2' } },
		{ x: 1, tap: 'cd', slides: {}, numbers: {} },
		{ x: 2, signal: '.', other: '-' },
		{ x: 3, does: 'space' }
	]
};
const DICTIONARY = (word) =>
	`@words\\n${word}\\n@end\\n@completions\\ndrop ${word}\\ndrop more\\n@end\\n@next\\nkept\\n@end\\n`;

/** The languages of the phone, by their code, with their folder. */
const LANGUAGES = [
	['fr', 'french'],
	['en', 'english'],
	['de', 'german'],
	['es', 'spanish'],
	['it', 'italian'],
	['pt', 'portuguese'],
	['nl', 'dutch']
];
const SHIPPED = ['fr', 'en'];
const STYLE = {
	...{ id: 'flat', name: 'Flat', credit: 'Somebody', license: 'Free' },
	...{ file: 'flat.ttf', bytes: 12, sha256: 'abc', share: 90 }
};

/** Two emojis: « le » stands in both names of the first, « feu » is a name, a word of one and a keyword. */
const EMOJI_NAMES = 'le feu;le le|feu flamme feu\nfeu;blue|\n';

const item = (trigger, output, more = {}) => ({
	trigger,
	output,
	section: 'main',
	priority: 0,
	expand: 'end',
	...more
});

/** The codes of braille and what reads them. */
function plantBraille(plant, json) {
	plant(`${CODEGEN_ID}/touch-keyboard/braille-words.cjs`, BRAILLE_WORDS);
	plant(`${CODEGEN_ID}/touch-keyboard/braille-mixed.cjs`, BRAILLE_MIXED);
	json(`${TOUCH}/braille_xx.json`, { _comment: 'where it comes from', id: 'letters' });
	json(`${TOUCH}/braille_xx_contracted.json`, { _comment: 'its manual', id: 'words' });
}

/** The builder of the pages: one file says where they go. */
const PHONE_PAGES = `const fs = require('node:fs');
module.exports = {
	async buildAll(out) {
		await Promise.resolve();
		fs.mkdirSync(out + '/one', { recursive: true });
		fs.writeFileSync(out + '/one/index.html', 'a page');
	}
};
`;

/** The words of each language, as the packages keep them. */
function plantWords(plant) {
	for (const [language, folder] of LANGUAGES) {
		// The desktops ship the words of the first two; those of the others stay with their context.
		const shipped = SHIPPED.includes(language);
		plant(
			shipped
				? `${CATALOG}/common/dictionaries/${language}.txt`
				: `${CATALOG}/languages/${folder}/words.txt`,
			DICTIONARY(language).replaceAll('\\n', '\n')
		);
		plant(`${CATALOG}/languages/${folder}/context.txt`, `context of ${folder}\n`);
		plant(`${CATALOG}/languages/${folder}/never_suggested.txt`, `coarse in ${folder}\n`);
	}
}

/**
 * A sandbox with the data make-assets.mjs reads.
 * @param {object} input Families offered, catalogue presets and family files, layout data.
 */
function assetsSandbox({ offered, presets, families, data }) {
	const box = sandbox();
	const { plant } = box;
	const json = (file, value) => plant(file, JSON.stringify(value));
	plant(`${PACKAGES}/package.json`, '{"type":"module"}');
	plant(`${HOTSTRINGS}/src/web/catalogue.js`, CATALOGUE);
	plant(`${HOTSTRINGS}/web/src/web/matcher.ts`, MATCHER);
	plant(`${HOTSTRINGS}/web/src/web/placeholders.ts`, PLACEHOLDERS);
	plant(`${BUILD_ID}/site-library-ranking.cjs`, RANKING);
	plant(`${BUILD_ID}/phone-pages.cjs`, PHONE_PAGES);
	// The real one: what it writes is checked on the layouts the tool packs.
	const script = ['touch-keyboard', 'src', 'common', 'engine', 'phone_layout.js'];
	plant(
		[FEATURES, ...script].join('/'),
		fs.readFileSync(repoPaths.abs('packages', 'features', ...script), 'utf8')
	);
	plant(`${CODEGEN_ID}/touch-keyboard/pen-net.cjs`, PEN_NET);
	plant(`${CODEGEN_ID}/touch-keyboard/pen-shapes.cjs`, PEN_SHAPES);
	json(`${TOUCH}/pen.json`, PEN);
	plantBraille(plant, json);
	json(`${TOUCH}/boards/board-one.json`, BOARD);
	json(`${TOUCH}/boards/other.json`, { id: 'not a board' });

	plant('tap_hold.package/package.json', '{"type":"module"}');
	plant('tap_hold.package/src/web/index.js', TAP_HOLD);
	plant(
		'tap_hold.package/tests/web/unit/fixture.js',
		'export const usPlan = null;\nexport const usText = null;\n'
	);
	// The sequences are the real ones: their rules are checked on what the tool writes.
	const drawn = 'tests/web/unit/engine_cases.js';
	plant(
		`tap_hold.package/${drawn}`,
		fs.readFileSync(repoPaths.abs('tap_hold.package', drawn), 'utf8')
	);
	const vectors = 'tap_hold.package/tests/common/unit';
	json(`${vectors}/tap_hold/decision_vectors.json`, DECISIONS);
	plant(`${vectors}/tap_dance/vectors.json`, 'vectors of the dances');
	plant(`${SHARED_ID}/tests/corpus/home_row/vectors.json`, 'vectors of the home row');

	const index = {
		options: { tag: 'engine' },
		presets,
		// As the real catalogue: each family names its sections, those its items carry.
		families: Object.entries(families).map(([id, items]) => ({
			id,
			file: `${id}-file.json`,
			sections: [...new Set(items.map(({ section }) => section).filter(Boolean))].map(
				(section) => ({ id: section })
			)
		}))
	};
	json(`${HOTSTRINGS}/_generated/web/catalogue/index.json`, index);
	for (const [id, items] of Object.entries(families))
		json(`${HOTSTRINGS}/_generated/web/catalogue/${id}-file.json`, { items });

	plantSharedData(plant, offered);
	for (const name of ['list', 'license'])
		plant(`${TOUCH}/emoji/${name}.txt`, `content of emoji ${name}\n`);
	plant(`${TOUCH}/emoji/words.txt`, EMOJI_NAMES);
	plant(
		`${SHARED_ID}/ui/layout_analysis/_generated/analysis_data.js`,
		`const LAYOUT_ANALYSIS_DATA = ${JSON.stringify(data)};\n`
	);

	plantWords(plant);
	json(`${TOUCH}/emoji/styles.json`, { release: 'fonts-1', sets: [STYLE] });
	plant(`${TOUCH}/emoji/styles.webp`, 'pictures of the styles');
	plant(`${TOUCH}/emoji/styles-license.txt`, 'who drew them');
	plant(`${CATALOG}/common/charset.txt`, 'abc\n');
	plant(`${CATALOG}/languages/context.toml`, '# What weighs.\n\nweight = 1\nsign = "#"\n');

	const make = (env) => box.node([toolSource('make-assets.mjs')], env);
	const asset = (file) => box.read(`${APP}/out/assets/${file}`);
	return { ...box, make, asset };
}

module.exports = {
	...{ assetsSandbox, item, APP, BOARD, CATALOG, LANGUAGES },
	...{ ONE_SHOT_MS, SHARED_ID, STYLE, TOUCH }
};
