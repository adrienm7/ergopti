// tools/test/test-mutation-import-adapters-c-core.cjs

/**
 * ==============================================================================
 * MODULE: Hotstring Import Item Shape and Missing Script Tests
 * DESCRIPTION:
 * What every reader hands over: an imported item says only what its source
 * said, and a page that forgot one of the library's scripts is told which one.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');
const Loader = require('../lib/hotstrings/hotstring-import.cjs');

/** The library of a page that loads every script but the ones named. */
function pageWithout(missing) {
	const context = vm.createContext({ TextDecoder, TextEncoder, atob, btoa, console });
	for (const script of Loader.scripts()) {
		if (script.includes(missing)) continue;
		vm.runInContext(fs.readFileSync(path.join(Loader.UI, script), 'utf8'), context);
	}
	return vm.runInContext('HOTSTRING_IMPORT', context);
}

/** The items one two-column line gives. */
function itemsOf(Import, line) {
	const bytes = new TextEncoder().encode(line);
	const source = Import.makeSource('list.csv', [{ path: 'list.csv', bytes }]);
	return Import.parse(source, 'csv').items;
}

// ====================================
// ======= 1/ One item ================
// ====================================

{
	// A snippet with one text carries no other results, no rank and no switch.
	const [item] = itemsOf(Loader.load(), 'btw,by the way\n');
	assert.deepEqual(Object.keys(item).sort(), [
		'category',
		'flags',
		'label',
		'lookalikes',
		'output',
		'template',
		'trigger',
		'where'
	]);
}

// ====================================
// ======= 2/ A missing script ========
// ====================================

{
	// A snippet that needs the template language is compiled with the registry.
	const Import = pageWithout('hotstring_template_registry');
	assert.throws(
		() => Import.parse(templateSource(Import), 'espanso'),
		/the page must load HOTSTRING_TEMPLATE_REGISTRY first/
	);
}

/** A source whose one snippet types the clipboard. */
function templateSource(Import) {
	const text = 'matches:\n  - trigger: ":c"\n    replace: "{{clipboard}}"\n';
	const bytes = new TextEncoder().encode(text);
	return Import.makeSource('base.yml', [{ path: 'base.yml', bytes }]);
}

console.log('Import library: an item holds what its source said, a missing script is named.');
