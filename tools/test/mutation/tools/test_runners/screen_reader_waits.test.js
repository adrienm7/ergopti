// tools/test/mutation/tools/test_runners/screen_reader_waits.test.js

/**
 * ==============================================================================
 * MODULE: The Silences Between Two Commands To A Screen Reader
 * DESCRIPTION:
 * A command sent while the reader still talks has its answer mixed with what came
 * before: each one waits for a silence, and a reader that went deaf is an error.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import test from 'node:test';
import { TOP, playedReaders, readPage } from './lib/played_guidepup.js';

const HOME = '{"keyCode":["key.Home"],"modifiers":["with.Control"]}';
const SWITCH = '{"keyCode":["key.Escape"],"modifiers":["with.Alt"]}';
const QUIET_MS = 1500;

/** The shortest silence before each of these commands. */
const before = (world, name) =>
	Math.min(...world.silences.filter(([asked]) => asked === name).map(([, silence]) => silence));

test('a reader that says nothing when it starts is still waited for', async () => {
	const world = playedReaders(() => {}, { welcome: [] });
	const { reader } = world.openReader('nvda');
	await reader.start();
	assert.equal(world.clock(), QUIET_MS);
	assert.equal(reader.landmarks, true);
});

test('NVDA is asked for its window and its top in silence, once per half second', async () => {
	const titles = [
		['Desk', 'top'],
		['My', 'page']
	];
	const world = playedReaders(
		(name) =>
			({
				'nvda.exitFocusMode': 'browse mode',
				'nvda.reportTitle': name === 'nvda.reportTitle' ? titles.shift() : undefined,
				[HOME]: TOP
			})[name]
	);
	const { reader } = world.openReader('nvda');
	await reader.toContent(readPage());
	for (const name of ['nvda.reportTitle', HOME])
		assert.ok(before(world, name) >= QUIET_MS, `${name} waits`);
	assert.equal(world.slept.filter((ms) => ms === 500).length, 1);
	assert.ok(world.asked.every(([, options]) => options.capture === false));
	assert.equal(world.commands().filter((name) => name === SWITCH).length, 1);
	const at = world.clock();
	await reader.nextHeading();
	assert.ok(world.silences.at(-1)[1] >= 2 * QUIET_MS, 'what the page still owed was waited for');
	assert.ok(world.clock() - at >= 3000);
});

test('Orca is asked for its window in silence, and hears it in two parts', async () => {
	const titles = ['elsewhere', ['My', 'page']];
	const world = playedReaders(
		(name) =>
			({
				'orca.WhereAmIPresenter.PresentTitle':
					name === 'orca.WhereAmIPresenter.PresentTitle' ? titles.shift() : undefined,
				'orca.DocumentPresenter.TogglePresentationMode': 'browse mode',
				'orca.CaretNavigator.StartOfFile': TOP
			})[name],
		{ inFocusMode: () => modes.shift() ?? false }
	);
	const modes = [true, false, false];
	const { reader } = world.openReader('orca');
	world.say('speech', 'loading');
	await reader.toContent(readPage());
	for (const name of ['orca.WhereAmIPresenter.PresentTitle', 'orca.CaretNavigator.StartOfFile'])
		assert.ok(before(world, name) >= QUIET_MS, `${name} waits`);
	assert.equal(world.slept.filter((ms) => ms === 500).length, 1);
	assert.ok(world.asked.every(([, options]) => options.capture === false));
});

test('the top that is not read is asked for again after half a second', async () => {
	let silent = 1;
	const world = playedReaders(
		(name) =>
			({ 'nvda.reportTitle': 'My page', [HOME]: name === HOME && silent-- > 0 ? 'x' : TOP })[name]
	);
	await world.openReader('nvda').reader.toContent(readPage());
	assert.equal(world.slept.filter((ms) => ms === 500).length, 1);
});

test('a live region is waited for four seconds, and an action may let the reader settle', async () => {
	const world = playedReaders(() => {});
	const { reader } = world.openReader('nvda');
	let settling;
	const started = world.clock();
	await reader.during(async ({ settle }) => {
		const from = world.clock();
		await settle();
		settling = world.clock() - from;
	});
	assert.deepEqual([settling, world.clock() - started], [QUIET_MS, QUIET_MS + 4000]);
});

test('a move of any reader is sent in silence', async () => {
	const world = playedReaders(() => {});
	const { reader } = world.openReader('nvda');
	world.say('speak', 'before');
	await reader.tab();
	assert.ok(before(world, 'press Tab') >= QUIET_MS);
});

const chooser = (name) =>
	({
		'{"keyCode":"key.Escape"}': 'menu closed',
		'vo.openItemChooser': 'Item Chooser',
		'type w': 'Web Content',
		interact: 'in web content'
	})[name];

test('VoiceOver opens its chooser in silence, and settles in the page', async () => {
	const escape = '{"keyCode":"key.Escape"}';
	const world = playedReaders(chooser, { slow: escape });
	const { reader } = world.openReader('voiceover');
	await reader.start();
	await reader.toContent(readPage());
	const entered = world.clock();
	await reader.stop();
	assert.ok(entered - world.enteredAt('interact') >= QUIET_MS);
	assert.ok(world.enteredAt('vo.openItemChooser') - world.enteredAt(escape) >= QUIET_MS);
});

test('a VoiceOver whose phrase cannot be read is asked nothing, and its answer is no answer', async () => {
	for (const [ask, command] of [
		[(reader) => reader.tab(), 'press Tab'],
		[(reader, act) => reader.during(act), 'act']
	]) {
		let deaf = false;
		const world = playedReaders((name) => void (name === 'press Tab' && (deaf = true)), {
			phraseOf(last) {
				if (deaf) throw new Error('no phrase');
				return last;
			}
		});
		const { reader } = world.openReader('voiceover');
		await reader.start();
		let acts = 0;
		const act = async () => {
			acts += 1;
			deaf = true;
		};
		await assert.rejects(ask(reader, act), /could not be read: no phrase/, `${command} went deaf`);
		const count = world.asked.length;
		await assert.rejects(ask(reader, act), /could not be read: no phrase/);
		assert.deepEqual([world.asked.length, acts], [count, command === 'act' ? 1 : 0]);
		await reader.stop();
	}
});
