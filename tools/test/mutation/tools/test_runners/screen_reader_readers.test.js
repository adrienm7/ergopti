// tools/test/mutation/tools/test_runners/screen_reader_readers.test.js

/**
 * ==============================================================================
 * MODULE: The Adapters Of The Screen Readers
 * DESCRIPTION:
 * How each reader is started, brought to the page and asked, and that a page it
 * never reached is an error, not a page without a problem.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import test from 'node:test';
import { TOP, playedReaders, readPage } from './lib/played_guidepup.js';

const QUIET = { capture: false };
const HOME = '{"keyCode":["key.Home"],"modifiers":["with.Control"]}';
const SWITCH = '{"keyCode":["key.Escape"],"modifiers":["with.Alt"]}';
const TITLE_OF = { nvda: 'nvda.reportTitle', orca: 'orca.WhereAmIPresenter.PresentTitle' };
const TOP_OF = { nvda: HOME, orca: 'orca.CaretNavigator.StartOfFile' };

/** What a reader in front of the page says, unless the test answers first. */
const inFront =
	(name, first = () => undefined) =>
	(command) => {
		const own = first(command);
		if (own !== undefined) return own;
		if (command === TITLE_OF[name]) return 'My page - Browser';
		if (command === TOP_OF[name]) return TOP;
		return undefined;
	};

test('each reader has its browser', () => {
	const { openReader } = playedReaders(() => {});
	assert.deepEqual(
		[openReader('nvda').browser, openReader('dry').browser, openReader('voiceover').browser],
		['chromium', 'chromium', 'chromium']
	);
	const orca = playedReaders(() => {}).openReader('orca');
	assert.equal(orca.browser, 'firefox');
	assert.deepEqual(
		[orca.reader.name, orca.reader.landmarks, orca.reader.liveUnheard],
		['orca', true, false]
	);
	const { reader } = playedReaders(() => {}).openReader('voiceover');
	assert.deepEqual([reader.name, reader.landmarks, reader.liveUnheard], ['voiceover', false, true]);
	assert.throws(() => openReader('jaws'), { message: 'Unknown screen reader: jaws' });
});

test('a reader is started again twice, then given up', async () => {
	let left = 2;
	const starts = () => {
		if (left-- > 0) throw new Error('no service');
	};
	const slow = playedReaders(() => {}, { starts });
	await slow.openReader('nvda').reader.start();
	assert.deepEqual(slow.asked, Array(3).fill(['start', { capture: 'initial' }]));
	assert.deepEqual(
		slow.console.out,
		[1, 2].map((at) => `  nvda did not start (attempt ${at}): no service`)
	);
	left = 3;
	const never = playedReaders(() => {}, { starts });
	await assert.rejects(never.openReader('nvda').reader.start(), /no service/);
	assert.equal(never.asked.length, 3);
});

test('NVDA is brought to the page, then asked in browse mode', async () => {
	const world = playedReaders(
		inFront(
			'nvda',
			(name) =>
				({
					nextHeading: ['One', 'heading level 1'],
					nextLandmark: 'main landmark',
					'press Tab': 'Save button'
				})[name]
		)
	);
	const { reader } = world.openReader('nvda');
	await reader.start();
	const page = readPage();
	await reader.toContent(page);
	assert.deepEqual(world.commands(), [
		'start',
		'nvda.exitFocusMode',
		'nvda.reportTitle',
		'nvda.exitFocusMode',
		HOME
	]);
	assert.deepEqual(page.did, [
		'front',
		'focus body',
		'click body {"position":{"x":1,"y":1}}',
		'blur body',
		`mark ${TOP}`,
		'leave'
	]);
	assert.ok(
		world.asked.slice(1).every(([, options]) => JSON.stringify(options) === JSON.stringify(QUIET))
	);
	assert.deepEqual(await reader.nextHeading(), ['One', 'heading level 1']);
	assert.deepEqual(await reader.nextLandmark(), ['main landmark']);
	assert.deepEqual(await reader.tab(), ['Save button']);
	assert.deepEqual(
		world.asked.slice(-3).map(([, options]) => options),
		[QUIET, QUIET, QUIET]
	);
	await reader.stop();
	assert.equal(world.commands().at(-1), 'stop');
});

test('NVDA on another window switches to the browser, ten times at most', async () => {
	let windows = ['Desktop', 'Other', 'Google Chrome for Testing'];
	const world = playedReaders(
		inFront('nvda', (name) => (name === TITLE_OF.nvda ? (windows.shift() ?? 'Lost') : undefined))
	);
	const { reader } = world.openReader('nvda');
	await reader.toContent(readPage());
	assert.equal(world.commands().filter((name) => name === SWITCH).length, 2);
	windows = [];
	const count = world.asked.length;
	await assert.rejects(reader.toContent(readPage()), {
		message: 'NVDA could not reach the browser window « my page »: lost'
	});
	assert.equal(world.asked.slice(count).filter(([name]) => name === SWITCH).length, 10);
	await assert.rejects(
		reader.toContent(readPage({ title: '' })),
		/could not reach the browser window «  »/,
		'a page without a title matches no window'
	);
});

test('a top that is not read is asked for again, then the page is not reached', async () => {
	let silent = 2;
	const says = inFront('nvda', (name) =>
		name === HOME && silent-- > 0 ? 'something else' : undefined
	);
	const world = playedReaders(says);
	const { reader } = world.openReader('nvda');
	await reader.toContent(readPage());
	assert.equal(world.commands().filter((name) => name === HOME).length, 3);
	silent = Infinity;
	const count = world.asked.length;
	await assert.rejects(reader.toContent(readPage()), {
		message: 'NVDA never read the top of the page: something else'
	});
	assert.equal(world.asked.slice(count).filter(([name]) => name === HOME).length, 10);
});

test('a field that takes the focus back is left again, ten times at most', async () => {
	const world = playedReaders(inFront('nvda'));
	const { reader } = world.openReader('nvda');
	const page = readPage({ focus: ['INPUT', 'SELECT'] });
	await reader.toContent(page);
	assert.equal(page.did.filter((one) => one === 'leave').length, 3);
	const stuck = readPage({ focus: Array(20).fill('INPUT') });
	await assert.rejects(reader.toContent(stuck), {
		message: 'NVDA: a field of the page kept the focus before the walk: INPUT'
	});
	assert.equal(stuck.did.filter((one) => one === 'leave').length, 10);
});

test('Orca is given its window, then its page', async () => {
	const world = playedReaders(inFront('orca'), { x: () => '5\n12\n' });
	const { reader } = world.openReader('orca');
	await reader.start();
	const page = readPage({ title: 'My page (1)?' });
	await assert.rejects(
		reader.toContent(page),
		/Orca could not reach the browser window « my page 1 \? »: my page browser/
	);
	assert.deepEqual(world.windows.slice(0, 4), [
		['xdotool', 'search', '--onlyvisible', '--name', 'My page \\(1\\)\\?', 'utf8'],
		['xdotool', 'windowraise', '12'],
		['xdotool', 'windowfocus', '--sync', '12'],
		['xdotool', 'mousemove', '--window', '12', '20', '20']
	]);
	assert.equal(world.windows.length, 4 * 11);
	const good = readPage();
	const count = world.asked.length;
	await reader.toContent(good);
	assert.deepEqual(world.commands().slice(count), [TITLE_OF.orca, TOP_OF.orca]);
	assert.deepEqual(good.did, [
		'front',
		'focus body',
		'click body {"position":{"x":1,"y":1}}',
		'blur body',
		`mark ${TOP}`,
		'leave'
	]);
	assert.ok(world.asked.slice(count).every(([, options]) => options.capture === false));
});

test('Orca waits for a window that is not there yet', async () => {
	let looks = 0;
	const none = playedReaders(inFront('orca'), {
		x() {
			looks += 1;
			if (looks === 1) throw new Error('exit 1');
			return '\n';
		}
	});
	const { reader } = none.openReader('orca');
	await reader.toContent(readPage());
	await reader.toContent(readPage());
	assert.deepEqual(
		none.windows.map(([, verb]) => verb),
		['search', 'search'],
		'no window, nothing to raise'
	);
	await assert.rejects(reader.toContent(readPage({ title: '' })), {
		message: 'A page without a title cannot be found among the X windows'
	});
});

test('Orca that does not read the top reaches the window again, three times', async () => {
	let silent = 10;
	const world = playedReaders(
		inFront('orca', (name) => (name === TOP_OF.orca && silent-- > 0 ? 'x' : undefined))
	);
	const { reader } = world.openReader('orca');
	await reader.toContent(readPage());
	assert.deepEqual(world.console.out, [
		'  Orca did not read the top (attempt 1): reaching the window again'
	]);
	silent = Infinity;
	await assert.rejects(reader.toContent(readPage()), {
		message: 'Orca never read the top of the page: x'
	});
	assert.equal(world.console.out.length, 3);
	const lost = playedReaders(() => 'elsewhere');
	await assert.rejects(lost.openReader('orca').reader.toContent(readPage()), /could not reach/);
	assert.deepEqual(lost.console.out, [], 'another failure is not tried again');
});

test('Orca is put back in browse mode, or the page is not walked', async () => {
	let modes = [true, false, false];
	const world = playedReaders(inFront('orca'), { inFocusMode: () => modes.shift() ?? false });
	const { reader } = world.openReader('orca');
	const toggles = () =>
		world.commands().filter((name) => name === 'orca.DocumentPresenter.TogglePresentationMode')
			.length;
	world.say('speech', 'hello');
	await reader.toContent(readPage());
	assert.equal(toggles(), 1);
	modes = Array(20).fill(true);
	await assert.rejects(reader.toContent(readPage()), { message: 'Orca stayed in focus mode' });
	assert.equal(toggles(), 1 + 2);
});

test('Orca is asked where it is when a heading came without its role', async () => {
	let said = ['The comma'];
	const world = playedReaders(
		(name) =>
			({ nextHeading: said, 'orca.WhereAmIPresenter.WhereAmIBasic': 'heading level 2' })[name]
	);
	const { reader } = world.openReader('orca');
	assert.deepEqual(await reader.nextHeading(), ['The comma', 'heading level 2']);
	said = ['One', 'Heading level 1'];
	assert.deepEqual(await reader.nextHeading(), said);
	assert.equal(world.commands().filter((name) => name.includes('WhereAmIBasic')).length, 1);
	assert.deepEqual(world.asked.at(-2)[1], QUIET);
});

test('what is said during an action is heard for four seconds, once the reader is quiet', async () => {
	const world = playedReaders(() => {});
	const { reader } = world.openReader('nvda');
	world.say('speak', 'before');
	const started = world.clock();
	const said = await reader.during(async ({ settle }) => {
		assert.ok(world.clock() - started >= 1500);
		world.say('speak', 'settling');
		await settle();
		world.say('speak', 'saved');
	});
	assert.deepEqual(said, ['settling', 'saved']);
	const from = world.clock();
	assert.deepEqual(await reader.during(async () => {}), []);
	assert.ok(world.clock() - from >= 4000);
});

/** What VoiceOver says on its way into the web content. */
const chooser =
	(more = {}) =>
	(name) =>
		({ 'vo.openItemChooser': 'RAW Item Chooser menu', 'type b': '3 items, Web Content', ...more })[
			name
		];

test('VoiceOver enters the web content through its item chooser', async () => {
	const world = playedReaders(chooser());
	const { reader } = world.openReader('voiceover');
	await reader.start();
	const page = readPage();
	await reader.toContent(page);
	assert.deepEqual(world.commands(), [
		'start',
		'activate com.google.chrome.for.testing',
		'{"keyCode":"key.Control"}',
		'{"keyCode":"key.Escape"}',
		'vo.openItemChooser',
		'type w',
		'type e',
		'type b',
		'{"keyCode":"key.Enter"}',
		'interact'
	]);
	assert.deepEqual(page.did, ['front', 'wait body', 'marker', 'unmark']);
	assert.ok(world.asked.slice(2).every(([, options]) => options.capture === false));
	await reader.stop();
	await assert.rejects(reader.tab(), { message: 'The speech poll is not running' });
	await assert.rejects(
		reader.during(async () => {}),
		/not running/
	);
});

test('a chooser that never opens, or finds no web content, is an error that leaves no marker', async () => {
	for (const [says, said, last] of [
		[
			{ 'vo.openItemChooser': 'nothing' },
			'VoiceOver did not open its item chooser',
			'vo.openItemChooser'
		],
		[{ 'type b': 'none' }, 'VoiceOver found no « web content » in its item chooser', 'type t']
	]) {
		const world = playedReaders(chooser(says));
		const { reader } = world.openReader('voiceover');
		await reader.start();
		const page = readPage();
		await assert.rejects(reader.toContent(page), { message: said });
		assert.deepEqual([world.commands().at(-1), page.did.at(-1)], [last, 'unmark']);
		if (last === 'vo.openItemChooser')
			assert.equal(world.commands().filter((name) => name === last).length, 10);
		else assert.equal(world.commands().filter((name) => name.startsWith('type ')).length, 11);
		await reader.stop();
	}
});
