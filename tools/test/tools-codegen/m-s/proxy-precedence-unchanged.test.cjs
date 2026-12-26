// tools/test/tools-codegen/m-s/proxy-precedence-unchanged.test.cjs

/**
 * ==============================================================================
 * MODULE: Proxy Precedence Unchanged Script
 * DESCRIPTION:
 * A script that already spells the policy is not written again.
 * ==============================================================================
 */

'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const path = require('node:path');
const { load } = require('../helpers/memory-sandbox.cjs');

const ROOT = path.resolve(path.sep, 'virtual-proxy-tree');
const POLICY = {
	environment_precedence: { https: ['HTTPS_PROXY', 'https_proxy', 'all_proxy'] },
	system_lookup_environment_exclusions: ['HTTPS_PROXY', 'https_proxy']
};

test('only a drifted script is rewritten', () => {
	const { exports: plain } = load('network/codegen-proxy-precedence.cjs');
	const drifted = 'echo "${https_proxy:-${HTTPS_PROXY:-${all_proxy:-}}}"\n';
	const current = plain.project(drifted, POLICY);
	assert.notEqual(current, drifted);
	for (const [text, writes] of [
		[current, 0],
		[drifted, plain.SCRIPTS.length]
	]) {
		const files = { [path.join(ROOT, plain.SOURCE)]: JSON.stringify(POLICY) };
		for (const script of plain.SCRIPTS) files[path.join(ROOT, script)] = text;
		const run = load('network/codegen-proxy-precedence.cjs', { files, roots: [ROOT] });
		run.exports.generate(ROOT);
		assert.equal(run.writes.size, writes);
	}
});
