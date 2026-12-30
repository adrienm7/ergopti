// tools/test/mutation/tools/test_runners/screen_reader_command.test.js

/**
 * ==============================================================================
 * MODULE: The Screen Reader Walk, Its Command
 * DESCRIPTION:
 * Which targets a run walks, what is asked twice, what it reports, and each way it
 * may not end green: a new problem, a deaf reader, too many targets not reached.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import test from 'node:test';
import { HEADING, MISSING, REPORT, hearing, page, reportOf, run } from './lib/heard_walks.js';
import { smallPage, walk } from './lib/walked_pages.js';
import { temporary } from './lib/wine_suite.js';

const STUDIO = ['studio/editor', 'studio/comparer', 'studio/optimiser', 'studio/try'];

test('a whole walk hears the Studio, then ends green with everything closed', async () => {
	const world = await run(['--reader=orca', `--report=${REPORT}`]);
	assert.equal(world.process.exitCode, undefined);
	assert.deepEqual(
		world.events,
		['reader started', 'launch', 'browser closed', 'static closed'],
		'the reader is up before the browser'
	);
	assert.deepEqual(world.launches, [['firefox', { headless: false, args: [] }]]);
	assert.equal(world.reader.asked.at(-1), 'stop');
	const [[, root, port], [, , ...rest]] = [world.served[0], [0, 0]];
	assert.deepEqual([port, rest], [0, []]);
	assert.ok(fs.existsSync(root));
	const visited = world.contexts.map((context) => context.page.went[0]);
	assert.deepEqual(
		visited.map((url) => new URL(url).pathname.split('/').at(-2)),
		['layout_editor', 'layout_analysis', 'layout_optimizer', 'layout_try']
	);
	assert.ok(
		visited.every(
			(url) =>
				url.startsWith('http://127.0.0.1:7001/') &&
				fs.existsSync(path.join(root, new URL(url).pathname))
		)
	);
	assert.deepEqual(
		world.contexts.map((context) => context.page.waited[0][0]),
		[
			'#le-board [data-code="KeyA"]',
			'#la-results[aria-busy="false"]',
			'.layout-optimizer h1',
			'main'
		]
	);
	assert.ok(world.contexts.every(({ closed }) => closed === 1));
	const told = reportOf(world);
	assert.deepEqual(Object.keys(told), STUDIO);
	assert.deepEqual(told[STUDIO[0]], {
		...{ seconds: 0, headings: 1, landmarks: 0, liveTexts: 0, liveSkipped: [] },
		problems: { headings: [], landmarks: [], controls: [], live: [] },
		heard: {
			headings: ['One, heading 1'],
			landmarks: [],
			controls: [],
			live: [],
			ends: { headings: 'no more headings' }
		}
	});
	assert.equal(
		world.console.out[0],
		'  studio/editor: 1 heading(s), 0 landmark(s), 0 live text(s), 0 live state(s) not run, 0 problem(s), 0 s'
	);
	assert.match(
		world.console.out.at(-1),
		/^screen-reader \(orca\): 4 target\(s\) walked, 0 known row\(s\), \d s\.$/
	);
});

test('each reader has its browser, and only the dry one hides it', async () => {
	const nvda = await run(['--reader=nvda', '--only=studio/try']);
	assert.deepEqual(nvda.launches, [
		['chromium', { headless: false, args: ['--force-renderer-accessibility'] }]
	]);
	const dry = await run(['--reader=dry', '--only=studio/try']);
	assert.equal(dry.launches[0][1].headless, true);
});

test('a problem both walks find is new and ends with 1', async () => {
	const world = await run(['--reader=orca', '--only=studio/try'], {
		reader: hearing({ heading: () => ['Two, heading 1'], tab: () => [] })
	});
	assert.equal(world.process.exitCode, 1);
	assert.equal(world.contexts.length, 2);
	assert.ok(world.console.out.includes(`  NEW: studio/try | ${MISSING}`));
	assert.deepEqual(world.console.err, ['screen-reader (orca): 1 new problem(s) in 1 target(s).']);
	assert.ok(!world.console.out.some((line) => line.includes('walked')));
});

test('a problem only one walk finds is dropped', async () => {
	let walks = 0;
	const reader = hearing();
	const { toContent, says } = reader;
	reader.toContent = async (on) => {
		walks += 1;
		await toContent(on);
	};
	const { heading } = says;
	says.heading = () => (walks <= 2 ? ['noise'] : heading());
	const world = await run(['--reader=orca', '--only=studio/try'], { reader });
	assert.deepEqual([world.process.exitCode, world.contexts.length], [undefined, 2]);
	assert.match(world.console.out[0], /0 problem\(s\)/);
});

test('a known problem is no new one, and is not asked twice', async () => {
	const baseline = { orca: [`studio/try | ${MISSING}`, 'studio/editor | headings | other part'] };
	const reader = () => hearing({ heading: () => ['noise'] });
	const world = await run(['--reader=orca', '--only=studio/try'], { reader: reader(), baseline });
	assert.deepEqual([world.process.exitCode, world.contexts.length], [undefined, 1]);
	assert.match(world.console.out.at(-1), /1 target\(s\) walked, 1 known row\(s\)/);
	assert.ok(
		!world.console.out.some((line) => line.includes('gone')),
		'a target not walked is not measured'
	);
	const other = await run(['--reader=nvda', '--only=studio/try'], { reader: reader(), baseline });
	assert.equal(other.process.exitCode, 1, 'the baseline of a reader is its own');
	const gone = await run(['--reader=orca', '--only=studio/try'], { baseline });
	assert.equal(gone.process.exitCode, undefined);
	assert.ok(
		gone.console.out.includes(`  gone (remove from baseline.json): studio/try | ${MISSING}`)
	);
});

test('a second walk that never reaches the page keeps the problem', async () => {
	let opened = 0;
	const pageOf = () => {
		opened += 1;
		if (opened > 1) throw new Error('the window was lost');
		return smallPage({ still: true, snapshot: HEADING });
	};
	const world = await run(['--reader=orca', '--only=studio/try'], {
		pageOf,
		reader: hearing({ heading: () => ['noise'] })
	});
	assert.deepEqual([world.process.exitCode, opened], [1, 4]);
});

test('a reader that says nothing at all is not reading', async () => {
	const silent = () => hearing({ heading: () => [] });
	const world = walk({ pageOf: page(), reader: silent() });
	await assert.rejects(world.main(['--reader=orca', '--only=studio/try']), {
		message: 'orca said nothing on studio/try: the reader is not reading'
	});
	assert.deepEqual(world.events.slice(2), ['browser closed', 'static closed']);
	assert.equal(world.reader.asked.at(-1), 'stop');
	const dry = await run(['--reader=dry', '--only=studio/try'], {
		pageOf: () => smallPage(),
		reader: silent()
	});
	assert.equal(dry.process.exitCode, undefined);
	let walks = 0;
	const late = hearing({ heading: () => (walks > 2 ? ['noise'] : []) });
	late.toContent = async () => (walks += 1);
	const again = await run(['--reader=orca', '--only=studio/try'], { reader: late });
	assert.equal(again.process.exitCode, 1, 'words of the second walk count');
});

/** A run whose windows of some targets never open. */
const losing = (lost, attempts = Infinity) => {
	const tries = new Map();
	return {
		tries,
		pageOf: () => {
			const own = smallPage({ still: true, snapshot: HEADING });
			const { goto } = own;
			own.goto = async (url, ...rest) => {
				const name = lost.find((one) => url.includes(one));
				const count = (tries.get(name) ?? 0) + 1;
				tries.set(name, count);
				if (name && count <= attempts) throw new Error(`lost ${name}`);
				return goto(url, ...rest);
			};
			return own;
		}
	};
};
const windows = (count) =>
	Array.from({ length: count }, (_, at) => ({
		id: `w${at}`,
		ready: 'x',
		size: { width: 1, height: 1 },
		bridge: 'b'
	}));

test('a page is tried three times, then said to be unreached', async () => {
	const once = losing(['layout_try'], 2);
	const reached = await run(['--reader=orca'], once);
	assert.equal(reached.process.exitCode, undefined);
	assert.deepEqual(
		reached.console.out.filter((line) => line.includes('attempt')),
		[1, 2].map((at) => `  studio/try: attempt ${at} failed: lost layout_try`)
	);
	const never = losing(['layout_try']);
	const world = await run(['--reader=orca', `--report=${REPORT}`], {
		...never,
		windows: windows(1)
	});
	assert.equal(never.tries.get('layout_try'), 3);
	assert.equal(world.process.exitCode, undefined, 'one target of five is the timing of the reader');
	assert.ok(world.console.out.includes('  not reached: studio/try: lost layout_try'));
	assert.deepEqual(reportOf(world)['studio/try'], { unreached: 'lost layout_try' });
	assert.ok(world.contexts.every(({ closed }) => closed <= 1));
});

test('more than a fifth of the targets not reached fails the run', async () => {
	const world = walk({
		...losing(['layout_try', 'layout_editor']),
		reader: hearing(),
		windows: windows(5)
	});
	await assert.rejects(world.main(['--reader=orca']), {
		message: 'orca could not reach 2 of 9 targets: the reader is not working'
	});
	const some = await run(['--reader=orca'], {
		...losing(['layout_try', 'layout_editor']),
		windows: windows(6)
	});
	assert.equal(some.process.exitCode, undefined);
});

test('a site is served and each of its routes walked', async (t) => {
	const site = temporary(t);
	const world = await run(['--reader=orca', `--site=${site}`, '--only=site/,site/fr/'], {
		routes: ['/', '/fr/', '/en/']
	});
	assert.deepEqual(
		world.contexts.map((context) => context.page.went[0]),
		['http://127.0.0.1:7002/', 'http://127.0.0.1:7002/fr/']
	);
	assert.ok(world.contexts.every((context) => context.page.waited[0][0] === 'main'));
	assert.deepEqual(world.served.slice(1), [
		['site', 0, '127.0.0.1'],
		['request', site, '', 'a request', 'a response', []]
	]);
	assert.deepEqual(world.events.slice(-3), ['browser closed', 'static closed', 'site closed']);
});

test('the parts of a walk share its targets', async () => {
	const one = await run(['--reader=orca', '--part=2/2']);
	assert.deepEqual(
		one.console.out.slice(0, 2).map((line) => line.split(':')[0].trim()),
		['studio/comparer', 'studio/try']
	);
});

test('the driver of Windows is heard by NVDA alone', async () => {
	const { EventEmitter } = await import('node:events');
	const spawn = () => {
		const child = Object.assign(new EventEmitter(), { stderr: new EventEmitter() });
		setImmediate(() => child.emit('exit', 0));
		return child;
	};
	const only = '--only=native/windows-preview-live-region';
	const world = await run(['--reader=nvda', '--ahk=ahk.exe', only], {
		spawn,
		reader: hearing({ live: () => [] })
	});
	assert.equal(world.process.exitCode, 1);
	assert.equal(world.console.out[0], '  native/windows-preview-live-region: 1 problem(s)');
	assert.ok(
		world.console.out[1].startsWith(
			'  NEW: native/windows-preview-live-region | live | live region not said'
		)
	);
	await assert.rejects(walk().main(['--reader=orca', '--ahk=x']), {
		message: '--ahk drives the Windows probe, read by NVDA'
	});
	await assert.rejects(walk().main(['--reader=nvda', only]), { message: 'No target selected' });
});

test('a browser that cannot start stops the reader', async () => {
	const world = walk({ browserError: new Error('no display'), reader: hearing() });
	await assert.rejects(world.main(['--reader=orca']), /no display/);
	assert.deepEqual(world.reader.asked, ['start', 'stop']);
});

test('a baseline is written from a whole walk only', async () => {
	const world = await run(['--reader=orca', '--update-baseline'], {
		reader: hearing({ heading: () => ['noise'] }),
		baseline: { nvda: ['kept'] }
	});
	assert.equal(world.process.exitCode, undefined);
	assert.deepEqual(world.baseline(), {
		nvda: ['kept'],
		orca: STUDIO.map((id) => `${id} | ${MISSING}`).sort()
	});
	assert.equal([...world.written.values()][0], `${JSON.stringify(world.baseline(), null, '\t')}\n`);
	assert.match(
		world.console.out.at(-1),
		/^screen-reader \(orca\): baseline written, 4 row\(s\), \d s\.$/
	);
	for (const part of ['--only=studio/try', '--part=1/2'])
		await assert.rejects(
			walk({ pageOf: page(), reader: hearing() }).main([
				'--reader=orca',
				'--update-baseline',
				part
			]),
			{ message: 'A partial walk cannot set the baseline' }
		);
	const first = await run(['--reader=orca', '--update-baseline'], { baseline: null });
	assert.deepEqual(first.baseline(), { orca: [] });
});

test('a baseline is seeded from the reports of a run, without a walk', async (t) => {
	const folder = temporary(t);
	const put = (name, content) => {
		fs.writeFileSync(path.join(folder, name), JSON.stringify(content));
		return path.join(folder, name);
	};
	const one = put('one', { a: { problems: { live: ['x'] } } });
	const two = put('two', { b: { unreached: 'lost' }, c: { problems: { live: [] } } });
	const world = await run(['--reader=orca', `--baseline-from=${one},${two}`], {
		baseline: { orca: ['a | live | old', 'b | live | kept'], nvda: ['n'] }
	});
	assert.deepEqual(world.baseline(), { orca: ['a | live | x', 'b | live | kept'], nvda: ['n'] });
	assert.deepEqual(
		[world.events, world.console.out],
		[[], ['screen-reader (orca): baseline seeded with 2 row(s).']]
	);
	assert.equal([...world.written.values()][0], `${JSON.stringify(world.baseline(), null, '\t')}\n`);
	const none = await run(['--reader=voiceover', `--baseline-from=${one}`]);
	assert.deepEqual(none.baseline(), { voiceover: ['a | live | x'] });
});

test('an argument nobody knows is refused', async () => {
	for (const bad of ['--other=1', '--reader', 'x--reader=dry', '--update-baseline2'])
		await assert.rejects(walk().main(['--reader=dry', bad]), {
			message: `Unknown argument ${bad}`
		});
	await assert.rejects(walk().main([]), {
		message: '--reader=nvda|voiceover|orca|dry is required'
	});
});
