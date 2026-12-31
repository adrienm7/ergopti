// tools/test/mutation/tools/mutation-in-memory/lib/small-lot.js

/**
 * ==============================================================================
 * MODULE: Small Lot for the In-Memory Measure
 * DESCRIPTION:
 * A folder with one source and its tests, which the tests of the measure judge
 * as it judges a real lot.
 * ==============================================================================
 */

import fs from 'node:fs';
import { createRequire } from 'node:module';
import os from 'node:os';
import path from 'node:path';

const require = createRequire(import.meta.url);
const { measure } = require('../../../../../mutation/in-memory/measure.cjs');

const HEADING = 'file\tline\toperator\toccurrence\toriginal\treplacement\treason';

const SOURCE = `function greet(name) {
	return name ? 'hello ' + name : 'nobody';
}
function label(count) {
	return count > 0 ? 'some' : 'none';
}
`;

const HEAD = `'use strict';
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const test = require('node:test');
const vm = require('node:vm');
const file = path.join(__dirname, '..', 'page.js');
const page = () => {
	const context = vm.createContext({});
	vm.runInContext(fs.readFileSync(file, 'utf8'), context, { filename: file });
	return context;
};
`;

const TESTS = {
	// label is only asked for a count well above its limit: its other mutants live.
	'page.test.cjs': `${HEAD}
test('a name is greeted', () => assert.equal(page().greet('Ada'), 'hello Ada'));
test('no name is nobody', () => assert.equal(page().greet(''), 'nobody'));
test('five are some', () => assert.equal(page().label(5), 'some'));
`,
	// Green alone, red from its second run in one process, whatever the source says.
	'spoiled.test.cjs': `${HEAD}
let runs = 0;
test('a test its own process spoils', () => {
	page().label(1);
	page().greet('');
	runs += 1;
	assert.equal(runs, 1);
});
`
};

/**
 * Measures the small lot.
 * @param {{mode?: string, tests?: Record<string, string>, equivalents?: string[], runs?: object[]}} [options] `tests`: files added; `equivalents`: rows of the list; `runs`: the options of each measure in turn.
 * @returns {Promise<object[]>} What each measure answers, with the lines it logged.
 */
async function measured({ mode = 'memory', tests = {}, equivalents = [], runs = [{}] } = {}) {
	const root = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-small-lot-'));
	try {
		fs.mkdirSync(path.join(root, 'tests'));
		fs.writeFileSync(path.join(root, 'page.js'), SOURCE);
		for (const [name, text] of Object.entries({ ...TESTS, ...tests }))
			fs.writeFileSync(path.join(root, 'tests', name), text);
		const lot = {
			root,
			cache: path.join(root, 'cache'),
			expand: (file) => file,
			tests: ['tests'],
			sources: [{ file: 'page.js', mode, tests: '.' }],
			equivalents: [HEADING, ...equivalents].join('\n')
		};
		const answers = [];
		for (const run of runs) {
			const logged = [];
			const log = (line) => logged.push(line);
			answers.push({ ...(await measure(lot, { workers: 2, log, ...run })), logged });
		}
		return answers;
	} finally {
		fs.rmSync(root, { recursive: true, force: true });
	}
}

export { HEAD, measured };
