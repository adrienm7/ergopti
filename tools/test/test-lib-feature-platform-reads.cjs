// tools/test/test-lib-feature-platform-reads.cjs

/**
 * ==============================================================================
 * MODULE: Feature Platform Reads Test
 * DESCRIPTION:
 * Plants a manifest and driver sources, one per spelling of a read, and requires
 * each read of a feature the driver does not declare to be reported.
 *
 * ROOT CAUSE ENCODED:
 * The gate runs on a clean tree, where a scan that recognised no spelling at all
 * would report nothing either.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const {
	PLATFORMS,
	codeLines,
	entryPlatforms,
	platformReadViolations
} = require('../lib/features/feature-platform-reads.cjs');

const manifest = {
	sections: {
		llm: { platforms: ['hs'], trigger: { platforms: [], deep: { platforms: 'ahk' } } },
		metrics: { bar: { platforms: ['linux', 'hs'] } }
	}
};
for (const [entry, platforms] of [
	[{ section: 'llm.trigger', platforms: ['ahk'] }, ['ahk']],
	[{ section: 'llm.trigger', platforms: [] }, ['hs']],
	[{ section: 'llm.trigger' }, ['hs']],
	[{ section: 'llm.trigger.deep' }, ['hs']],
	[{ section: 'llm' }, ['hs']],
	[{ section: 'metrics.bar' }, ['linux', 'hs']],
	[{ section: 'metrics.bar.unknown.child' }, ['linux', 'hs']],
	[{ section: 'metrics' }, ['ahk', 'hs', 'linux']],
	[{ section: 'absent.child' }, ['ahk', 'hs', 'linux']]
])
	assert.deepEqual(entryPlatforms(manifest, entry), platforms, JSON.stringify(entry));
assert.deepEqual(PLATFORMS, ['ahk', 'hs', 'linux']);

assert.equal(
	codeLines('-- lua\n; ahk\n  // js\n\t--x\na -- kept\nb ; kept\nc // kept'),
	'a -- kept\nb ; kept\nc // kept'
);
for (const line of [
	'local x = require("core.proxy.key").new()',
	"local x = require( 'core.proxy.key' ).new()",
	'local x = require("core.proxy.key" ).new()'
])
	assert.equal(codeLines(line), 'local x = require().new()');
assert.equal(codeLines('x = prerequire("a.b")'), 'x = prerequire("a.b")');
assert.equal(codeLines('require("a.b", 1)'), 'require("a.b", 1)');

const declared = {
	sections: {},
	entries: [
		{ section: 'llm.trigger', id: 'apps', platforms: ['hs', 'linux'] },
		{ section: 'metrics', id: 'colors+', platforms: ['ahk'] }
	]
};
const report = (driver, source) =>
	platformReadViolations(declared, [{ driver, rel: 'file.x', source }]);
const told = 'ahk reads llm.trigger.apps (file.x) but the manifest declares it for hs, linux';
for (const read of [
	'Get("llm.trigger.apps")',
	"Get('llm.trigger.apps')",
	'{ Section: "llm.trigger", Key: "apps" }',
	'{ Section:"llm.trigger",Key:"apps" }',
	'{ Section:  "llm.trigger",  Key:  "apps" }',
	'Map["llm.trigger"]["apps"]',
	'{ sec = "llm.trigger", key = "apps" }',
	'{ sec="llm.trigger", label = "x", key="apps" }',
	'{ sec  =  "llm.trigger", key  =  "apps" }'
])
	assert.deepEqual(report('ahk', `one()\n${read}\ntwo()`), [told], read);
for (const other of [
	'; Get("llm.trigger.apps")',
	'require("llm.trigger.apps")',
	'Get("llm.trigger.apps_list")',
	'Get("my.llm.trigger.apps")',
	'Get("llmxtrigger.apps")',
	'{ Section: "llm.trigger", Key: "apps_list" }',
	'{ Section: "llm.trigger" }, { Key: "apps" }',
	'Map["llm.trigger"]["other"]["apps"]',
	'{ sec = "llm.trigger" } { key = "apps" }',
	'{ sec = "llm.trigger",\n key = "apps" }'
])
	assert.deepEqual(report('ahk', other), [], other);
assert.deepEqual(report('hs', 'Get("llm.trigger.apps")'), [], 'a declared driver may read it');

// Every character of a name is itself, never a pattern.
assert.equal(report('hs', '{ sec = "metrics", key = "colors+" }').length, 1);
assert.deepEqual(report('hs', '{ sec = "metrics", key = "colorsss" }  -- colors+'), []);

assert.deepEqual(
	platformReadViolations(declared, [
		{ driver: 'ahk', rel: 'a.ahk', source: '"llm.trigger.apps"' },
		{ driver: 'linux', rel: 'b.lua', source: '"llm.trigger.apps" "metrics.colors+"' },
		{ driver: 'hs', rel: 'c.lua', source: '"metrics.colors+"' }
	]),
	[
		'ahk reads llm.trigger.apps (a.ahk) but the manifest declares it for hs, linux',
		'linux reads metrics.colors+ (b.lua) but the manifest declares it for ahk',
		'hs reads metrics.colors+ (c.lua) but the manifest declares it for ahk'
	]
);
console.log('[OK] feature platform reads: every spelling of an undeclared read is reported.');
