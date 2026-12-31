// tools/test/mutation/tools/test_runners/merge_check_scans_judgment.test.js

/**
 * ==============================================================================
 * MODULE: Which Merged Entries Are Observed Again
 * DESCRIPTION:
 * The closing step of the scan record's merge gives an entry its source back only
 * when its check cannot read a place it never saw: a check started for too few files
 * is a red nobody sees.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import test from 'node:test';
import repoPaths from '../../../../lib/repo-paths.cjs';
import { fakeProcess, load, tool } from '../lib/load-source.js';

const { settle, isWaiting } = load(tool('dev', 'coordinator', 'merge-check-scans.cjs'), {
	fakes: {
		child_process: {},
		fs: {},
		'../../test/lib/check-scans.cjs': {
			RECORD: '/record',
			isRecorded: () => true,
			Coverage: class {
				held = [];
				add(scan) {
					this.held.push(scan);
				}
				ownersOf(place) {
					return this.held.includes(place) ? [place] : null;
				}
			}
		},
		'../../test/lib/module-reads.cjs': { unrecorded: () => [] },
		'../../test/record-check-scans.cjs': { mayReadAdded: () => false, fromPlace: (one) => one }
	}
}).exports;

/** Whether the check that reads `scans` is observed again after `unseen` came in. */
const isRedone = (scans, seen, unseen) => {
	const record = {
		description: 'd',
		known: [...seen, ...unseen],
		checks: { one: { source: null, scans, was: 'hash', unseen } }
	};
	const { checks } = settle(record, [{ id: 'one' }], {}, () => []);
	return checks.one.source === null;
};

test('a check that reads half of all places, or half of a kind, reads the new one', () => {
	const seen = ['a.js', 'b.js', 'c.py', 'd.py'];
	assert.equal(isRedone(['a.js', 'c.py'], seen, ['new.md']), true, 'half of all places');
	assert.equal(isRedone(['a.js'], seen, ['new.md']), false, 'less than half');
	assert.equal(isRedone(['a.js'], seen, ['new.js']), true, 'half of its kind');
	assert.equal(isRedone(['a.js'], seen, ['new.py']), false, 'none of the other kind');
	assert.equal(isRedone(['a.js'], [...seen, 'e.js'], ['new.js']), false);
	assert.equal(isRedone([], [], ['new.js']), false, 'no place, nothing it looks at');
});

test('a check that already covers the new places is not observed again', () => {
	assert.equal(isRedone(['a.js', 'new.md'], ['a.js'], ['new.md']), false);
	assert.equal(isRedone(['a.js'], ['a.js'], []), false);
});

test('a record waits as long as it names its common version or one entry does', () => {
	const entry = (more) => ({ checks: { a: {}, b: more } });
	assert.equal(isWaiting({ ...entry({}), left: 'blob' }), true);
	assert.equal(isWaiting(entry({ was: '0' })), true);
	assert.equal(isWaiting(entry({})), false);
	assert.equal(isWaiting({ checks: {} }), false);
});

const RECORD = repoPaths.rel('tools', 'data', 'check-scans.json');

/** Runs the command; `answers` says what each Git verb prints. */
function command(answers, record) {
	const calls = [];
	const recorded = [];
	const process_ = fakeProcess({ argv: ['node', 'merge'] });
	const child_process = {
		spawnSync(program, args, options) {
			if (program !== 'git') {
				recorded.push(options);
				return { status: 0 };
			}
			calls.push(args);
			return { status: 0, stdout: answers[args[0]] ?? '', stderr: '' };
		}
	};
	const run = () =>
		load(tool('dev', 'coordinator', 'merge-check-scans.cjs'), {
			main: true,
			process: process_,
			fakes: {
				child_process,
				fs: { writeFileSync() {} },
				'../../lib/host/cli-option.cjs': { cliOption: () => undefined },
				'../../test/lib/change-features.cjs': { loadInventory: () => ({ checks: [] }) },
				'../../test/lib/check-scans.cjs': {
					RECORD: repoPaths.abs('tools', 'data', 'check-scans.json'),
					readRecord: () => record
				},
				'../../test/lib/module-reads.cjs': {
					createAddedModules: () => [],
					addedBeside: () => new Map()
				},
				'../../test/record-check-scans.cjs': { recordText: () => '{\n}' }
			}
		});
	return { run, calls, recorded };
}

test('Git is asked for the conflict of the record alone, then for each version', () => {
	const version = JSON.stringify({ description: 'd', known: [], checks: {} });
	const stage = (number) => `100644 b${number} ${number}\t${RECORD}`;
	const three = command({ 'ls-files': [1, 2, 3].map(stage).join('\n'), 'cat-file': version });
	three.run();
	assert.deepEqual(three.calls, [
		['ls-files', '-u', '--', RECORD],
		...[1, 2, 3].map((number) => ['cat-file', 'blob', `b${number}`])
	]);
	const one = command({ 'ls-files': stage(2) });
	assert.throws(one.run, { message: /was added or deleted on one side/ });
});

test('the commit both sides left is asked of the history of the record', () => {
	const record = { description: 'd', known: [], checks: {} };
	const { run, calls, recorded } = command({ log: 'new\nold\n' }, { ...record, left: 'blob' });
	run();
	assert.deepEqual(calls.at(-1), [
		...['log', '--format=%H', '--find-object=blob', 'HEAD', '--'],
		RECORD
	]);
	assert.equal(recorded[0].stdio, 'inherit', 'what the recorder says is seen');
	const nameless = command({ log: 'any\n' }, { ...record, checks: { a: { was: '0' } } });
	assert.throws(nameless.run, /the commit the two sides left is unknown/);
	assert.ok(!nameless.calls.some(([verb]) => verb === 'log'), 'no version, nothing to look for');
});
