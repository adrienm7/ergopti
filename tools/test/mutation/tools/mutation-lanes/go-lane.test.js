// tools/test/mutation/tools/mutation-lanes/go-lane.test.js

/**
 * ==============================================================================
 * MODULE: Go Lane Runs
 * DESCRIPTION:
 * A small module: which tests reach a mutant and in what runs, when a failure
 * is a kill, and what stops the lane. A test failing once by chance must not
 * count; a test red without a mutant must not judge.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import { spawnSync } from 'node:child_process';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import test, { after } from 'node:test';

import { listGoMutants, openGoLane } from '../../../../mutation/go-lane.cjs';
import { write } from './lib/repository.js';

const skip =
	(spawnSync('go', ['version']).error && 'needs the Go toolchain') ||
	(process.platform === 'win32' && 'the lanes end process groups');

const SOURCE = `package sample

const limit = 3

func Over(count int) bool { return count > limit }

func Twice(count int) int { return count * 2 }

func Alone() int { return 7 }
`;
// The first run of each test under a mutant fails once, then passes.
const TESTS = `package sample

import (
	"os"
	"testing"
	"time"
)

func TestOver(t *testing.T) {
	if Over(3) || !Over(4) {
		t.Fatal("over")
	}
}

func TestTwice(t *testing.T) {
	time.Sleep(700 * time.Millisecond)
	flag := os.Getenv("SAMPLE_FLAKY")
	if flag != "" && Twice(2) != 4 {
		if _, err := os.Stat(flag); err != nil {
			os.WriteFile(flag, nil, 0o600)
			t.Fatal("once")
		}
		return
	}
	if Twice(2) != 4 {
		t.Fatal("twice")
	}
}
`;

const OTHER = process.platform === 'darwin' ? 'windows' : 'darwin';
// The lane opens every module listed by the process, so the tests share one.
const root = fs.realpathSync(fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-go-sample-')));
after(() => fs.rmSync(root, { recursive: true, force: true }));
write(root, {
	'm/go.mod': 'module sample\n\ngo 1.22\n',
	'm/sample.go': SOURCE,
	'm/sample_test.go': TESTS,
	'm/quiet/quiet.go': 'package quiet\n',
	// A binary without any test: it is asked for its tests all the same.
	'm/quiet/quiet_test.go': 'package quiet\n\nfunc helper() int { return 1 }\n',
	'm/never.go': '//go:build never\n\npackage sample\n',
	[`m/elsewhere_${OTHER}.go`]: 'package sample\n\nfunc Elsewhere() int { return 5 }\n'
});

/** The mutants of the module, and a lane over it, disposed afterwards. */
async function inModule(body, { accepts = () => true } = {}) {
	let lane = null;
	const each = async (items, job) => {
		for (const item of items) await job(item, 0);
	};
	const open = async () => (lane = await openGoLane({ tests: accepts, root, each }));
	try {
		await body({ mutants: listGoMutants('m/sample.go', root), open });
	} finally {
		lane?.dispose();
	}
}

const one = (mutants, original) => mutants.find((mutant) => mutant.original === original);
const TWICE = 'm/sample_test.go#TestTwice';
const OVER = 'm/sample_test.go#TestOver';

test('the tests reaching a mutant run quickest first, in runs of their own', { skip }, () =>
	inModule(async ({ mutants, open }) => {
		const lane = await open();
		assert.deepEqual([...lane.tests.keys()].sort(), [OVER, TWICE]);
		assert.match(lane.hashOf(OVER), /^[0-9a-f]{16}$/);
		assert.equal(lane.hashOf('m/sample_test.go#TestNone'), undefined);
		assert.deepEqual(lane.select([], one(mutants, '>')), [OVER]);
		assert.deepEqual(lane.select([], one(mutants, '*')), [TWICE]);
		assert.deepEqual(lane.select([], one(mutants, '7')), []);
		const built = one(mutants, '3');
		assert.equal(built.form, 'build');
		assert.deepEqual(lane.select([], built), [OVER, TWICE]);
		assert.deepEqual(
			lane.chunks([OVER, TWICE]).map(({ ids }) => ids),
			[[OVER], [TWICE]]
		);
		assert.deepEqual(
			lane.chunks([TWICE, OVER]).map(({ ids }) => ids),
			[[TWICE], [OVER]]
		);
		assert.deepEqual(lane.loads(['a', 'b']), [true, true]);
		assert.deepEqual(await lane.judgeMutant(0, built, [OVER, TWICE]), {
			state: 'killed',
			tests: [OVER]
		});
		assert.deepEqual(await lane.judgeMutant(0, one(mutants, '7'), []), {
			state: 'survived',
			tests: []
		});
	})
);

test('a failure that does not happen twice is no kill', { skip }, () =>
	inModule(async ({ mutants, open }) => {
		const lane = await open();
		const mutant = one(mutants, '*');
		process.env.SAMPLE_FLAKY = path.join(root, 'flag');
		try {
			assert.deepEqual(await lane.judgeMutant(0, mutant, [TWICE]), {
				state: 'survived',
				tests: [TWICE]
			});
			assert.equal(fs.existsSync(process.env.SAMPLE_FLAKY), true);
		} finally {
			delete process.env.SAMPLE_FLAKY;
		}
		assert.equal((await lane.judgeMutant(0, mutant, [TWICE])).state, 'killed');
	})
);

test('a lane keeps only the accepted files and refuses to keep none', { skip }, () =>
	inModule(
		async ({ open }) => {
			await assert.rejects(open(), /the go lane selects no test/);
		},
		{ accepts: () => false }
	)
);

test('a file of no module, or built for no system, is refused', { skip }, () => {
	write(root, { 'loose/a.go': 'package a\n' });
	assert.throws(() => listGoMutants('loose/a.go', root), /loose\/a\.go belongs to no Go module/);
	assert.throws(
		() => listGoMutants('m/never.go', root),
		/m\/never\.go is built for none of \w+, \w+, \w+/
	);
	const listed = listGoMutants(`m/elsewhere_${OTHER}.go`, root);
	assert.ok(listed.length > 0);
	for (const mutant of listed)
		assert.deepEqual(
			[mutant.state, mutant.settled, mutant.capped],
			['not judged on this system', true, true],
			'its listed equivalents are not stale for all that'
		);
});

// Last: its module stays listed.
test('a test red without any mutant stops the lane', { skip }, () =>
	inModule(async ({ open }) => {
		write(root, {
			'red/go.mod': 'module red\n\ngo 1.22\n',
			'red/a.go': 'package red\n\nfunc Seven() int { return 7 }\n',
			'red/a_test.go':
				'package red\n\nimport "testing"\n\nfunc TestRed(t *testing.T) { t.Fatal(Seven()) }\n'
		});
		listGoMutants('red/a.go', root);
		await assert.rejects(open(), /red without any mutant: red\/a_test\.go#TestRed/);
	})
);
