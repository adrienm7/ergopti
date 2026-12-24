// tools/test/lib/visual-geometry/words.cjs

/**
 * ==============================================================================
 * MODULE: Visual Geometry Words
 * DESCRIPTION:
 * What the rules on shown words need to know (page/words.js): the former names
 * of the products and the catalogue entries that may still hold the one shared
 * with the layout, both read from their owners (manifest/products.json and the
 * i18n package), and the words that announce a computed figure.
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const products = require('../../../lib/products.cjs');
const repoPaths = require('../../../lib/repo-paths.cjs');

const LAYOUT_PLACEHOLDER = '{@layout_plus}';
/** The fields of a former product a reader can meet; its folders are not shown. */
const SHOWN_FIELDS = Object.freeze(['display', 'slug', 'file_stem', 'asset_stem', 'tarball_stem']);
/**
 * What says of a figure that it was computed, in each walked language. A share
 * « of the total » names what it is a part of, not what it is.
 */
const COMPUTED = Object.freeze({
	fr: '(?<![\\p{L}]|du )(écarts?|différences?|total|totale|totaux|totales|moyennes?)(?![\\p{L}])',
	en: '(?<![\\p{L}]|of |of the )(gaps?|differences?|totals?|average|mean)(?![\\p{L}])',
	de: '(?<![\\p{L}]|vom |der )(Abstand|Unterschiede?|Differenz|Summe|Gesamt|Gesamtzahl|Gesamtsumme|insgesamt|Durchschnitt|Mittelwert)(?![\\p{L}])'
});

/** The tools whose data are the layouts, their names among them. */
const LAYOUT_SCREENS = Object.freeze([
	'layout_analysis',
	'layout_editor',
	'layout_optimizer',
	'layout_try'
]);
/** The words that say a program, in the site's two languages and German. */
const PROGRAM =
	'app|application|appli|software|program|programme|logiciel|driver|pilote|Programm|Anwendung|Treiber';

const escaped = (text) => text.replace(/[.*+?^${}()|[\]\\]/g, '\\$&');

/** The former names that no product carries today, and the one the layout still has. */
function formerNames({ manifest } = products) {
	const layout = manifest.products.layout.current.display_plus;
	const names = Object.values(manifest.products)
		.flatMap((product) => product.former.filter((each) => !each.folder_only))
		.flatMap((former) => SHOWN_FIELDS.map((field) => former[field]).filter(Boolean))
		// A bare common word (« studio ») is not a name a reader would recognize.
		.filter((name) => /ergopti/i.test(name));
	return { shared: layout, former: [...new Set(names)].filter((name) => name !== layout) };
}

/** Every text of a catalogue, nested or flat. */
const textsOf = (value) =>
	typeof value === 'string' ? [value] : value ? Object.values(value).flatMap(textsOf) : [];

/** The catalogue entries that name the layout by its placeholder, as patterns of the text shown. */
function layoutSentences(language) {
	const folders = [
		repoPaths.abs('i18n.package', 'locales'),
		repoPaths.abs('site', 'src', 'web', 'lib', 'i18n', 'locales')
	];
	return folders
		.map((folder) => `${folder}/${language}.json`)
		.filter((file) => fs.existsSync(file))
		.flatMap((file) => textsOf(JSON.parse(fs.readFileSync(file, 'utf8'))))
		.filter((text) => text.includes(LAYOUT_PLACEHOLDER))
		.map((text) =>
			products
				.fillText(text)
				.replace(/<[^>]+>/g, '')
				.replace(/\s+/g, ' ')
				.trim()
				.split(/\{[^}]*\}|%\d?s?/)
				.map(escaped)
				.join('.*')
		);
}

/** What the page's side receives, as plain data. */
function wordsFor(languages) {
	const { shared, former } = formerNames();
	return {
		former: former
			.map(escaped)
			.map((name) => `(?<![\\p{L}\\d/._-])${name}(?![\\p{L}\\d_-])`)
			.join('|'),
		shared: escaped(shared),
		program: PROGRAM,
		layoutScreens: LAYOUT_SCREENS,
		sentences: Object.fromEntries(languages.map((each) => [each, layoutSentences(each)])),
		computed: COMPUTED
	};
}

module.exports = { formerNames, layoutSentences, wordsFor };
