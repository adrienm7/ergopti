// tools/test/mutation/tools/mutation-ahk/report.test.js

/**
 * ==============================================================================
 * MODULE: Red Tests And Unfit Tests In The Report
 * DESCRIPTION:
 * The lines that name the tests failing without any mutant, and those that cannot
 * judge many mutants in one process, with what they cost.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import fs from 'node:fs';
import { createRequire } from 'node:module';
import path from 'node:path';
import test from 'node:test';

import { Fitness } from '../../../../mutation/ahk-fitness.cjs';
import { RedTests } from '../../../../mutation/ahk-red.cjs';
import repoPaths from '../../../../lib/repo-paths.cjs';
import { saying } from './lib/said.js';
import { inFolder } from './lib/suite.js';

test('each red file quotes three of its tests and counts them all', () => {
	const red = new RedTests();
	assert.deepEqual(red.lines(), [], 'nothing to say while every test is green');
	for (const name of ['a', 'b', 'c']) red.note('one.ahk', name, 5);
	for (const name of ['a', 'b', 'c', 'd']) red.note('two.ahk', name, 4);
	assert.deepEqual(red.lines(), [
		'  windows: 2 chosen test file(s) fail without any mutant. What only their red ' +
			'tests could kill shows as survived, uncovered or not judged: make them pass, then run again.',
		'    one.ahk: 3 of 5 test(s) red: « a », « b », « c »',
		'    two.ahk: all 4 test(s) red: « a », « b », « c », …'
	]);
});

const MUTANT = { file: 'a.ahk', source: 'F() => 1\n' };
const named = (name) => ({ file: `s/${name}.ahk`, test: name });

/** What a run of the tool knows of the tests, over what is kept between runs. */
function fitnessOver(kept = new Map()) {
	const writes = [];
	const cache = {
		get: (key) => kept.get(key),
		set: (key, value) => {
			writes.push(key);
			kept.set(key, value);
		}
	};
	return { fitness: new Fitness(cache, { get: () => 'state' }), writes };
}

test('the tests that send mutants apart are summed up, the costliest first', async () => {
	const { fitness } = fitnessOver();
	assert.deepEqual(fitness.summary(), []);
	const [once, broken] = [named('once'), named('broken')];
	await saying(() => {
		fitness.note(MUTANT, broken, 'first', 'gone', true);
		fitness.note(MUTANT, once, 'second', 'said twice', true);
	});
	fitness.count(MUTANT, [broken, once]);
	fitness.count(MUTANT, [once]);
	assert.deepEqual(fitness.summary(), [
		'  windows: 2 test(s) cannot judge a batch; the mutants each sent apart:',
		'    2 for « once » (s/once.ahk), once: said twice',
		'    1 for « broken » (s/broken.ahk), first: gone'
	]);
});

test('a fault an earlier mutant may have caused still counts for this run', async () => {
	const kept = new Map();
	const { fitness } = fitnessOver(kept);
	await saying(() => fitness.note(MUTANT, named('late'), 'first', 'gone', false));
	assert.deepEqual(fitness.usable(MUTANT, [named('late'), named('good')]), [named('good')]);
	assert.equal(kept.size, 0, 'and for no other');
});

test('what is learned of a test is written once', () => {
	const { fitness, writes } = fitnessOver();
	for (const reached of ['1-2', '1-2', '4-4', '1-2', 'any', '4-4'])
		fitness.learn(MUTANT, named('good'), reached);
	assert.equal(writes.length, 3);
	assert.equal(fitness.reached(MUTANT, named('good')), 'any');
});

test('a change of the tool that judges asks everything again', () =>
	inFolder((root) => {
		const folder = repoPaths.expand('{tools}/mutation');
		const files = fs
			.readdirSync(path.join(repoPaths.REPO_ROOT, folder))
			.filter((name) => name.endsWith('.cjs'));
		const keyOf = (copy, changed) => {
			const at = path.join(root, copy);
			fs.mkdirSync(at);
			for (const name of files)
				fs.copyFileSync(path.join(repoPaths.REPO_ROOT, folder, name), path.join(at, name));
			if (changed) fs.appendFileSync(path.join(at, changed), '// changed\n');
			const { Fitness: Copied } = createRequire(import.meta.url)(path.join(at, 'ahk-fitness.cjs'));
			return new Copied(new Map(), { get: () => 'state' }).key(MUTANT, named('good'));
		};
		const before = keyOf('same');
		assert.equal(keyOf('again'), before);
		for (const name of ['ahk-fitness.cjs', 'ahk-judge.cjs', 'ahk-weave.cjs'])
			assert.notEqual(keyOf(name, name), before, name);
		assert.equal(keyOf('other', 'ahk-red.cjs'), before);
	}));
