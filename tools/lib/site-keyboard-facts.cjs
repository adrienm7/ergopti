// tools/lib/site-keyboard-facts.cjs

/**
 * ==============================================================================
 * MODULE: Site Keyboard Facts
 * DESCRIPTION:
 * The figures the Learn articles quote and draw about single keys: how often a
 * text presses each one, what it types on the usual layouts, the pairs of keys
 * one finger types most, and what exchanging two letters makes of them.
 *
 * FEATURES & RATIONALE:
 * 1. codegen-site-data-keys.cjs writes them beside every other figure a page
 *    may quote, so an article holds no number and no key of its own.
 * 2. The usual layouts come from the layout editor's table and the others from
 *    the analyzer's library: nothing is described twice.
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const path = require('node:path');
const repoPaths = require('./repo-paths.cjs');
const { keyUse } = require('./key-use.cjs');
const { loadComposer } = require('./layout-composer.cjs');
const { ANALYZER_ENGINE } = require('./site-analyzer-data.cjs');

/** The usual layouts the layout editor starts from. */
const REFERENCE_LAYOUTS = repoPaths.rel(
	'editor',
	'src',
	'common',
	'layout_composer',
	'reference_layouts.js'
);

/** The layouts the analyzer imports from other projects. */
const LAYOUT_LIBRARY = repoPaths.rel('analyzer', 'catalog', 'common', 'layout_library.json');

/** The digits of a key's share of the presses, in percent. */
const PRESS_DIGITS = 2;

/** The texts the usual layouts are pressed for: each one in its readers' language. */
const KEY_USE = Object.freeze([
	{ layout: 'azerty', corpus: 'fr_wikipedia_1m' },
	{ layout: 'qwerty', corpus: 'en_wikipedia_1m' }
]);

/** The imported layouts whose characters an article names key by key, beside the reference ones. */
const TYPED_IMPORTS = Object.freeze(['azerty_be', 'qwerty_spanish', 'qwertz', 'qwertz_ch_fr']);

/** How many of its most frequent same-finger pairs each layout lists, by text. */
const SAME_FINGER = Object.freeze({
	fr_wikipedia_1m: { azerty: 5, bepo: 1, ergol: 1, ergopti: 1, optimot: 1 },
	en_wikipedia_1m: { colemak: 1, dvorak: 1, ergopti: 1, qwerty: 5 }
});

/** Two letters an article exchanges on a usual layout, to show what one move changes. */
const EXCHANGE = Object.freeze({ letters: ['e', 'l'], on: KEY_USE });

/** The two first cells of a layout's row, as the keys name them. */
const TYPED_LAYERS = Object.freeze(['base', 'shift']);

/** How often the keys of a usual layout are pressed to type a corpus. */
function putKeyUse(put, reference, tables) {
	const source = REFERENCE_LAYOUTS;
	const rounded = (share) => Number(share.toFixed(PRESS_DIGITS));
	for (const { layout, corpus } of KEY_USE) {
		const { shares, top, missing } = keyUse(reference[layout], tables[corpus].chars);
		const putShare = (name, share) =>
			put(`key_use.${layout}.${corpus}.${name}`, rounded(share), '%', source, 'key_use');
		for (const [key, share] of Object.entries(shares)) putShare(key, share);
		putShare('top', top);
		putShare('missing', missing);
	}
}

/** The most frequent pairs one finger types, and what exchanging two letters makes of them. */
function putSameFinger(put, engine, tables) {
	const library = new Map(engine.libraryLayouts().map((layout) => [layout.id, layout]));
	const digits = engine.metricDigits('sfb');
	for (const [corpus, counts] of Object.entries(SAME_FINGER))
		for (const [id, count] of Object.entries(counts)) {
			const layout = library.get(id);
			engine
				.bigramMatrix(layout, tables[corpus], {})
				.pairs.filter(({ events }) => events.includes('sfb'))
				.slice(0, count)
				.forEach(({ keys, share }, rank) => {
					const name = `same_finger.${id}.${corpus}`;
					const letters = keys.map((code) => layout.rows[code][0]);
					if (letters.some((letter) => typeof letter !== 'string'))
						throw new Error(`${name}: a dead key among its first pairs has no letter to quote`);
					put(`${name}.pair_${rank + 1}`, letters.join(''), null, ANALYZER_ENGINE, 'same_finger');
					const rounded = Number(share.toFixed(digits));
					put(`${name}.share_${rank + 1}`, rounded, '%', ANALYZER_ENGINE, 'same_finger');
				});
		}
	for (const { layout: id, corpus } of EXCHANGE.on) {
		const { rows, ...layout } = library.get(id);
		const [first, second] = EXCHANGE.letters.map((letter) =>
			Object.keys(rows).find((code) => rows[code][0] === letter)
		);
		const exchanged = { ...rows, [first]: rows[second], [second]: rows[first] };
		const { metrics } = engine.analyse({ ...layout, rows: exchanged }, tables[corpus], {});
		put(
			`exchange.${EXCHANGE.letters.join('')}.${id}.${corpus}.sfb`,
			Number(metrics.sfb.toFixed(digits)),
			'%',
			ANALYZER_ENGINE,
			'exchange'
		);
	}
}

/** What the keys of the layouts an article compares type alone and with Shift. */
function putTyped(put, reference) {
	const library = JSON.parse(
		fs.readFileSync(path.join(repoPaths.REPO_ROOT, LAYOUT_LIBRARY), 'utf8')
	).layouts;
	const imported = TYPED_IMPORTS.map((id) => {
		const layout = library.find((candidate) => candidate.id === id);
		if (!layout) throw new Error(`the layout library has no ${id}`);
		return [id, layout.rows, LAYOUT_LIBRARY];
	});
	const usual = Object.entries(reference).map(([id, { rows }]) => [id, rows, REFERENCE_LAYOUTS]);
	for (const [id, rows, source] of [...usual, ...imported])
		for (const [code, row] of Object.entries(rows))
			TYPED_LAYERS.forEach((layer, cell) => {
				if (typeof row[cell] === 'string')
					put(`typed.${id}.${code}.${layer}`, row[cell], null, source, `typed.${id}`);
				// A dead key types nothing alone: the sign its keycap bears, under a name that says so.
				else if (row[cell] && reference[id])
					put(
						`typed.${id}.${code}.${layer}_dead`,
						reference[id].dead[row[cell].dead].terminator,
						null,
						source,
						`typed.${id}`
					);
			});
}

/**
 * Records every keyboard fact.
 * @param {(key: string, value: number|string, unit: string|null, source: string,
 *   family: string) => void} put The table's writer.
 * @param {object} engine The analyzer.
 * @param {Record<string, object>} tables The n-gram table of each corpus.
 */
function putKeyboardFacts(put, engine, tables) {
	const { REFERENCE } = loadComposer();
	putKeyUse(put, REFERENCE, tables);
	putTyped(put, REFERENCE);
	putSameFinger(put, engine, tables);
}

module.exports = Object.freeze({ putKeyboardFacts });
