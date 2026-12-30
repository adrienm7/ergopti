// tools/test/mutation/tools/build/lib/kla-world.cjs

/**
 * ==============================================================================
 * MODULE: KLA Import Test World
 * DESCRIPTION:
 * The fake checkout, page scripts and JSON files the KLA import suites run over.
 * ==============================================================================
 */

'use strict';

const path = require('node:path');
const paths = require('../../../../../lib/paths.cjs');
const repoPaths = require('../../../../../lib/repo-paths.cjs');
const { loadBuildTool, plain, tableFs } = require('./load-build-tool.cjs');

const TOOL = 'imports/import-kla-layouts.cjs';
const DIR = path.join(path.sep, 'kla');
const LIBRARY = repoPaths.abs('analyzer', 'catalog', 'common', 'layout_library.json');
const CREDITS = repoPaths.abs('analyzer', 'catalog', 'common', 'layout_credits.json');
const SCRIPTS = [
	'layout_analysis/_generated/analysis_data.js',
	'layout_analysis/analysis_engine.js',
	'layout_analysis/layout_formats.js'
];
const DUPLICATE = 'the same letters and digits as a library layout';
const XKB_REPLACED =
	'replaced by the official XKB layout of xkeyboard-config, with its dead keys and AltGr level';
const CODES = ['KeyQ', 'KeyW', 'KeyE', 'Digit1', 'Digit0', 'ThumbL'];

/** Rows typing one character per letter given, on Q, W and E. */
const typing = (letters) =>
	Object.fromEntries(
		Array.from(letters, (char, at) => [CODES[at], [char, null, null, null, 'fifth']])
	);

/**
 * A KLA file, which the fake reader answers as it is told.
 * @param {string|object} rows Its letters on Q, W and E, or its rows.
 * @param {object} [json] The file's own fields.
 * @param {object[]} [unmapped] What the reader could not place.
 * @returns {object} The file's JSON.
 */
const kla = (rows, json = {}, unmapped = []) => ({
	label: 'Label',
	...json,
	read: { layout: { rows: typeof rows === 'string' ? typing(rows) : rows }, unmapped }
});

/**
 * The tool on a fake checkout.
 * @param {Object<string, object>} files File name in layouts/ → JSON (kla()).
 * @param {object} [options]
 * @param {object[]} [options.known] The generated data's layouts.
 * @param {object} [options.library] The library.
 * @param {object} [options.credits] The credit file.
 * @returns {{load: function(string[]=): object, table: object}} The loader and its files.
 */
function setup(files, { known = [], library = {}, credits = {} } = {}) {
	const [data, engine, formats] = SCRIPTS.map((file) => paths.shared('ui', file));
	const table = tableFs({
		[data]: `
			if (typeof TextDecoder !== 'function') throw new Error('no TextDecoder');
			const LAYOUT_ANALYSIS_DATA = { layouts: ${JSON.stringify(known)}, at: new Error().stack };`,
		[engine]: `
			const LAYOUT_ANALYSIS = {
				typingCodes: () => ${JSON.stringify(CODES)},
				after: LAYOUT_ANALYSIS_DATA.layouts.length
			};`,
		[formats]: `
			const LAYOUT_FORMATS = {
				KLA_ACTION_SIGN: /^[⌦⇞]$/,
				fromKla: ({ read, linked }) => {
					// Two keys holding one same value, whatever it is.
					if (linked) read.layout.rows[linked[1]][0] = read.layout.rows[linked[0]][0];
					return read;
				},
				after: LAYOUT_ANALYSIS.after
			};`,
		[LIBRARY]: JSON.stringify(library),
		[CREDITS]: JSON.stringify(credits),
		...Object.fromEntries(
			Object.entries(files).map(([file, json]) => [
				path.join(DIR, 'layouts', file),
				JSON.stringify(json)
			])
		)
	});
	return { table, load: (argv) => loadBuildTool(TOOL, { fs: table, argv }) };
}

/** What classify() makes of files: {imported, notImported, credits}. */
function classify(files, options) {
	const { imported, notImported, credits } = setup(files, options).load().exports.classify(DIR);
	return { imported: plain(imported), notImported, credits: plain(credits) };
}

/** A layout of the generated data. */
const known = (id, letters, fields = {}) => ({
	id,
	name: `Name of ${id}`,
	origin: 'library',
	source: 'other',
	rows: typing(letters),
	...fields
});

/** The entry of a file left out. */
const left = (file, reason, sameAs) => ({
	source: 'kla',
	source_path: `layouts/${file}`,
	reason,
	...(sameAs ? { same_as: sameAs } : {})
});

module.exports = {
	TOOL,
	DIR,
	LIBRARY,
	CREDITS,
	DUPLICATE,
	XKB_REPLACED,
	typing,
	kla,
	setup,
	classify,
	known,
	left,
	CODES,
	SCRIPTS
};
