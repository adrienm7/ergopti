// tools/test/test-lib-feature-family-rule.cjs

/**
 * ==============================================================================
 * MODULE: Feature Family Rule Test
 * DESCRIPTION:
 * Judges planted manifest rows: what a feature and a setting may default to and
 * recommend on each platform, and what an exception must say.
 *
 * ROOT CAUSE ENCODED:
 * The rule reads per-platform values, and a value read from the wrong platform
 * passes for every row whose platforms agree.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { NEUTRAL_VALUES, familyRuleViolations } = require('../lib/features/feature-family-rule.cjs');

const REASON = 'x'.repeat(40);
const problems = (row) => familyRuleViolations([{ name: 'row', ...row }]);
const none = (row) => assert.deepEqual(problems(row), [], JSON.stringify(row));
const one = (row, text) => {
	const found = problems(row);
	assert.equal(found.length, 1, JSON.stringify([row, found]));
	assert.ok(found[0].includes(text), `${found[0]} says ${text}`);
};
assert.deepEqual(NEUTRAL_VALUES, [false, 'none', '']);

for (const neutral of NEUTRAL_VALUES)
	none({ family: 'feature', default: neutral, recommended: 'on' });
for (const active of [true, 'on', 0, null])
	one({ family: 'feature', default: active, recommended: active }, 'neutral value on ahk');
none({ family: 'setting', default: { a: [1] }, recommended: { a: [1] } });
one({ family: 'setting', default: { a: [1] }, recommended: { a: [2] } }, 'recommends its default');
one({ family: 'other', default: true, active_by_default: true }, 'row: declares no family');
one({ default: false }, 'declares no family');
assert.deepEqual(familyRuleViolations([{ name: 'row', path: 'a.row' }, { family: 'setting' }]), [
	'a.row: declares no family (feature or setting)'
]);

// A feature that is a table: its switch is neutral, and its settings are settings.
const table = (from, to) => ({
	family: 'feature',
	type: 'feature',
	default: from,
	recommended: to
});
none(table({ enabled: false, delay: 5 }, { enabled: true, delay: 5 }));
one(table({ enabled: true, delay: 5 }, { enabled: true, delay: 5 }), 'neutral value on ahk');
one(table({ enabled: false, delay: 5 }, { enabled: true, delay: 6 }), 'settings inside a feature');
one({ family: 'feature', default: { enabled: false }, recommended: true }, 'neutral value');

// A value of its own on one platform is judged there, and named.
const setting = { family: 'setting', default: 1, recommended: 1 };
one({ ...setting, default_per_platform: { hs: 2 } }, 'recommends its default on hs');
one({ ...setting, recommended_per_platform: { linux: 2 } }, 'on linux');
one({ ...setting, default_per_platform: { hs: false } }, 'on hs');
none({ ...setting, default_per_platform: { hs: 2 }, recommended_per_platform: { hs: 2 } });
none({ ...setting, default_per_platform: { hs: 2 }, platforms: ['ahk', 'linux'] });
one({ ...setting, default_per_platform: { hs: 2 }, platforms: [] }, 'on hs');
one(
	{ ...setting, default_per_platform: { hs: 2, linux: 3 }, platforms: ['linux', 'hs'] },
	'on linux'
);
none({ family: 'setting', default: 1 });
none({ family: 'setting', recommended: 1 });
none({ family: 'feature', type: 'feature', recommended: { enabled: true } });

for (const active_by_default of [true, false]) {
	one({ ...setting, active_by_default }, 'active_by_default is only for a feature');
	none({ family: 'feature', default: false, recommended: true, active_by_default });
}

// An exception states a reason, and only where the rule is broken.
const broken = { ...setting, recommended: 2 };
none({ ...broken, rule_exception: REASON });
one(broken, 'or declares a rule_exception');
one({ ...setting, rule_exception: REASON }, 'explains nothing');
for (const rule_exception of [REASON.slice(1), ` ${REASON.slice(1)} `, 5, null, { length: 50 }])
	one({ ...broken, rule_exception }, 'must state the reason');
assert.equal(problems({ ...setting, rule_exception: '' }).length, 2);

assert.equal(
	familyRuleViolations([{ name: 'a', ...broken }, { name: 'b' }, { name: 'c', ...broken }]).length,
	3,
	'every row is judged, after a refused one too'
);
console.log('[OK] feature family rule: every value is judged on its own platform.');
