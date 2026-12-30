// tools/test/mutation/tools/mutation/fixture-states.test.js

/**
 * ==============================================================================
 * MODULE: Verdicts And The Fixtures Behind Them
 * DESCRIPTION:
 * A verdict given with a fixture ends when that fixture changes, in every lane, and
 * outlives a change of any other.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import test from 'node:test';

import { fixturesNamedBy, withFixtures } from '../../../../mutation/fixtures.cjs';

/** Gives some work a tree of these files, and what tells the fixtures a file of it names. */
function inTree(files, work) {
	const root = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-fixtures-'));
	const write = (more) => {
		for (const [file, text] of Object.entries(more)) {
			fs.mkdirSync(path.dirname(path.join(root, file)), { recursive: true });
			fs.writeFileSync(path.join(root, file), text);
		}
	};
	const told = (changed, ...named) => {
		write({ ...files, ...changed });
		return fixturesNamedBy(root, Object.keys({ ...files, ...changed }))(named);
	};
	try {
		return work(told);
	} finally {
		fs.rmSync(root, { recursive: true, force: true });
	}
}

test('a file depends on the fixtures its text names, whatever their folder and case', () => {
	const files = {
		't/a.py': 'open("../x/fixtures/deep/Cases.CSV")\nopen("fixtures/two.part.txt")\n',
		't/b.py': 'open("other.csv")\n',
		'x/fixtures/deep/cases.csv': '1',
		'fixtures/two.part.txt': '1',
		'x/data/other.csv': '1'
	};
	inTree(files, (told) => {
		const before = told({}, 't/a.py');
		assert.notEqual(before, '');
		assert.equal(told({}, 't/a.py'), before);
		assert.notEqual(told({ 'x/fixtures/deep/cases.csv': '2' }, 't/a.py'), before);
		assert.notEqual(told({ 'fixtures/two.part.txt': '2' }, 't/a.py'), before);
		assert.equal(told({}, 't/b.py'), '', 'a file outside the fixtures is none');
		assert.equal(told({}, 't/gone.py'), '');
		assert.equal(told({}, 't/b.py', 't/a.py'), before, 'the files of a list count together');
	});
});

test('a fixture that is code counts with those it names, one that is data alone', () => {
	const files = {
		'a.js': 'run("child.sh")\n',
		'b.js': 'read("list.json")\n',
		'fixtures/child.sh': 'cat list.json\n',
		'fixtures/list.json': '["leaf.txt"]',
		'fixtures/leaf.txt': '1'
	};
	inTree(files, (told) => {
		const [a, b] = [told({}, 'a.js'), told({}, 'b.js')];
		assert.notEqual(told({ 'fixtures/list.json': '["leaf.txt", 2]' }, 'a.js'), a);
		assert.equal(told({ 'fixtures/leaf.txt': '2' }, 'b.js'), b);
	});
});

test('two fixtures of one name both count', () => {
	const files = { 'a.js': 'read("c.txt")\n', 'x/fixtures/c.txt': '1', 'y/fixtures/c.txt': '1' };
	inTree(files, (told) => {
		const before = told({}, 'a.js');
		for (const folder of ['x', 'y'])
			assert.notEqual(told({ [`${folder}/fixtures/c.txt`]: '2' }, 'a.js'), before, folder);
	});
});

test('a page on one line is searched in no time', () => {
	const files = { 'a.js': `"${'x'.repeat(300000)}"`, 'fixtures/c.txt': '1' };
	inTree(files, (told) => {
		const started = Date.now();
		assert.equal(told({}, 'a.js'), '');
		assert.ok(Date.now() - started < 5000);
	});
});

test('a test that names no fixture keeps the state it had', () => {
	assert.equal(withFixtures('state', ''), 'state');
	assert.match(withFixtures('state', 'one'), /^[0-9a-f]{16}$/);
	assert.notEqual(withFixtures('state', 'one'), withFixtures('state', 'two'));
	assert.notEqual(withFixtures('other', 'one'), withFixtures('state', 'one'));
});
