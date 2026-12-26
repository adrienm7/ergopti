// tools/test/test-false-green-child-scripts.cjs

/**
 * ==============================================================================
 * MODULE: False-Green Scan And Child Scripts
 * DESCRIPTION:
 * The AutoHotkey suite shares one namespace, so the scan follows a helper that
 * another test file defines. A script under fixtures/ runs in a process of its
 * own: a function it names like a helper of the suite must neither hide that
 * helper nor count as one.
 * ==============================================================================
 */
'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const vm = require('node:vm');

const source = fs.readFileSync(path.join(__dirname, 'find-false-greens.cjs'), 'utf8');
const entry = 'process.exit(main());';
assert.ok(source.trimEnd().endsWith(entry), 'isolate the scanner before its CLI entry');

const root = fs.mkdtempSync(path.join(os.tmpdir(), 'false-green-child-'));
const write = (name, text) => {
	const file = path.join(root, 'tests', name);
	fs.mkdirSync(path.dirname(file), { recursive: true });
	fs.writeFileSync(file, text);
	return file;
};

/** The findings of one test file, the scan looking only at the files of `root`. */
const scan = (file, text) => {
	const context = { require, __dirname, tree: path.join(root, 'tests') };
	vm.createContext(context);
	vm.runInContext(source.slice(0, source.lastIndexOf(entry)), context);
	vm.runInContext("TREES.splice(0, TREES.length, { dir: tree, ext: '.ahk' });", context);
	return context.findDeadTests(file, text, '.ahk').map((finding) => finding.text);
};

try {
	write(
		'fixtures/child.ahk',
		'Refused(Work) {\n\treturn Work()\n}\nProved(Work) {\n\tAssertTrue(Work())\n}\n'
	);
	write('unit/helpers.ahk', 'Refused(Work) {\n\tAssertEqual("no", Work())\n}\n');
	const body = (helper) => `_Case() {\n\t${helper}(() => 1)\n}\nTest("one", _Case)\n`;
	const file = write('unit/test_one.ahk', body('Refused'));
	assert.deepEqual([...scan(file, body('Refused'))], [], 'the helper of the suite is followed');
	assert.deepEqual(
		[...scan(file, body('Proved'))],
		['_Case()'],
		'a function only a child script has proves nothing'
	);
} finally {
	fs.rmSync(root, { recursive: true, force: true });
}

console.log('[OK] A child script lends no helper to the suite.');
