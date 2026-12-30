// tools/codegen/touch-keyboard/codegen-emoji-data.cjs

/**
 * ==============================================================================
 * MODULE: Emoji Data For Pages
 * DESCRIPTION:
 * Writes {packages}/features/touch-keyboard/_generated/web/emoji_data.js: the
 * list of the emojis, the words that find them and the usual ones, as the
 * phone keyboards read them, in one classic script.
 *
 * FEATURES & RATIONALE:
 * 1. A window of the app has no server on macOS and Linux and reads no file:
 *    its data comes as a script, written from the files the phones ship.
 * 2. What a page never reads stays out: the French names of the list, since the host
 *    sends those of the user's language, and the order of the keywords, which sorted
 *    make a smaller package.
 * 3. The texts stay as the files hold them, one string each: a string is read
 *    faster than an object literal of two thousand entries, and
 *    emoji_catalogue.js splits it.
 *
 * USAGE:
 *     node {tools.codegen}/touch-keyboard/codegen-emoji-data.cjs
 * ==============================================================================
 */

'use strict';

const fs = require('fs');
const path = require('path');
const repoPaths = require('../../lib/repo-paths.cjs');

const PACKAGE = ['packages', 'features', 'touch-keyboard'];
const LIST = [...PACKAGE, 'catalog', 'common', 'emoji', 'list.txt'];
const WORDS = [...PACKAGE, 'catalog', 'common', 'emoji', 'words.txt'];
const USUAL = [...PACKAGE, 'catalog', 'common', 'emoji.json'];
const OUT = [...PACKAGE, '_generated', 'web', 'emoji_data.js'];

/**
 * The list without its names: the host sends those of the user's language.
 * @param {string} list
 * @returns {string}
 */
const nameless = (list) => list.replace(/^([^#\t][^\t]*|#[^\t ]+)\t[^\t\n]*/gm, '$1\t');

/**
 * The names and the keywords of each emoji, its keywords in the order of the alphabet.
 * @param {string} words
 * @returns {string}
 */
const sorted = (words) =>
	words.replace(/\|(.*)$/gm, (_, keywords) => `|${keywords.split(' ').sort().join(' ')}`);

/**
 * Builds the output in memory.
 * @returns {Record<string, string>} Absolute output path -> file text.
 */
function build() {
	const read = (file) => fs.readFileSync(repoPaths.abs(...file), 'utf8');
	const data = {
		list: nameless(read(LIST)),
		words: sorted(read(WORDS)),
		usual: JSON.parse(read(USUAL)).usual
	};
	if (typeof data.usual !== 'string' || data.usual === '')
		throw new Error(`${repoPaths.rel(...USUAL)} names no usual emoji`);
	const text =
		`// ${repoPaths.rel(...OUT)}\n\n` +
		'// ==========================================\n' +
		'// AUTO-GENERATED — do not edit manually\n' +
		[LIST, WORDS, USUAL].map((file) => `// Source: ${repoPaths.rel(...file)}\n`).join('') +
		`// Run: node ${repoPaths.rel('tools.codegen', 'touch-keyboard', path.basename(__filename))}\n` +
		'// ==========================================\n\n' +
		'/* exported EMOJI_DATA */\n' +
		'var EMOJI_DATA = {\n' +
		Object.entries(data)
			.map(([name, value]) => `\t${name}: ${JSON.stringify(value)}`)
			.join(',\n') +
		'\n};\n';
	return { [repoPaths.abs(...OUT)]: text };
}

module.exports = { build };

if (require.main === module) {
	for (const [out, text] of Object.entries(build())) {
		fs.mkdirSync(path.dirname(out), { recursive: true });
		fs.writeFileSync(out, text, 'utf8');
		console.log(`[gen] ${repoPaths.rel(...OUT)}`);
	}
}
