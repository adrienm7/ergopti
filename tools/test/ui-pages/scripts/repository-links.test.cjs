// tools/test/ui-pages/scripts/repository-links.test.cjs

/**
 * ==============================================================================
 * MODULE: Repository Link Policy Behaviour Test
 * DESCRIPTION:
 * Runs the real repository_links.js: the only https surface a release note may link.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const vm = require('node:vm');
const { shared } = require('../../../lib/paths.cjs');
const { withMutant } = require('../../support/mutant-sandbox.cjs');

const window = {};
vm.runInContext(
	fs.readFileSync(shared('ui/repository_links.js'), 'utf8'),
	vm.createContext(
		withMutant({ window, URL, ERGOPTI_IDENTIFIERS: { hosts: { github: 'github.test' } } })
	)
);
const allowed = (value, owner = 'own', repo = 'rep') => window.isRepositoryUrl(value, owner, repo);
const ROOT = 'https://github.test/own/rep';

for (const url of [
	ROOT,
	`${ROOT}/`,
	`${ROOT}/releases/tag/v1?x=1#y`,
	'https://GITHUB.test:443/own/rep',
	`${ROOT}/a%20b`,
	`${ROOT}/a~b`,
	`${ROOT}/a..b`
]) {
	assert.equal(allowed(url), true, url);
}
for (const url of [
	'http://github.test/own/rep',
	'https://evil.test/own/rep',
	'https://github.test.evil.test/own/rep',
	'https://user@github.test/own/rep',
	'https://:secret@github.test/own/rep',
	'https://github.test:8443/own/rep',
	'https://github.test/own/rep-evil',
	'https://github.test/own',
	'https://github.test/x/own/rep',
	'https://github.test/x/own/rep/y',
	`${ROOT}/a%5Cb`,
	`${ROOT}/a%00b`,
	`${ROOT}/a%1Fb`,
	`${ROOT}/a%7Fb`,
	`${ROOT}/a%2F..%2Fb`,
	`${ROOT}/%E0%A4%A`,
	'not a url',
	''
]) {
	assert.equal(allowed(url), false, url);
}

// Arguments that would coerce into a match are refused for their type or emptiness
const coerces = (text) => ({ toString: () => text });
assert.equal(allowed(coerces(ROOT)), false);
assert.equal(allowed(undefined), false);
assert.equal(allowed(ROOT, coerces('own')), false);
assert.equal(allowed(ROOT, 'own', coerces('rep')), false);
assert.equal(allowed('https://github.test//rep', ''), false);
assert.equal(allowed('https://github.test/own/', 'own', ''), false);

console.log('[OK] repository_links: the repository https surface and nothing else.');
