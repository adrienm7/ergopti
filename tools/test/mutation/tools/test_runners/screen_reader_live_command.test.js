// tools/test/mutation/tools/test_runners/screen_reader_live_command.test.js

/**
 * ==============================================================================
 * MODULE: The Live Regions Of A Whole Walk
 * DESCRIPTION:
 * When the live states of a window are heard, asked twice or said not to have
 * run, and how the calibration page decides whether a reader can be measured.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import test from 'node:test';
import { CALIBRATION, HEADING, REPORT, hearing, page, reportOf, run } from './lib/heard_walks.js';
import { smallDocument, smallPage, walk } from './lib/walked_pages.js';

/** A window with live states, each playing its own steps. */
const stateful = (...states) => [{ id: 'w', ready: 'x', size: { width: 1, height: 1 }, states }];
/** A page whose live state changes nothing but answers these texts. */
function livePage(texts) {
	return () => {
		const own = smallPage({ still: true, snapshot: HEADING });
		let asked = 0;
		// The walk evaluates twice per state: it starts the watch, then reads it.
		own.evaluate = async () => (asked++ % 2 === 1 ? { texts, appeared: [] } : undefined);
		return own;
	};
}

test('the live states of a window are heard in windows of their own', async () => {
	const entered = [];
	const state = (name) => ({ name, enter: async (on) => entered.push([name, on]) });
	const world = await run(['--reader=orca', '--only=window/w', `--report=${REPORT}`], {
		pageOf: livePage(['The polite calibration region']),
		windows: stateful(state('a'), state('b'))
	});
	assert.equal(world.process.exitCode, undefined);
	assert.deepEqual(
		entered.map(([name]) => name),
		['a', 'b']
	);
	assert.notEqual(entered[0][1], entered[1][1]);
	const told = reportOf(world);
	assert.deepEqual(told['calibration/live'], { measurable: true, said: CALIBRATION });
	assert.equal(told['window/w'].liveTexts, 2);
	assert.deepEqual(
		told['window/w'].heard.live,
		['a', 'b'].map((name) => `${name} ← ${CALIBRATION.join(' | ')}`)
	);
	assert.equal(world.contexts.length, 4, 'the page, the calibration and one per state');
	assert.ok(world.contexts.every(({ closed }) => closed === 1));
});

test('a live text the reader does not say is a problem of its state', async () => {
	const options = {
		pageOf: livePage(['unsaid']),
		windows: stateful({ name: 'saved', enter: async () => {} })
	};
	const row = 'window/w | live | saved: live region not said: « unsaid »';
	const world = await run(['--reader=orca', '--only=window/w'], options);
	assert.equal(world.process.exitCode, 1);
	assert.ok(world.console.out.includes(`  NEW: ${row}`));
	assert.equal(world.contexts.length, 4, 'a new one is asked twice');
	const known = await run(['--reader=orca', '--only=window/w'], {
		...options,
		baseline: { orca: [row] }
	});
	assert.deepEqual([known.process.exitCode, known.contexts.length], [undefined, 3]);
});

test('a state whose steps fail is said not to have run', async () => {
	const enter = async () => {
		throw new Error('no such button\nat x');
	};
	const world = await run(['--reader=orca', '--only=window/w', `--report=${REPORT}`], {
		pageOf: livePage([]),
		windows: stateful({ name: 'a', enter })
	});
	assert.equal(world.process.exitCode, undefined);
	assert.deepEqual(reportOf(world)['window/w'].liveSkipped, ['a: no such button']);
	assert.match(world.console.out[0], /1 live state\(s\) not run/);
});

test('a reader known to miss live regions has none measured, and it is said once', async () => {
	const reader = Object.assign(hearing({ live: () => [] }), { liveUnheard: true });
	const entered = [];
	const two = ['w', 'v'].map((id) => ({
		...stateful({ name: 'a', enter: async () => entered.push(id) })[0],
		id
	}));
	const world = await run(
		['--reader=voiceover', '--only=window/w,window/v', `--report=${REPORT}`],
		{ reader, pageOf: page(), windows: two }
	);
	assert.deepEqual(entered, []);
	assert.deepEqual(reportOf(world)['window/w'].liveSkipped, [
		'a: not measured, the transcript holds no live-region announcement'
	]);
	assert.equal(
		world.console.out.filter(
			(line) =>
				line ===
				'  voiceover: its transcript held no live-region announcement on the calibration page; live states not measured'
		).length,
		1
	);
	assert.equal(
		world.contexts.length,
		2 + 3,
		'the calibration is tried three times, for both windows'
	);
});

test('the calibration page fills both regions, on the origin of the walk', async () => {
	const world = await run(['--reader=orca', '--only=window/w'], {
		pageOf: livePage([]),
		windows: stateful()
	});
	const [, calibration] = world.contexts;
	const [[url, answer]] = calibration.routed;
	assert.equal(url, 'http://127.0.0.1:7001/__screen-reader-live-calibration__.html');
	assert.deepEqual(calibration.page.went, [url]);
	assert.deepEqual(calibration.options, {
		viewport: { width: 1280, height: 900 },
		reducedMotion: 'reduce'
	});
	let given;
	answer({ fulfill: (value) => (given = value) });
	assert.equal(given.contentType, 'text/html');
	assert.match(given.body, /<p id="polite" role="status"><\/p><p id="alert" role="alert"><\/p>/);
});

test('the calibration hears what it wrote in the page', async () => {
	const dom = smallDocument();
	const regions = ['polite', 'alert'].map((id) => dom.region(id));
	const reader = hearing({ live: () => regions.map(({ textContent }) => textContent) });
	const world = walk({ reader, dom, pageOf: () => smallPage({ dom }) });
	const answer = await world.liveCalibration(reader, world.browser, 'http://o');
	assert.deepEqual(answer, { measurable: true, said: CALIBRATION });
	assert.deepEqual([world.contexts.length, world.contexts[0].closed], [1, 1]);
});

test('a calibration whose window is lost is tried again, three times at most', async () => {
	const lost = (times) => {
		let count = 0;
		const reader = hearing();
		reader.toContent = async () => {
			if (++count <= times) throw new Error(`lost ${count}`);
		};
		const world = walk({ reader, pageOf: page() });
		return { world, answer: world.liveCalibration(reader, world.browser, 'http://o') };
	};
	const late = lost(2);
	assert.equal((await late.answer).measurable, true);
	assert.deepEqual(
		late.world.console.out,
		[1, 2].map((at) => `  live calibration: attempt ${at} failed: lost ${at}`)
	);
	assert.ok(late.world.contexts.every(({ closed }) => closed === 1));
	const never = lost(3);
	await assert.rejects(never.answer, { message: 'lost 3' });
	assert.equal(never.world.contexts.length, 3);
});
