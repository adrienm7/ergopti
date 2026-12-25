// tools/test/test-subject-hues.cjs

/**
 * ==============================================================================
 * MODULE: Subject Hues Contract
 * DESCRIPTION:
 * Holds the one hue per tab of the dashboards and the analyser: the committed
 * stylesheet is the generator's output, every contrast and neighbour distance
 * holds, and each refusal of the generator is proven on a planted table.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const { smallestDistance } = require('../lib/colors/colour-vision.cjs');
const subjects = require('../codegen/site/codegen-subject-hues.cjs');

const source = subjects.readSource();
const built = subjects.buildSubjects(source);
assert.deepEqual(built.failures, []);
assert.equal(
	fs.readFileSync(subjects.TARGET, 'utf8'),
	subjects.render(built.colours),
	'subject_hues.css is stale: run npm run gen'
);

// Red against its dark olive equal: far for typical vision, near for deutans.
assert.ok(smallestDistance('#a03030', '#6a5a20').vision !== 'typical');
assert.equal(smallestDistance('#123456', '#123456').distance, 0);

/** The failures of the table once changed. */
function planted(change) {
	const table = structuredClone(source);
	change(table);
	return subjects.buildSubjects(table).failures.join('\n');
}

assert.throws(
	() => planted((table) => (table.hue.orange.ink = ['light', 'large'])),
	/no colour of hue 45 reaches/,
	'white text at 5:1 needs the large-text rule'
);
assert.match(
	planted((table) => (table.hue.orange.light = [0.62, 0.17])),
	/orange light block-ink: .* < 4\.5/,
	'the large-text rule keeps its own floor'
);
assert.match(
	planted((table) => (table.tabs.metrics_apps.computer = 'green')),
	/metrics_apps uses a hue twice/
);
assert.match(
	planted((table) => Object.assign(table.hue.red, table.hue.orange, { hue: 38 })),
	/metrics_typing light: orange and red are \d/,
	'two neighbours too close are refused'
);
assert.throws(() => planted((table) => (table.tabs.metrics_apps.computer = 'pink')), /no hue/);
assert.throws(() => planted((table) => (table.hue.red.ink = ['bold', 'light'])), /unknown ink/);

console.log(`[OK] ${Object.keys(source.hue).length} subject hues, light and dark`);
