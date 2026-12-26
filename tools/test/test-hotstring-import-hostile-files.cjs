// tools/test/test-hotstring-import-hostile-files.cjs

/**
 * ==============================================================================
 * MODULE: Hotstring Import Hostile Files Test
 * DESCRIPTION:
 * Hands the import library files made to harm it, through the YAML and ZIP
 * readers the editor page loads.
 *
 * ROOT CAUSE ENCODED:
 * Those readers are vendored files no lock file names, and stayed at versions
 * with known flaws. A YAML merge gave an entry fields through its prototype.
 * ==============================================================================
 */

'use strict';

const { same } = require('./lib/hotstring-import-check.cjs');
const { Import } = require('../lib/hotstrings/hotstring-import.cjs').loadAll();

/** A source of one text file. */
const textSource = (name, lines) =>
	Import.makeSource(name, [
		{ path: name, bytes: new TextEncoder().encode(`${lines.join('\n')}\n`) }
	]);

// js-yaml before 4.1.1 let a merged mapping set the prototype of an entry, so an
// Espanso file could give it a trigger that no field of the entry shows.
const merged = textSource('hostile.yml', [
	'matches:',
	'  - trigger: ":ok"',
	'    replace: "shown"',
	'  - <<: { __proto__: { trigger: ":bad", replace: "hidden" } }'
]);
same(
	Import.parse(merged, 'espanso').items.map((item) => item.trigger),
	[':ok'],
	'a merge sets the prototype of an entry'
);

console.log('[OK] hotstring import: a hostile file adds nothing its text does not show.');
