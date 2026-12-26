// tools/test/test-deprecations.cjs

/**
 * ==============================================================================
 * MODULE: Deprecation Policy Gate
 * DESCRIPTION:
 * Runs deprecations.cjs on manifest/deprecations.json against the
 * tree: each deprecated export of a module's public entry and each
 * deprecated root npm script still exists and still warns until its
 * module reaches the removal major, and is gone once it has. Every rule is
 * proven first on planted entries, so the gate is not green merely because
 * the register is empty.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const { spawnSync } = require('node:child_process');
const deprecations = require('../lib/product/deprecations.cjs');
const modules = require('../lib/modules/modules.cjs');
const repoPaths = require('../lib/repo-paths.cjs');

const ROOT = repoPaths.REPO_ROOT;
const { SCRIPT_WARNING } = deprecations;

/**
 * Says whether an export of a source text exists and warns.
 * @param {string} text The entry's source.
 * @param {string} name The export name.
 * @param {string} id The deprecation id its JSDoc must name.
 * @returns {'warns'|'silent'|'absent'} The state.
 */
function exportState(text, name, id) {
	const declaration = new RegExp(
		`export\\s+(?:async\\s+)?(?:function\\*?|const|let|class)\\s+${name}\\b|exports\\.${name}\\s*=`
	).exec(text);
	if (!declaration) return 'absent';
	const before = text.slice(0, declaration.index);
	const doc = before.lastIndexOf('/**');
	const block = doc === -1 ? '' : before.slice(doc);
	return block.includes('*/') &&
		/@deprecated/.test(block) &&
		block.includes(id) &&
		!block.slice(block.indexOf('*/') + 2).trim()
		? 'warns'
		: 'silent';
}

/**
 * Says whether a root npm script exists and warns.
 * @param {Record<string, string>} scripts The root scripts.
 * @param {string} name The script name.
 * @param {string} id The deprecation id.
 * @returns {'warns'|'silent'|'absent'} The state.
 */
function scriptState(scripts, name, id) {
	if (!Object.hasOwn(scripts, name)) return 'absent';
	return scripts[name].startsWith(`${SCRIPT_WARNING} ${id} && `) ? 'warns' : 'silent';
}

// ----- Planted entries -----
const entry = (fields) => ({
	id: 'old-thing',
	module: 'demo',
	kind: 'export',
	name: 'oldThing',
	since: '1.2.0',
	removal: '2.0.0',
	replacement: 'newThing',
	...fields
});
const source = (warns) =>
	`${warns ? '/**\n * Old.\n * @deprecated old-thing: use newThing.\n */\n' : ''}export function oldThing() {}\n`;
const tree = (version, text, scripts = {}) => ({
	versionOf: (name) => (name === 'demo' ? version : null),
	exportWarns: (_module, name, id) => exportState(text, name, id),
	scriptWarns: (name, id) => scriptState(scripts, name, id)
});
const run = (entries, t) => deprecations.check({ schema: 1, deprecations: entries }, t).join('\n');
assert.equal(run([entry()], tree('1.4.0', source(true))), '');
assert.match(run([entry()], tree('1.4.0', source(false))), /must warn until its removal/);
assert.match(run([entry()], tree('1.4.0', '')), /removed before 2\.0\.0/);
assert.match(run([entry()], tree('2.0.0', source(true))), /has reached removal 2\.0\.0/);
assert.equal(run([entry()], tree('2.1.0', '')), '');
assert.match(
	run([entry({ removal: '1.9.0' })], tree('1.4.0', source(true))),
	/later major version/
);
assert.match(
	run([entry({ removal: '2.1.0' })], tree('1.4.0', source(true))),
	/later major version/
);
assert.match(
	run([entry({ since: '1.5.0' })], tree('1.4.0', source(true))),
	/ahead of demo 1\.4\.0/
);
assert.match(
	run([entry({ module: 'nope' })], tree('1.4.0', source(true))),
	/no MAJOR\.MINOR\.PATCH version/
);
assert.match(run([entry(), entry()], tree('1.4.0', source(true))), /unique/);
assert.match(run([entry({ extra: 'x' })], tree('1.4.0', source(true))), /unknown extra/);
assert.match(run([entry({ kind: 'config-key' })], tree('1.4.0', source(true))), /kind is one of/);
const script = entry({ kind: 'npm-script', name: 'old:task' });
assert.equal(
	run([script], tree('1.4.0', '', { 'old:task': `${SCRIPT_WARNING} old-thing && node x.cjs` })),
	''
);
assert.match(run([script], tree('1.4.0', '', { 'old:task': 'node x.cjs' })), /must warn/);
assert.deepEqual(deprecations.check({ schema: 2 }, tree('1.0.0', '')), [
	'schema 1 with a deprecations list expected'
]);
const unknownScript = spawnSync(
	process.execPath,
	[repoPaths.abs('tools', 'dev', 'deprecated-script.cjs'), 'zz-none'],
	{
		encoding: 'utf8'
	}
);
assert.equal(unknownScript.status, 1);

// ----- The register -----
const register = JSON.parse(
	fs.readFileSync(path.join(ROOT, 'manifest', 'deprecations.json'), 'utf8')
);
const registry = new Map(modules.loadModules(ROOT).map((m) => [m.name, m]));
const scripts = JSON.parse(fs.readFileSync(path.join(ROOT, 'package.json'), 'utf8')).scripts;
const read = (rel) => fs.readFileSync(path.join(ROOT, rel), 'utf8');
const problems = deprecations.check(register, {
	versionOf: (name) =>
		registry.has(name) ? JSON.parse(read(`${registry.get(name).dir}/package.json`)).version : null,
	exportWarns: (name, exported, id) =>
		exportState(read(`${registry.get(name).dir}/${registry.get(name).entry}`), exported, id),
	scriptWarns: (name, id) => scriptState(scripts, name, id)
});
if (problems.length > 0) {
	for (const problem of problems) console.error(`FAIL manifest/deprecations.json: ${problem}`);
	process.exit(1);
}
console.log(
	`deprecations: ok (${register.deprecations.length} entr${register.deprecations.length === 1 ? 'y' : 'ies'}; every policy rule proven on planted entries)`
);
