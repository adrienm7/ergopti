// tools/test/test-heat-key-label-contrast.cjs

/**
 * ==============================================================================
 * MODULE: Heat Map Key Label Contrast Gate
 * DESCRIPTION:
 * Holds the typing dashboard's two keyboard heat maps (key counts, same-finger
 * bigrams) to 7:1 for each key's label on its fill (WCAG 1.4.6).
 *
 * ROOT CAUSE ENCODED:
 * 1. The maps computed their own colour scales in the page, so a label could
 *    land on a tone neither white nor black reads on. A key now wears one of the
 *    generated tints of its view's hue: every tint of every hue is measured here
 *    under the ink the page gives it, in both appearances.
 * 2. The space bar had an empty label, which keyviz draws as a key that types
 *    nothing: the busiest key of the board was an outline without a colour.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const vm = require('node:vm');
const { shared } = require('../lib/paths.cjs');
const { contrast } = require('../lib/colors/oklch.cjs');
const { loadMetricsTypingPage } = require('./support/metrics-apps-page.cjs');

// WCAG 1.4.6.
const REQUIRED_RATIO = 7;
const SPACE_BAR = '49';
const read = (name) => fs.readFileSync(shared('ui', '_generated', name), 'utf8');

/** The blocks of a generated stylesheet that hold a property, as property maps. */
function blocks(css, property) {
	return [...css.matchAll(/\{([^{}]*)\}/g)]
		.map((match) =>
			Object.fromEntries([...match[1].matchAll(/--([\w-]+):\s*([^;]+);/g)].map((m) => [m[1], m[2]]))
		)
		.filter((block) => property in block);
}

const page = loadMetricsTypingPage();
const paint = (count, most) => vm.runInContext(`heat_key_paint(${count}, ${most})`, page.context);
const name = (css) => /^var\(--([\w-]+)\)$/.exec(css)[1];

// Light, dark by the system, dark by the setting: the scale and the hues in that order.
const scales = blocks(read('theme_scale.css'), 'scale-text');
const hues = blocks(read('subject_hues.css'), 'subject-heat-1');
assert.equal(scales.length, 3, 'the three appearances of the scale');
assert.ok(hues.length > 0 && hues.length % scales.length === 0, 'as many hues in each');
const perAppearance = hues.length / scales.length;

let measured = 0;
const worn = new Set();
for (let count = 0; count <= 1000; count++) {
	const { fill, ink } = paint(count, 1000);
	if (worn.has(fill)) continue;
	worn.add(fill);
	hues.forEach((hue, index) => {
		const colours = { ...scales[Math.floor(index / perAppearance)], ...hue };
		assert.ok(colours[name(fill)], `${fill} is generated`);
		const ratio = contrast(colours[name(ink)], colours[name(fill)]);
		assert.ok(ratio >= REQUIRED_RATIO, `${ink} on ${fill}: ${ratio.toFixed(2)}:1`);
		measured++;
	});
}
assert.equal(worn.size, 5, 'an empty key, three tints and the hue itself');
assert.notEqual(paint(1, 1000).fill, paint(0, 1000).fill, 'one press already shows');

// Both maps draw the space bar as a key that types something.
vm.runInContext(
	`app_state.data = { kc: { ${SPACE_BAR}: { count: 9 } }, kc_physical: { ${SPACE_BAR}: { count: 9 } } };`,
	page.context
);
for (const driver of ['macos', 'windows']) {
	page.context.window.driver_meta = { os: driver };
	const label = vm.runInContext(`heatmap_key_label('${SPACE_BAR}', {}).label_disp`, page.context);
	assert.ok(label.trim(), `${driver}: the space bar has a label`);
}

console.log(`test-heat-key-label-contrast: PASS (${measured} labels at 7:1 or more)`);
