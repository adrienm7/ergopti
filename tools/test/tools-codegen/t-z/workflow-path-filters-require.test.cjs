// tools/test/tools-codegen/t-z/workflow-path-filters-require.test.cjs

/**
 * ==============================================================================
 * MODULE: Workflow Path Filter Loading
 * DESCRIPTION:
 * Requiring the generator rewrites nothing, even where a workflow has drifted.
 * ==============================================================================
 */

'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const path = require('node:path');
const { REPO_ROOT, rel } = require('#paths');
const { load } = require('../helpers/memory-sandbox.cjs');

const SPEC = path.join(REPO_ROOT, rel('tools.ci', 'scope/workflow-path-filters.json'));
const WORKFLOW = path.join(REPO_ROOT, rel('github.workflows', 'fixture.yml'));

test('a drifted workflow is left alone by a require', () => {
	const run = load('repository/codegen-workflow-path-filters.cjs', {
		files: {
			[SPEC]: JSON.stringify({ 'fixture.yml': { one: [] } }),
			[WORKFLOW]: `# BEGIN GENERATED path filter: one
- 'stale'
# END GENERATED path filter: one
`
		}
	});
	assert.equal(run.writes.size, 0);
	assert.deepEqual(run.logs, []);
});
