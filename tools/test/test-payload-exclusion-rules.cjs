// tools/test/test-payload-exclusion-rules.cjs

/**
 * ==============================================================================
 * MODULE: Payload Exclusion Rules
 * DESCRIPTION:
 * What an exclusion group of a packaged application may say and which files it
 * leaves out. The real manifests only show rules that are right, so each
 * refusal is planted here: a misspelt key that would be ignored, a pattern that
 * no longer matches anything, an exception that keeps nothing.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const {
	compileExclusionGroups,
	exclusionFor,
	requireLiveExclusions
} = require('../lib/host/payload-exclusions.cjs');

/** A valid group, with some of its keys changed. */
const group = (changes = {}) => ({
	group: 'docs',
	reason: 'read by people',
	patterns: ['manual/**'],
	...changes
});

// ==============================
// ======= 1/ Refusals =======
// ==============================

for (const groups of [undefined, null, [], {}, 'docs', { length: 1 }])
	assert.throws(() => compileExclusionGroups(groups), {
		message: 'manifest.exclude must be a non-empty array'
	});
const REFUSED = [
	[null, 'manifest.exclude[1] must be an object'],
	['docs', 'manifest.exclude[1] must be an object'],
	[[], 'manifest.exclude[1] must be an object'],
	[group({ pattern: [] }), 'manifest.exclude[1] has an unknown key: pattern'],
	...[undefined, 3, '', 'Docs', '-docs', '1docs', 'docs_', 'my docs', 'docs1'].map((name) => [
		group({ group: name }),
		'manifest.exclude[1].group must be a lowercase kebab-case name'
	]),
	...[undefined, '', 3].map((reason) => [
		group({ reason }),
		'manifest.exclude[1].reason must say why the runtime never reads the group'
	]),
	...[undefined, [], 'manual/**'].map((patterns) => [
		group({ patterns }),
		'manifest.exclude[1].patterns must be a non-empty array'
	]),
	...[null, [], 'manual/a'].map((except) => [
		group({ except }),
		'manifest.exclude[1].except must be a non-empty array when present'
	]),
	[group({ patterns: ['a', ''] }), 'manifest.exclude[1] has an invalid pattern: ""'],
	[group({ patterns: ['/a'] }), 'manifest.exclude[1] has an invalid pattern: "/a"'],
	[group({ patterns: [3] }), 'manifest.exclude[1] has an invalid pattern: 3'],
	[group({ except: ['/a'] }), 'manifest.exclude[1] has an invalid pattern: "/a"'],
	[group({ group: 'first' }), 'manifest.exclude[1].group is duplicated: first']
];
for (const [refused, message] of REFUSED)
	assert.throws(() => compileExclusionGroups([group({ group: 'first' }), refused]), { message });

// ==============================
// ======= 2/ What is left out =======
// ==============================

const groups = compileExclusionGroups([
	group({ patterns: ['manual/**', '*.md'], except: ['manual/LICENSE', 'README.md'] }),
	group({ group: 'test-files', patterns: ['**/tests/**', 'manual/LICENSE.old', 'manual/LICENSE'] }),
	group({ group: 'x' })
]);
const TARGETS = {
	'manual/a/b.txt': { group: 'docs', pattern: 'manual/**' },
	'a.md': { group: 'docs', pattern: '*.md' },
	'deep/a.md': null,
	'README.md': null,
	'code/tests/a.lua': { group: 'test-files', pattern: '**/tests/**' },
	'manual/LICENSE': { group: 'test-files', pattern: 'manual/LICENSE' },
	'code/a.lua': null
};
for (const [target, expected] of Object.entries(TARGETS))
	assert.deepEqual(exclusionFor(groups, target), expected, target);
assert.equal(exclusionFor([], 'a'), null);

// ==============================
// ======= 3/ Living rules =======
// ==============================

const live = () =>
	compileExclusionGroups([
		group({ patterns: ['manual/**', '*.md'], except: ['manual/LICENSE', 'README.md'] })
	]);
const HITS = new Set(['manual/**', '*.md']);
assert.doesNotThrow(() => requireLiveExclusions(live(), HITS, ['manual/LICENSE', 'README.md']));
assert.throws(
	() => requireLiveExclusions(live(), new Set(['manual/**']), ['manual/LICENSE', 'README.md']),
	{ message: 'exclusion docs: pattern *.md matches no tracked file' }
);
assert.throws(() => requireLiveExclusions(live(), HITS, ['manual/LICENSE', 'manual/b']), {
	message: 'exclusion docs: exception README.md keeps no staged file'
});
assert.throws(
	() =>
		requireLiveExclusions(
			compileExclusionGroups([group({ except: ['code/kept'] })]),
			new Set(['manual/**']),
			['code/kept']
		),
	{ message: 'exclusion docs: exception code/kept keeps no staged file' },
	'an exception outside its group keeps nothing the group would drop'
);

console.log('payload exclusion rules: ok');
