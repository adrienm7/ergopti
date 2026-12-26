// tools/test/support/mutation-import-readers.cjs

/**
 * ==============================================================================
 * MODULE: Import Readers Test Context
 * DESCRIPTION:
 * Loads the import library as the editor page does and hands out the module the
 * readers publish on, so a test calls one reader with its own input.
 *
 * FEATURES & RATIONALE:
 * 1. Same scripts, same order as tools/lib/hotstrings/hotstring-import.cjs.
 * 2. Answers come from another realm: plain() makes them comparable.
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');
const { scripts, UI } = require('../../lib/hotstrings/hotstring-import.cjs');

/** Loads the library; answers { parts, Import, dates, registry }. */
function loadReaders() {
	const context = vm.createContext({ TextDecoder, TextEncoder, atob, btoa, console });
	for (const relative of scripts())
		vm.runInContext(fs.readFileSync(path.join(UI, relative), 'utf8'), context, {
			filename: relative
		});
	const global = (name) => vm.runInContext(name, context);
	return {
		parts: global('HOTSTRING_IMPORT_PARTS'),
		Import: global('HOTSTRING_IMPORT'),
		dates: global('HOTSTRING_TEMPLATE_DATES'),
		registry: global('HOTSTRING_TEMPLATE_REGISTRY')
	};
}

/** A value of the library as plain data of this realm. */
const plain = (value) => JSON.parse(JSON.stringify(value));

module.exports = { loadReaders, plain };
