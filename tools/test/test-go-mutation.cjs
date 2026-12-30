// tools/test/test-go-mutation.cjs

/**
 * ==============================================================================
 * MODULE: Go Mutation Lane Contract
 * DESCRIPTION:
 * Pins the mutants the lane lists for a small Go module, how each one is
 * compiled, and the verdicts its tests give.
 *
 * FEATURES & RATIONALE:
 * 1. A mutant woven behind the switch must get the verdict its own build would
 *    give: a wrong switch would report a survivor as killed, or hide it.
 * 2. The fixture has one tested and one untested half, so a lane that kills or
 *    spares everything fails here.
 * 3. The lister's own Go tests run first: they name the construct it misreads,
 *    where the lane would only show a wrong list.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { spawnSync } = require('node:child_process');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { abs } = require('../lib/repo-paths.cjs');
const { listGoMutants, openGoLane } = require('../mutation/go-lane.cjs');

const LISTER = abs('tools', 'mutation/go');

const SOURCE = `package sample

import (
	"errors"
	"strings"
)

const limit = 3

type row struct {
	Name string \`json:"name"\`
}

var calls int

func note() { calls++ }

func log(text string) { note() }

func Grade(count int, name string) (string, error) {
	if count <= limit && !strings.HasPrefix(name, "é") {
		log("wording")
		return "low", nil
	}
	defer note()
	for index := 0; index < count; index++ {
		note()
	}
	switch {
	case count == 7:
		return pair()
	}
	return name + "!", errors.New("high")
}

func pair() (string, error) { return "seven", nil }

func Unchecked(value float64) bool {
	return value*2 > -1.5
}
`;
const TESTS = `package sample

import "testing"

func TestGrade(t *testing.T) {
	calls = 0
	for _, c := range []struct {
		count      int
		name, want string
		fails      bool
		calls      int
	}{
		{3, "a", "low", false, 1}, {4, "a", "a!", true, 5}, {3, "éa", "éa!", true, 4},
		{7, "a", "seven", false, 8},
	} {
		calls = 0
		got, err := Grade(c.count, c.name)
		if got != c.want || (err != nil) != c.fails || err != nil && err.Error() != "high" || calls != c.calls {
			t.Errorf("Grade(%d, %q) = %q %v after %d calls", c.count, c.name, got, err, calls)
		}
	}
}

func TestUnchecked(t *testing.T) { Unchecked(1) }
`;
const EXPECTED = [
	'3 -> 4 [build]',
	'`json:"name"` -> `json:"mutated"` [build]',
	'++ -> -- [switch]',
	'note() ->  [switch]',
	'count <= limit && !strings.HasPrefix(name, "é") -> true [switch]',
	'count <= limit && !strings.HasPrefix(name, "é") -> false [switch]',
	'&& -> || [switch]',
	'<= -> < [switch]',
	'<= -> > [switch]',
	'! ->  [switch]',
	'"é" -> "" [switch]',
	'log("wording") ->  [switch]',
	'"low" -> "" [switch]',
	'"low" -> "" [switch]',
	'defer note() ->  [switch]',
	'index < count -> false [switch]',
	'0 -> 1 [switch]',
	'< -> <= [switch]',
	'< -> >= [switch]',
	'++ -> -- [switch]',
	'note() ->  [switch]',
	'count == 7 -> true [switch]',
	'count == 7 -> false [switch]',
	'== -> != [switch]',
	'7 -> 8 [switch]',
	'pair() -> "", nil [switch]',
	'name + "!" -> "" [switch]',
	'errors.New("high") -> nil [switch]',
	'+ -> - [invalid]',
	'"!" -> "" [switch]',
	'"high" -> "" [switch]',
	'"seven" -> "" [switch]',
	'"seven" -> "" [switch]',
	'value*2 > -1.5 -> false [switch]',
	'> -> >= [switch]',
	'> -> <= [switch]',
	'* -> / [switch]',
	'2 -> 3 [switch]',
	'- ->  [switch]',
	'1.5 -> 5/2 [switch]'
];

const describe = ({ original, replacement, form }) => `${original} -> ${replacement} [${form}]`;

/** Judges every mutant in the woven binary and returns the verdicts. */
async function verdicts(lane, mutants) {
	const states = new Map();
	for (const mutant of mutants.filter(({ form }) => form !== 'invalid'))
		states.set(mutant, (await lane.judgeMutant(0, mutant, lane.select([], mutant))).state);
	return states;
}

/** A sample of woven mutants gets the same verdict from a build of its own. */
async function sameVerdictAlone(lane, states) {
	const woven = [...states].filter(([{ form }]) => form === 'switch');
	for (const [mutant, state] of woven.filter((_, index) => index % 6 === 0)) {
		const alone = { ...mutant, form: 'build' };
		const verdict = await lane.judgeMutant(0, alone, lane.select([], alone));
		assert.equal(verdict.state, state, `${describe(mutant)}: the switch and the build disagree`);
	}
}

/** Runs the tests the lister keeps beside its sources. */
function testLister() {
	const result = spawnSync('go', ['test', '-count=1', '.'], { cwd: LISTER, encoding: 'utf8' });
	if (result.error) throw result.error;
	assert.equal(
		result.status,
		0,
		`the lister's own tests failed:\n${result.stdout}${result.stderr}`
	);
	assert.match(result.stdout, /^ok\s/m, 'the lister has no test left');
}

async function main() {
	testLister();
	const root = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-go-lane-'));
	let lane = null;
	try {
		const write = (name, text) => fs.writeFileSync(path.join(root, name), text);
		write('go.mod', 'module sample\n\ngo 1.22\n');
		write('sample.go', SOURCE);
		write('sample_test.go', TESTS);
		const mutants = listGoMutants('sample.go', root);
		assert.deepEqual(mutants.map(describe), EXPECTED);
		for (const { start, end, original } of mutants)
			assert.equal(SOURCE.slice(start, end), original, 'offsets index the JavaScript string');
		const each = async (items, job) => {
			for (const item of items) await job(item, 0);
		};
		lane = await openGoLane({ tests: () => true, root, each });
		const states = await verdicts(lane, mutants);
		const unchecked = SOURCE.slice(0, SOURCE.indexOf('func Unchecked')).split('\n').length;
		const odd = [...states].filter(([{ line, original }, state]) => {
			const survives = line >= unchecked || original.includes('json');
			// A loop that counts down never ends.
			const dead = original === '++' && line > 20 ? 'timeout' : 'killed';
			return state !== (survives ? 'survived' : dead);
		});
		assert.deepEqual(
			odd.map(([mutant, state]) => `${describe(mutant)}: ${state}`),
			[]
		);
		await sameVerdictAlone(lane, states);
		console.log(`[OK] go mutation: ${mutants.length} mutants pinned, ${states.size} judged.`);
	} finally {
		lane?.dispose();
		fs.rmSync(root, { recursive: true, force: true });
	}
}

main().catch((error) => {
	console.error(error);
	process.exitCode = 1;
});
