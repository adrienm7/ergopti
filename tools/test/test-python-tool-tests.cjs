// tools/test/test-python-tool-tests.cjs

/**
 * The runner of the Python tests of the tools folder (run-python-tool-tests.cjs).
 *
 * ROOT CAUSE: no gate ran those files, so a digest one of them pins stayed wrong
 * after a folder was renamed. These checks fail if the runner forgets a test, calls
 * a red one green, or leaves out one the change can break.
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { pythonExecutable } = require('../lib/host/python.cjs');
const { rel } = require('../lib/repo-paths.cjs');
const { partOf, redOf, runnable, touched } = require('./run-python-tool-tests.cjs');

const at = (file) => `${rel('tools')}/${file}`;
const tracked = ['b/two_test.py', 'a/one_test.py', 'a/called_test.py'].map(at);
assert.deepEqual(runnable(tracked, { 'a/called_test.py': 'its caller gives it a path' }), [
	at('a/one_test.py'),
	at('b/two_test.py')
]);
assert.throws(() => runnable(tracked, { 'a/gone_test.py': 'x' }), /gone_test\.py is left out/);

const tests = ['a', 'b', 'c', 'd', 'e'];
const partsOf = (all) => [1, 2, 3].map((index) => partOf(all, `${index}/3`));
assert.deepEqual(partsOf(tests).flat().sort(), tests, 'each test is in one part');
assert.ok(
	partsOf(tests).every((part) => part.length < tests.length),
	'and they are spread'
);
assert.deepEqual(
	partsOf(['0', ...tests]).map((part) => part.filter((test) => test !== '0')),
	partsOf(tests),
	'a new test moves none'
);
for (const wrong of ['0/3', '4/3', '1', '1/0', ''])
	assert.throws(() => partOf(tests, wrong), /no such part/, wrong);

const texts = { x: 'import probe_owner', y: 'import other', z: '' };
const changed = (...files) => touched(Object.keys(texts), files, (file) => texts[file]);
assert.deepEqual(changed(at('a/probe_owner.py')), ['x'], 'the test that imports the change');
assert.deepEqual(changed('z'), ['z'], 'a changed test');
assert.deepEqual(changed('page.md'), []);

const folder = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-python-tools-'));
try {
	const python = pythonExecutable();
	fs.writeFileSync(path.join(folder, 'green_test.py'), 'print("fine")\n');
	fs.writeFileSync(path.join(folder, 'red_test.py'), 'print("seen")\nraise SystemExit(3)\n');
	fs.writeFileSync(path.join(folder, 'broken_test.py'), 'def (:\n');
	assert.equal(redOf(python, 'green_test.py', folder), '');
	assert.equal(redOf(python, 'red_test.py', folder), 'red_test.py: exit 3\n  seen');
	assert.match(redOf(python, 'broken_test.py', folder), /exit 1[^]*SyntaxError/);
	assert.match(redOf(path.join(folder, 'none'), 'green_test.py', folder), /ENOENT/);
} finally {
	fs.rmSync(folder, { recursive: true, force: true });
}
console.log('Python tool test runner: selection, parts and verdicts passed.');
