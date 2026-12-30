// tools/test/mutation/tools/mutation-ahk/judge-wine.test.js

/**
 * ==============================================================================
 * MODULE: A Test Asked Which Places It Evaluates
 * DESCRIPTION:
 * The runner that probes one test, run by AutoHotkey itself: a mutant left alive by
 * a test that never evaluates its place is one no batch has to give it again.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import test from 'node:test';

import { childFile, childInclude, tellChildren } from '../../../../mutation/ahk-child.cjs';
import { judging } from '../../../../mutation/ahk-judge.cjs';
import { readSteps } from '../../../../mutation/ahk-steps.cjs';
import { placeFinder, weave } from '../../../../mutation/ahk-weave.cjs';
import { listMutants } from '../../../../mutation/mutants.cjs';
import repoPaths from '../../../../lib/repo-paths.cjs';
import wine from '../../../lib/wine-host.cjs';
import { runAhk, skip } from './lib/wine-script.js';
import { DRIVER, RUNNER } from './lib/wine-shop.js';

const SOURCE = ['Scale(A) {', '\tif A > 2', '\t\treturn A * 10', '\treturn A + 1', '}', ''].join(
	'\n'
);
const MUTANTS = listMutants(SOURCE, 'ahk');
// The suite knows a test file by its path below this folder.
const TEST = 'windows/tests/unit/test_one.ahk';
const FRAMEWORK = path.join(repoPaths.REPO_ROOT, DRIVER, 'tests/test_framework.ahk');

/** The places one test of the suite says it evaluates. */
const probed = (body) =>
	runAhk(
		(folder) => {
			tellChildren(folder);
			const own = (name) => wine.windowsPath(path.join(folder, name));
			const script = RUNNER.map((line) =>
				line.replace('../shop.ahk', 'shop.ahk').replace('%TESTS%', `#Include ${TEST}`)
			);
			return {
				script: judging(script.join('\n'), 'MutationProbe'),
				files: {
					'test_framework.ahk': fs.readFileSync(FRAMEWORK, 'utf8'),
					'shop.ahk': weave(SOURCE, MUTANTS, childInclude(folder)).text,
					[TEST]: `Test("one", () => ${body})\n`,
					tests: '1 1 unit/test_one.ahk\tone\n',
					steps: ''
				},
				env: {
					ERGOPTI_MUTATION_STEPS: own('steps'),
					ERGOPTI_MUTATION_TESTS: own('tests'),
					ERGOPTI_MUTATION_TOLD: wine.windowsPath(childFile(folder))
				}
			};
		},
		(folder, output) => {
			assert.equal(output, '');
			return readSteps(fs.readFileSync(path.join(folder, 'steps'), 'utf8')).places;
		}
	);

/** Whether each operator of the source stands at one of these places. */
const evaluated = (places) => {
	const placeOf = placeFinder(SOURCE);
	const at = (text) => placeOf(MUTANTS.find(({ original }) => original === text));
	return ['>', '*', '+'].filter((operator) => places.includes(at(operator))).join(' ');
};

test('a probed test tells the places it evaluates, and those alone', { skip }, async () => {
	assert.equal(evaluated(await probed('AssertEqual(Scale(1), 2)')), '> +');
	assert.equal(evaluated(await probed('AssertEqual(Scale(3), 30)')), '> *');
});

test('one that enters nothing says so, one that fails says nothing', { skip }, async () => {
	assert.equal(evaluated(await probed('AssertEqual(1, 1)')), '');
	assert.equal(await probed('AssertEqual(Scale(1), 3)'), null);
});
