// tools/test/test-structure-retired-readme-step.cjs

/**
 * ==============================================================================
 * MODULE: Structure Plan Retired README Step
 * DESCRIPTION:
 * The singleton pass retires a code folder's README.md once every other file
 * leaves the folder. The README used to be numbered by its own key, so
 * linux/modules/README.md was S31 ("modules"), between metrics and
 * onboarding, while S33 (shortcuts) and S35 (updater) still had modules to
 * move out of linux/modules: the step deleted the folder's description from
 * a folder that still held code. The retirement now rides with the last step
 * that moves a file out of the folder. The Linux auto-click and OCR capture
 * actions also had no home and kept linux/modules alive after the plan; they
 * are shortcut actions, as on macOS.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const Plan = require('../audit/structure/plan.cjs');
const Rules = require('../audit/structure/rules.cjs');

/** A made-up folder whose README must retire with the last step emptying it. */
function syntheticOrder() {
	const map = new Map([
		['linux/modules/README.md', null],
		['linux/modules/keystats/calendar.lua', 'linux/metrics/engine/calendar.lua'],
		['linux/modules/updater/manager.lua', 'linux/updater/engine/manager.lua'],
		['linux/modules/shortcuts/manager.lua', 'linux/shortcuts/engine/manager.lua']
	]);
	const steps = Plan.steps(map, { byOld: new Map(), stepped: false });
	const owner = steps.find((s) => s.moves.some(([old]) => old === 'linux/modules/README.md'));
	assert.equal(owner.key, 'updater', 'the README retires with the last step leaving its folder');
	assert.ok(!steps.some((s) => s.key === 'modules'), 'no step of its own for the README');
	// A retired README with nothing else leaving its folder keeps its own key.
	const alone = new Map([['linux/lonely/README.md', null]]);
	assert.equal(Plan.retiredReadmeStep(alone, 'linux/lonely/README.md', null), null);
}

/** The live plan leaves nothing under linux/modules once every step is made. */
function liveFolderEmpties() {
	for (const name of ['auto_click.lua', 'ocr_capture.lua'])
		assert.equal(
			Rules.mapPath(`linux/modules/${name}`),
			`linux/shortcuts/engine/actions/${name}`,
			`linux/modules/${name} is a shortcut action`
		);
	const { map } = Plan.moveMap();
	const left = [...map]
		.filter(([old]) => old.startsWith('linux/modules/'))
		.filter(([old, target]) => target === old);
	assert.deepEqual(
		left.map(([old]) => old),
		[],
		'every linux/modules file has a home'
	);
}

syntheticOrder();
liveFolderEmpties();
console.log('[OK] a retired README goes with the step that empties its folder.');
