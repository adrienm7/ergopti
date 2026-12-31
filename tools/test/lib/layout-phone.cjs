// tools/test/lib/layout-phone.cjs

/**
 * ==============================================================================
 * MODULE: The Lab's Phone Page, Without A Screen
 * DESCRIPTION:
 * Loads the scripts the phone page names, up to its desk (phone_desk.js), as the
 * page does, and lists the samples of every format the Lab reads.
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');
const repoPaths = require('#paths');
const { PAGES, found } = require(repoPaths.abs('tools.build', 'phone-pages.cjs'));

const FIXTURES = repoPaths.abs('tools.test', 'fixtures');
const THIRD_PARTY = path.join(FIXTURES, 'layout-formats', 'third-party');
const OWN = path.join(FIXTURES, 'layout-formats', 'own');
const LAYOUTS = repoPaths.abs('layouts.registry');
/** The last script that touches no screen. */
const LAST = 'phone_desk.js';

/** The page's own scripts in a context of their own. @returns {object} Its globals. */
function desk() {
	const context = vm.createContext({
		...{ TextDecoder, TextEncoder, CompressionStream, DecompressionStream },
		...{ Blob, Response, ReadableStream, Uint8Array, atob, btoa }
	});
	context.window = context;
	const document = fs.readFileSync(PAGES.layout.index, 'utf8');
	const names = [...document.matchAll(/<script src="([^"]+)"/g)].map(([, name]) => name);
	// The two that speak to a document: the desk gives keys of texts, never words.
	const pure = names
		.slice(0, names.indexOf(LAST) + 1)
		.filter((name) => !/page_locale|i18n/.test(name));
	for (const name of pure) {
		const file = found(PAGES.layout, name);
		vm.runInContext(fs.readFileSync(file, 'utf8'), context, { filename: file });
	}
	return vm.runInContext(
		'({ LAYOUT_PHONE, LAYOUT_FORMATS, LAYOUT_TEXT_LEVELS, PHONE_LAYOUT })',
		context
	);
}

/** One sample of each kind the Lab reads: its name, and its bytes. */
function samples() {
	const files = [
		...[THIRD_PARTY, OWN].flatMap((folder) =>
			fs
				.readdirSync(folder)
				.filter((name) => !/^LICENSE|^README/.test(name))
				.map((name) => path.join(folder, name))
		),
		path.join(FIXTURES, 'kbd-dll', 'bepo.klc'),
		...fs
			.globSync('*/*.keylayout', { cwd: LAYOUTS })
			.sort()
			.map((name) => path.join(LAYOUTS, name))
	];
	return files.map((file) => ({
		name: path.basename(file),
		bytes: new Uint8Array(fs.readFileSync(file))
	}));
}

module.exports = Object.freeze({ desk, samples });
