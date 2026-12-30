// tools/test/mutation/tools/test_runners/screen_reader_endings.test.js

/**
 * ==============================================================================
 * MODULE: How A Screen Reader Walk Ends
 * DESCRIPTION:
 * When a page is over for the reader, what a run leaves behind when it stops early,
 * and the numbers and the status it ends with.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import test from 'node:test';
import {
	CALIBRATION,
	HEADING,
	MISSING,
	REPORT,
	hearing,
	page,
	reportOf,
	run
} from './lib/heard_walks.js';
import { smallPage, walk } from './lib/walked_pages.js';

test('a page is over when the reader says so, repeats itself or is twice silent', async () => {
	const { ended, walkMoves } = walk();
	assert.equal(ended(['no more', 'headings'], null), true);
	assert.equal(ended(['nomore', 'headings'], null), false);
	const over = async (...said) => walkMoves(async () => said.shift() ?? ['past the end'], 9);
	assert.deepEqual(await over(['a'], ['b'], ['c'], ['b'], ['b']), {
		phrases: ['a', 'b', 'c', 'b'],
		spoken: 5,
		end: 'b'
	});
	assert.deepEqual(await over([], ['a'], [], ['b'], [], []), {
		phrases: ['a', 'b'],
		spoken: 2,
		end: 'silence'
	});
});

test('a target a report says nothing of leaves the baseline', () => {
	const { baselineFromReport } = walk();
	assert.deepEqual(
		baselineFromReport({ a: {}, b: { unreached: 'x' } }, ['a | live | x', 'b | live | y']),
		['b | live | y']
	);
});

test('the texts said in several phrases are one announcement', async () => {
	const reader = hearing({ live: () => ['before', 'Autocorrection', 'ça', 'va'] });
	const { EventEmitter } = await import('node:events');
	const world = walk({
		reader,
		spawn() {
			const child = Object.assign(new EventEmitter(), { stderr: new EventEmitter() });
			setImmediate(() => child.emit('exit', 0));
			return child;
		}
	});
	assert.deepEqual(await world.nativeLiveRegion(reader, 'ahk.exe'), []);
	const split = hearing({
		live: () => CALIBRATION.flatMap((text) => ['before', ...text.split(' ')])
	});
	const calibrated = walk({ reader: split, pageOf: page() });
	const answer = await calibrated.liveCalibration(split, calibrated.browser, 'http://o');
	assert.equal(answer.measurable, true);
});

test('the calibration page is a whole page with both regions', async () => {
	const world = walk({ reader: hearing(), pageOf: page() });
	await world.liveCalibration(world.reader, world.browser, 'http://o');
	let given;
	world.contexts[0].routed[0][1]({ fulfill: (value) => (given = value) });
	assert.equal(
		given.body,
		'<!doctype html><html lang="en"><head><title>Live calibration</title></head><body><main>' +
			'<h1>Live calibration</h1><p id="polite" role="status"></p><p id="alert" role="alert"></p>' +
			'</main></body></html>'
	);
});

test('a site is walked when one is given, and one that cannot be served is an error', async () => {
	const routes = ['/'];
	const without = await run(['--reader=orca'], { routes });
	assert.equal(without.contexts.length, 4);
	const refused = walk({ routes, siteError: new Error('EADDRINUSE'), reader: hearing() });
	await assert.rejects(refused.main(['--reader=orca', '--site=/s']), /EADDRINUSE/);
});

/** A walk of two pages whose second one never answers as `second` says. */
const twoPages = (second) => {
	let opened = 0;
	return () => {
		opened += 1;
		const own = smallPage({ still: true, snapshot: HEADING });
		if (opened > 1) second(own, opened);
		return own;
	};
};

test('a run that stops leaves the report of what it walked', async () => {
	const ONLY = '--only=studio/editor,studio/comparer';
	const stopped = async (options, args = []) => {
		const world = walk({ reader: hearing(), ...options });
		await assert.rejects(world.main(['--reader=orca', ONLY, `--report=${REPORT}`, ...args]));
		return Object.keys(reportOf(world));
	};
	let tops = 0;
	const reader = hearing({ heading: () => (tops === 1 ? ['One, heading 1'] : []) });
	reader.toContent = async () => (tops += 1);
	assert.deepEqual(await stopped({ reader, pageOf: page() }), ['studio/editor']);
	const lost = (own) => {
		own.goto = async () => {
			throw new Error('lost');
		};
	};
	const all = walk({ reader: hearing(), pageOf: twoPages(lost) });
	await assert.rejects(all.main(['--reader=orca', ONLY, `--report=${REPORT}`]), /not working/);
	assert.deepEqual(reportOf(all)['studio/comparer'], { unreached: 'lost' });
});

test('a page never reached is in the report before the next one stops the run', async () => {
	let tops = 0;
	const reader = hearing({ heading: () => [] });
	reader.toContent = async () => {
		tops += 1;
		if (tops <= 3) throw new Error('lost');
	};
	const world = walk({ reader, pageOf: page() });
	await assert.rejects(
		world.main(['--reader=orca', `--report=${REPORT}`]),
		/said nothing on studio\/comparer/
	);
	assert.deepEqual(reportOf(world), { 'studio/editor': { unreached: 'lost' } });
});

test('a report is written whole and readable, or not at all', async () => {
	const none = await run(['--reader=orca', '--only=studio/try']);
	assert.equal(none.written.size, 0);
	const world = await run(['--reader=orca', '--only=studio/try', `--report=${REPORT}`]);
	assert.equal(world.written.get(REPORT), `${JSON.stringify(reportOf(world), null, '\t')}\n`);
	const { EventEmitter } = await import('node:events');
	const native = await run(
		['--reader=nvda', '--ahk=a', '--only=native/windows-preview-live-region', `--report=${REPORT}`],
		{
			reader: hearing({ live: () => ['Autocorrection, ça va'] }),
			spawn() {
				const child = Object.assign(new EventEmitter(), { stderr: new EventEmitter() });
				setImmediate(() => child.emit('exit', 0));
				return child;
			}
		}
	);
	assert.deepEqual(reportOf(native), {
		'native/windows-preview-live-region': { problems: { live: [] } }
	});
});

test('the seconds and the problems of a target are counted', async () => {
	let time = 0;
	const world = await run(['--reader=orca', '--only=studio/try', `--report=${REPORT}`], {
		now: () => (time += 1_000_000),
		reader: hearing({ heading: () => ['noise'] }),
		baseline: { orca: [`studio/try | ${MISSING}`] }
	});
	assert.equal(reportOf(world)['studio/try'].seconds, 1000);
	assert.match(world.console.out[0], / 1 problem\(s\), 1000 s$/);
	assert.match(world.console.out.at(-1), /1 known row\(s\), 3000 s\.$/);
});

test('a live state is heard from the top of its own window', async () => {
	const windows = [
		{
			id: 'w',
			ready: 'x',
			size: { width: 1, height: 1 },
			states: [{ name: 'a', enter: async () => {} }]
		}
	];
	const reader = hearing();
	const { toContent } = reader;
	let tops = 0;
	reader.toContent = async (on) => {
		tops += 1;
		await toContent(on);
	};
	const pageOf = (fails) => (context, count) => {
		if (fails && count === 3) throw new Error('no window');
		const own = smallPage({ still: true, snapshot: HEADING });
		let asked = 0;
		own.evaluate = async () => (asked++ % 2 ? { texts: [], appeared: [] } : undefined);
		return own;
	};
	const args = ['--reader=orca', '--only=window/w', `--report=${REPORT}`];
	await run(args, { reader, windows, pageOf: pageOf(false) });
	assert.equal(tops, 4, 'headings, Tab stops, the calibration, the state');
	const lost = await run(args, { windows, pageOf: pageOf(true) });
	assert.deepEqual(reportOf(lost)['window/w'].liveSkipped, ['a: no window']);
});

test('the script walks what its command line asks, and fails with it', async () => {
	const turns = async () => {
		for (let count = 0; count < 5; count++) await new Promise((resolve) => setImmediate(resolve));
	};
	const argv = ['node', 'run.cjs', '--other', '--reader=dry'];
	const read = walk({ process: { argv } });
	await turns();
	assert.deepEqual(read.console.err, [], 'reading it runs nothing');
	await assert.rejects(read.main(), { message: 'Unknown argument --other' });
	const codes = [];
	const failed = walk({ main: true, process: { argv, exit: (code) => codes.push(code) } });
	await turns();
	assert.deepEqual(codes, [1]);
	assert.match(failed.console.err[0], /Unknown argument --other/);
});
