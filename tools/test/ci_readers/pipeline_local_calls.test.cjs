// tools/test/ci_readers/pipeline_local_calls.test.cjs

/**
 * ==============================================================================
 * MODULE: Local Calls Of The Pipeline Tests
 * DESCRIPTION:
 * ci-pipeline.cjs follows each workflow and action of the repository that CI runs. One
 * written another way than it reads, a comment after its path for example, was left out
 * without a word: every contract test then passed without reading it.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const test = require('node:test');
const { rel } = require('../../lib/repo-paths.cjs');
const pipeline = require('../ci-pipeline.cjs');

const GITHUB = rel('github');
const CALL = `./${GITHUB}/workflows/box.yml`;
const ACTION = `./${GITHUB}/actions/build`;
const STEPS = '    runs-on: ubuntu-latest\n    steps:\n';

/** Opens a checkout whose ci.yml calls box.yml, which runs one local action. */
function open(
	t,
	{
		call = `uses: ${CALL}`,
		action = `- uses: ${ACTION}`,
		built = '- name: Built\n      run: b'
	} = {}
) {
	const root = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-local-calls-'));
	t.after(() => fs.rmSync(root, { recursive: true, force: true }));
	const write = (name, text) => {
		const file = path.join(root, GITHUB, name);
		fs.mkdirSync(path.dirname(file), { recursive: true });
		fs.writeFileSync(file, text);
	};
	write(
		'workflows/ci.yml',
		`jobs:\n  other:\n    uses: ./${GITHUB}/workflows/other.yml\n  box:\n    ${call}\n`
	);
	write('workflows/other.yml', `jobs:\n  side:\n${STEPS}      - run: side\n`);
	write('workflows/box.yml', `jobs:\n  inside:\n${STEPS}      ${action}\n`);
	write('actions/build/action.yml', `runs:\n  using: composite\n  steps:\n    ${built}\n`);
	return pipeline.open(root);
}

test('a called workflow and the action it runs are read', (t) => {
	const opened = open(t);
	assert.equal(opened.findStep('Built').job, 'inside');
	assert.equal(opened.files().length, 3);
});

for (const call of [
	`uses: ${CALL} # why`,
	`uses:  "${CALL}"  # why`,
	`uses: ./${GITHUB}/workflows/sub/box.yml`,
	'uses: ./elsewhere/box.yml'
])
	test(`a workflow called as « ${call} » is refused, not left out`, (t) => {
		assert.throws(() => open(t, { call }).files(), /cannot follow the local call/);
	});

for (const action of [
	`- uses: ${ACTION} # why`,
	`- name: Build\n        uses: ${ACTION} # why`,
	`- uses: ./${GITHUB}/actions/group/build`
])
	test(`an action run as « ${action.replace(/\s+/g, ' ')} » is refused, not left out`, (t) => {
		assert.throws(() => open(t, { action }).files(), /cannot follow the local call/);
	});

test('a local call that a comment or a script only names is no call', (t) => {
	const action = `# uses: ${ACTION} # why\n      - run: |\n          echo "uses: ./x # y"`;
	assert.equal(open(t, { action }).files().length, 3);
});

test('an action that runs itself is refused, and one that calls another out of reach', (t) => {
	assert.throws(
		() => open(t, { built: `- uses: ${ACTION}` }).files(),
		/build\/action\.yml runs itself$/
	);
	assert.throws(
		() => open(t, { built: `- uses: ${ACTION} # why` }).files(),
		/actions\/build\/action\.yml:4: cannot follow the local call/
	);
});
