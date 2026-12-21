// tools/test/test-heat-key-label-contrast.cjs

/**
 * ==============================================================================
 * MODULE: Heat Map Key Label Contrast Gate
 * DESCRIPTION:
 * Holds the typing dashboard's two keyboard heat maps (key counts, same-finger
 * bigrams) to 7:1 for each key's label on its fill (WCAG 1.4.6).
 *
 * ROOT CAUSE ENCODED:
 * 1. The maps drew white ink on every key with presses and grey ink (#555) on
 *    an empty key. The heat scale runs from dark blue through orange to red,
 *    and white reads at only 2.2:1 to 4:1 on its warm half, #555 on the empty
 *    key's near-black fill read 2.2:1. The app windows gate's pixel check of
 *    SVG labels (tools/test/lib/htmlcs.cjs) found 131 labels per scheme.
 * 2. A black or white ink alone cannot fix it: between the two there is a band
 *    of mid tones (luminance 0.1 to 0.3) that neither reads on at 7:1, and the
 *    scale crosses it, so a fill in that band is moved to its nearer edge.
 * 3. The browser script is loaded as a classic script, so its helpers are read
 *    from the source and run here with the theme tokens they ask for.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const vm = require('node:vm');
const { shared } = require('../lib/paths.cjs');

const SOURCE = fs.readFileSync(shared('ui', 'metrics_typing', 'table.js'), 'utf8');
// WCAG 1.4.6.
const REQUIRED_RATIO = 7;
// The theme tokens the helpers read (theme.css).
const TOKENS = Object.freeze({ white: '#ffffff', black: '#000000', 'grey-ccc': '#cccccc' });
// The step of the sampled colour grid, and of the empty keys' fills.
const GRID_STEP = 17;
const EMPTY_FILLS = Object.freeze(['#1e1e2e', '#1e2e1e']);

/**
 * Loads the helpers of the key painting from the page script.
 * @returns {{readable_key_paint: function, heat_key_bytes: function, heat_key_ratio: function}}
 */
function loadHelpers() {
	const start = SOURCE.indexOf('// Contrast of a key');
	const stop = SOURCE.indexOf('/**\n * Renders the keyboard heatmap of physical presses');
	assert.ok(start >= 0 && stop > start, 'The key painting helpers are in table.js');
	const context = vm.createContext({
		ThemeTokens: {
			color(name) {
				assert.ok(Object.hasOwn(TOKENS, name), 'Unexpected theme token ' + name);
				return TOKENS[name];
			}
		},
		Math,
		Number,
		parseInt,
		Error
	});
	vm.runInContext(
		SOURCE.slice(start, stop) +
			'\nthis.helpers = { readable_key_paint, heat_key_bytes, heat_key_ratio };',
		context
	);
	return context.helpers;
}

const { readable_key_paint: paint, heat_key_bytes: bytes, heat_key_ratio: ratio } = loadHelpers();

// Every sampled fill of the colour cube gets an ink that reads at 7:1.
let moved = 0;
let kept = 0;
for (let red = 0; red <= 255; red += GRID_STEP)
	for (let green = 0; green <= 255; green += GRID_STEP)
		for (let blue = 0; blue <= 255; blue += GRID_STEP) {
			const fill = `rgb(${red},${green},${blue})`;
			const painted = paint(fill, null);
			assert.ok(
				ratio(bytes(painted.fill), bytes(painted.ink)) >= REQUIRED_RATIO,
				`${fill} gets an ink that reads: ${painted.fill} with ${painted.ink}`
			);
			if (painted.fill === fill) kept++;
			else moved++;
		}
assert.ok(kept > 0 && moved > 0, 'Some fills read as they are and the band in between moves');

// The scale's own warm half, which white could not read on, now does.
for (const fill of ['rgb(220,130,20)', 'rgb(255,20,0)', 'rgb(125,90,75)']) {
	const painted = paint(fill, null);
	assert.ok(ratio(bytes(painted.fill), bytes(painted.ink)) >= REQUIRED_RATIO, fill);
}
assert.ok(
	ratio(bytes('rgb(220,130,20)'), bytes('#ffffff')) < REQUIRED_RATIO,
	'White did not read there'
);

// An empty key keeps its muted ink when that reads, white when it does not.
for (const fill of EMPTY_FILLS) {
	const muted = paint(fill, TOKENS['grey-ccc']);
	assert.equal(muted.fill, fill, 'The fill of an empty key stays');
	assert.equal(muted.ink, TOKENS['grey-ccc'], 'The muted ink of an empty key stays');
	const dim = paint(fill, '#555555');
	assert.ok(
		ratio(bytes(dim.fill), bytes(dim.ink)) >= REQUIRED_RATIO,
		'An ink that does not read is replaced (the old #555 read 2.2:1)'
	);
}

// Both heat maps paint their keys through the helper, none draws the old inks.
assert.equal(
	SOURCE.match(/readable_key_paint\(/g).length,
	3,
	'The helper is defined once and used by the two heat maps'
);
assert.ok(
	!/ThemeTokens\.color\('grey-555'\) : ThemeTokens\.color\('white'\)/.test(SOURCE),
	'No heat map keeps the fixed grey and white inks'
);

console.log(
	'test-heat-key-label-contrast: PASS (' + (kept + moved) + ' fills, every label at 7:1 or more)'
);
