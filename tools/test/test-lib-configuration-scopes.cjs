// tools/test/test-lib-configuration-scopes.cjs

/**
 * ==============================================================================
 * MODULE: Configuration Scope Types Test
 * DESCRIPTION:
 * Derives the value type of planted dynamic defaults, and refuses the values and
 * the action parameters no driver could read back.
 *
 * ROOT CAUSE ENCODED:
 * AutoHotkey reads false and zero alike, so a type derived wrongly here changes
 * a stored setting on Windows only.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const repoPaths = require('../lib/repo-paths.cjs');
const { normalizeScopes } = require('../lib/features/configuration-scopes.cjs');

const defaults = (entry) => ({ apps: { dynamic_defaults: [{ prefix: 'p.', ...entry }] } });
const typeOf = (entry) => normalizeScopes(defaults(entry)).apps.dynamic_defaults[0].type;

for (const [value, recommended, type] of [
	[false, true, 'boolean'],
	[0, 1, 'integer'],
	[0.5, 1, 'number'],
	[1, 0.5, 'number'],
	[1.5, 2.5, 'number'],
	['', 'a', 'string'],
	[[], [], 'array'],
	[[1, 'a', true], [0.5], 'array']
]) {
	const entry = { default: value, recommended };
	assert.equal(typeOf(entry), type, JSON.stringify(entry));
	assert.equal(typeOf({ ...entry, type }), type, 'the right type may be written');
	assert.throws(
		() => typeOf({ ...entry, type: 'other' }),
		/type disagrees with its values in scope apps: p\./
	);
}
for (const [value, recommended] of [
	[0, false],
	[false, 0],
	['1', 1],
	[[], ''],
	[{}, {}],
	[null, null],
	[undefined, undefined],
	[NaN, 1],
	[1, Infinity],
	[-Infinity, 1],
	[[{}], []],
	[[], [{}]],
	[[1, NaN], []],
	[[], [null]],
	[[[1]], []]
])
	assert.throws(
		() => typeOf({ default: value, recommended }),
		/Invalid dynamic default values in scope apps: p\./,
		`${value} ${recommended}`
	);

// The declaration's own schema says which parameters and domains exist.
const schema = JSON.parse(
	fs.readFileSync(
		repoPaths.abs('ergoptia.shared', 'settings/data/features/manifest.schema.json'),
		'utf8'
	)
);
const shape = schema.$defs.configuration_scope.properties.action_parameters.properties;
const restore = shape.restore.const;
const [domain, other = domain] = shape.domains.items.enum;
const scope = (action_parameters) => ({ apps: { action_parameters } });

const source = {
	apps: { action_parameters: { restore, domains: [domain] }, dynamic_defaults: [] },
	plain: { dynamic_defaults: [{ prefix: 'q.', default: 1, recommended: 2 }] },
	empty: {}
};
const before = structuredClone(source);
const normalized = normalizeScopes(source);
assert.deepEqual(source, before, 'the declarations are not edited');
assert.deepEqual(normalized, {
	...before,
	plain: { dynamic_defaults: [{ prefix: 'q.', default: 1, recommended: 2, type: 'integer' }] }
});

for (const parameters of [
	null,
	'text',
	{ domains: [domain] },
	{ restore: `${restore}x`, domains: [domain] },
	{ restore },
	{ restore, domains: domain },
	{ restore, domains: [] },
	{ restore, domains: [domain, domain] },
	{ restore, domains: [domain, 'nowhere'] },
	{ restore, domains: ['nowhere'] },
	{ restore, domains: [other], more: 1 }
])
	assert.throws(
		() => normalizeScopes(scope(parameters)),
		/Invalid action parameter ownership in scope apps/,
		JSON.stringify(parameters)
	);
console.log('[OK] configuration scope types: each default has one type, or is refused.');
