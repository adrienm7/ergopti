// tools/test/test-ci-change-impact-limits.cjs

/**
 * ==============================================================================
 * MODULE: Change Impact Boundary Tests
 * DESCRIPTION:
 * Paths beside a ruled folder, names a tools source spells and the reads of a
 * site source, at the edge of each rule.
 *
 * ROOT CAUSE ENCODED:
 * Each rule was tried inside its folder only, so a sibling whose name merely
 * starts the same way could be given the folder's lanes.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { rel } = require('#paths');
const { APP_ROOT: APP } = require('./lib/change-features.cjs');
const Impact = require('../ci/scope/change-impact.cjs');
const { carriedNames } = require('../ci/scope/plan-summary.cjs');

const TOOLS = rel('tools');
const none = () => new Set();
const ports = () => ({
	domains: ['hotstrings'],
	closure: { windows: none(), macos: none(), linux: none() },
	named: () => false
});
const kindOf = (file) => Impact.classifyFile(file, ports()).kind;

function aSiblingIsNotTheFolder() {
	assert.equal(kindOf(`${TOOLS}x/a.lua`), 'unclassified');
	for (const lane of Impact.LANES) {
		assert.equal(kindOf(`${APP}/${lane}/a.lua`), 'driver');
	}
}

function namedToolsAreTheFilesSpelled() {
	const folder = `${TOOLS}/a/b`;
	const files = [`${folder}/index.cjs`, `${folder}/c/index.js`, `${folder}/d.cjs`];
	const tools = { files: new Set(files), folders: new Map([[folder, files]]) };
	const named = (text, from = `${folder}/e.cjs`) => Impact.toolsNamedBy(text, from, tools).sort();
	assert.deepEqual(named("require('./index')"), [files[0]]);
	assert.deepEqual(named("require('./c')"), [files[1]]);
	// A join without one quoted part names no file, not the whole folder.
	assert.deepEqual(named('path.join(__dirname, name)'), []);
	assert.deepEqual(named("path.join(__dirname, 'd.cjs')"), [files[2]]);
}

function aSiteReadStopsAtItsGuardRoot() {
	const top = APP.split('/')[0];
	assert.equal(Impact.siteStringReads(top, `${top}/x/y.json`), false);
	assert.equal(Impact.siteStringReads(`${top}/x`, `${top}/x/y.json`), true);
	assert.equal(Impact.siteStringReads(APP, `${APP}/x/y.json`), false);
	// A folder merely named like the application is an ordinary one below its top folder.
	assert.equal(Impact.siteStringReads(`${APP}x`, `${APP}x/y.json`), true);
	assert.equal(Impact.siteStringReads('', `${top}/y.json`), false);
	assert.equal(Impact.siteReadPort([], new Set())(`${top}/x/y.json`), false);
}

function olderRedsAreCountedPastTheBound() {
	const name = 'n'.repeat(100);
	for (let count = 1; count < 30; count += 1) {
		const reds = Array.from({ length: count }, (_, at) => `${at}${name}`);
		const text = carriedNames(reds);
		const kept = reds.filter((red) => text.includes(red)).length;
		const more = count - kept;
		assert.equal(text, reds.slice(0, kept).join(', ') + (more ? ` and ${more} more` : ''));
		assert.ok(kept > 0);
	}
}

aSiblingIsNotTheFolder();
namedToolsAreTheFilesSpelled();
aSiteReadStopsAtItsGuardRoot();
olderRedsAreCountedPastTheBound();
console.log('PASS change impact boundaries: siblings, named tools and site reads');
