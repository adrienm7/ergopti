// tools/test/test-mutation-shortcut-sequences-engine.cjs

/**
 * ==============================================================================
 * MODULE: Shortcut Sequence Engine, Decisions At Their Limits
 * DESCRIPTION:
 * Plays timed presses through the page engine and its multi-tap counter and
 * checks each decision: the exact limits of the windows, what a held or
 * repeated step does, and what a waiting sequence offers.
 * ==============================================================================
 */

'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const {
	CORE_FILES,
	ENGINE_FILE,
	sandboxOf,
	plain
} = require('./support/shortcut-sequences-page.cjs');

const { MultiTap, Engine } = sandboxOf([...CORE_FILES, ENGINE_FILE]).ShortcutSequenceEngine;

const binding = (trigger, action, changes = {}) => ({ trigger, action, ...changes });
const make = (bindings, changes = {}) =>
	new Engine({ double_window_ms: 300, step_wait_ms: 1000, unknown: 'pass', bindings, ...changes });

/** A decision with the fired binding named by its action, every key kept. */
function seen(decision) {
	const out = { ...decision };
	if (out.fire) out.fire = out.fire.action;
	if (out.unknown) out.unknown = plain(out.unknown);
	return out;
}
const press = (engine, step, at, ctx) => seen(engine.press(step, at, ctx));
const only = (...apps) => ({ scope: { mode: 'only', apps } });
const swallow = { swallow: true };

test('the engine refuses to load without the core', () => {
	assert.throws(
		() => sandboxOf([ENGINE_FILE]),
		/shortcut sequence engine: load the shortcut sequence core first/
	);
});

test('the counter refuses a window or a count that is no positive whole number', () => {
	for (const [options, name, value] of [
		[{ window_ms: 0, max_count: 3 }, 'window_ms', 0],
		[{ window_ms: 1.5, max_count: 3 }, 'window_ms', 1.5],
		[{ window_ms: 100, max_count: 0 }, 'max_count', 0],
		[{ window_ms: 100 }, 'max_count', undefined]
	])
		assert.throws(
			() => new MultiTap(options),
			new RegExp(`^Error: multi_tap: ${name} must be a positive whole number, got ${value}$`)
		);
	const smallest = new MultiTap({ window_ms: 1, max_count: 1 });
	assert.equal(smallest.tap('a', 0), 1);
	for (const id of ['', 5, undefined])
		assert.throws(() => smallest.tap(id, 0), /^Error: multi_tap: tap id required$/);
});

test('the counter counts within its window, the last millisecond included', () => {
	const counter = new MultiTap({ window_ms: 100, max_count: 3 });
	assert.deepEqual(plain(counter.pending(0)), { id: null, count: 0, deadline: null });
	assert.equal(counter.tap('a', 1000), 1);
	assert.deepEqual(plain(counter.pending(1100)), { id: 'a', count: 1, deadline: 1100 });
	assert.deepEqual(plain(counter.pending(1101)), { id: null, count: 1, deadline: null });
	assert.equal(counter.tap('a', 1100), 2);
	assert.equal(counter.tap('a', 1201), 1);
	counter.released(1300);
	assert.equal(counter.tap('a', 1400), 2);
	counter.reset();
	assert.deepEqual(plain(counter.pending(1400)), { id: null, count: 0, deadline: null });
});

test('the engine asks for whole positive windows and a known continuation', () => {
	for (const name of ['double_window_ms', 'step_wait_ms'])
		for (const value of [0, 1.5, undefined])
			assert.throws(
				() => make([], { [name]: value }),
				new RegExp(`^Error: sequences: ${name} must be a positive whole number of milliseconds$`)
			);
	assert.ok(make([], { double_window_ms: 1, step_wait_ms: 1 }));
	assert.throws(
		() => make([], { unknown: 'keep' }),
		/^Error: sequences: unknown continuation must be pass or report, got keep$/
	);
});

test('the hooked first steps are listed in order, as copies', () => {
	const engine = make([
		binding('seq-primary_k-w', 'w'),
		binding('double-alt', 'd'),
		binding('double-primary_a', 'a', swallow),
		binding('tap3-primary_a', 't')
	]);
	const list = plain(engine.firstSteps());
	assert.deepEqual(list, [
		{ step: 'alt', taps: true, sequence: false, swallow: false },
		{ step: 'primary_a', taps: true, sequence: false, swallow: true },
		{ step: 'primary_k', taps: false, sequence: true, swallow: true }
	]);
	engine.firstSteps()[0].step = 'changed';
	assert.equal(engine.firstSteps()[0].step, 'alt');
});

test('the first binding of a step says what it is, later ones do not replace it', () => {
	const engine = make([
		binding('double-primary_k', 'd', only('x')),
		binding('seq-primary_k-w', 's', only('y'))
	]);
	assert.deepEqual(plain(engine.firstSteps()), [
		{ step: 'primary_k', taps: true, sequence: false, swallow: false }
	]);
});

test('only a hooked step, or any step while something waits, is hooked', () => {
	const engine = make([binding('seq-primary_k-w', 'w'), binding('tap3-shift', 't', swallow)]);
	assert.equal(engine.isHooked('primary_k'), true);
	assert.equal(engine.isHooked('x'), false);
	assert.equal(engine.waiting(), false);
	press(engine, 'primary_k', 0);
	assert.equal(engine.isHooked('x'), true);
	assert.equal(engine.waiting(), true);
	engine.cancel();
	press(engine, 'shift', 5000);
	assert.equal(engine.isHooked('x'), true, 'a replay is owed');
	engine.interrupt();
	assert.equal(engine.isHooked('x'), false);
	const taps = make([binding('double-shift', 'd'), binding('tap3-shift', 't')]);
	press(taps, 'shift', 0);
	press(taps, 'shift', 10);
	assert.equal(taps.isHooked('x'), true, 'a double tap is owed');
});

test('the next deadline is the nearest thing waiting', () => {
	const engine = make([
		binding('seq-primary_k-w', 'w'),
		binding('double-shift', 'd'),
		binding('tap3-shift', 't')
	]);
	assert.equal(engine.nextDeadline(), null);
	press(engine, 'primary_k', 100);
	assert.equal(engine.nextDeadline(), 1100);
	engine.cancel();
	press(engine, 'shift', 200);
	press(engine, 'shift', 250);
	assert.equal(engine.nextDeadline(), 550);
	const replay = make([binding('tap3-alt', 't', swallow)]);
	press(replay, 'alt', 0);
	assert.equal(replay.nextDeadline(), 300);
});

test('a waiting sequence offers each live next step, sorted', () => {
	const engine = make([
		binding('seq-primary_k-a', 'a'),
		binding('seq-primary_k-z', 'z'),
		binding('seq-primary_k-b-c', 'c'),
		binding('seq-primary_k-q', 'q', only('other'))
	]);
	assert.deepEqual(plain(engine.hints('app')), []);
	assert.deepEqual(plain(engine.pathDisplay()), []);
	press(engine, 'primary_k', 0);
	assert.deepEqual(plain(engine.hints('app')), [
		{ step: 'a', action: 'a', trigger: 'seq-primary_k-a' },
		{ step: 'b', prefix: 'seq-primary_k-b' },
		{ step: 'z', action: 'z', trigger: 'seq-primary_k-z' }
	]);
	assert.deepEqual(plain(engine.pathDisplay()), ['primary_k']);
});

/** A step that ends a sequence in one application and goes on in another. */
const branching = () =>
	make([
		binding('seq-primary_k-b', 'here', only('x')),
		binding('seq-primary_k-b-c', 'deeper', only('y'))
	]);

test('a step that also goes further here waits, and is offered as a prefix', () => {
	const engine = make([
		binding('seq-primary_k-b', 'here', only('x')),
		binding('seq-primary_k-b-c', 'deeper', only('x'))
	]);
	press(engine, 'primary_k', 0, { app: 'x' });
	assert.deepEqual(plain(engine.hints('x')), [{ step: 'b', prefix: 'seq-primary_k-b' }]);
	assert.deepEqual(press(engine, 'b', 10, { app: 'x' }), { consume: true, waiting: true });
});

test('the application is read without its case', () => {
	const engine = make([binding('seq-primary_k-w', 'w', only('code'))]);
	assert.deepEqual(press(engine, 'primary_k', 0, { app: 'CODE' }), {
		consume: true,
		waiting: true
	});
});

test('the sequence timeout lets its last millisecond through', () => {
	const engine = make([binding('seq-primary_k-w', 'w')]);
	press(engine, 'primary_k', 0);
	assert.deepEqual(seen(engine.tick(1000)), {});
	assert.deepEqual(press(engine, 'w', 1000), { consume: true, fire: 'w' });
	press(engine, 'primary_k', 2000);
	assert.deepEqual(seen(engine.tick(3001)), { cancelled: 'timeout' });
	assert.equal(engine.waiting(), false);
});

test('the cancel key ends a waiting sequence and is consumed', () => {
	const engine = make([binding('seq-primary_k-w', 'w')]);
	press(engine, 'primary_k', 0);
	assert.deepEqual(press(engine, 'escape', 10), { consume: true, cancelled: 'escape' });
	assert.equal(engine.waiting(), false);
});

test('canceling consumes only while a sequence waits', () => {
	const engine = make([binding('seq-primary_k-w', 'w')]);
	assert.deepEqual(seen(engine.cancel()), { cancelled: 'escape' });
	press(engine, 'primary_k', 0);
	assert.deepEqual(seen(engine.cancel()), { cancelled: 'escape', consume: true });
});

test('after the highest count fires, the next taps count from one', () => {
	const engine = make([binding('double-shift', 'd')]);
	press(engine, 'shift', 0);
	assert.deepEqual(press(engine, 'shift', 10), { consume: true, fire: 'd' });
	assert.deepEqual(press(engine, 'shift', 20), {});
	assert.deepEqual(press(engine, 'shift', 30), { consume: true, fire: 'd' });
});

test('canceling forgets the taps counted', () => {
	const engine = make([binding('double-shift', 'd')]);
	press(engine, 'shift', 0);
	engine.cancel();
	assert.deepEqual(press(engine, 'shift', 10), {});
});

test('a step bound to taps elsewhere still starts its sequence here', () => {
	const engine = make([
		binding('double-primary_k', 'd', only('x')),
		binding('seq-primary_k-w', 's', only('y'))
	]);
	assert.deepEqual(press(engine, 'primary_k', 0, { app: 'y' }), {
		consume: true,
		waiting: true
	});
});

test('another tapped step ends the run held by the first', () => {
	const held = make([
		binding('double-primary_a', 'a', swallow),
		binding('double-primary_b', 'b', swallow)
	]);
	press(held, 'primary_a', 0);
	assert.deepEqual(press(held, 'primary_b', 10), { replay: 'primary_a', consume: true });
	const owed = make([
		binding('double-primary_a', 'a'),
		binding('tap3-primary_a', 't'),
		binding('double-primary_b', 'b')
	]);
	press(owed, 'primary_a', 0);
	press(owed, 'primary_a', 10);
	assert.deepEqual(press(owed, 'primary_b', 20), { fire: 'a' });
});

test('the run that expired is carried by the next press', () => {
	const engine = make([binding('tap3-alt', 't', swallow), binding('double-shift', 'd')]);
	press(engine, 'alt', 0);
	press(engine, 'alt', 10);
	assert.deepEqual(press(engine, 'x', 5000), { replay: 'alt', replay_times: 2 });
	const due = make([binding('double-shift', 'd'), binding('tap3-shift', 't')]);
	press(due, 'shift', 0);
	press(due, 'shift', 10);
	assert.deepEqual(press(due, 'x', 5000), { fire: 'd' });
	assert.deepEqual(press(due, 'y', 6000), {});
});

test('a held step repeating ends only its own run', () => {
	const engine = make([binding('double-primary_a', 'a', swallow)]);
	press(engine, 'primary_a', 0);
	assert.deepEqual(press(engine, 'q', 10, { repeat: true }), {});
	assert.equal(engine.isHooked('q'), true, 'the run is still owed');
	assert.deepEqual(press(engine, 'primary_a', 20, { repeat: true }), { replay: 'primary_a' });
});

test('a repeat of a step that starts a sequence is consumed', () => {
	const engine = make([binding('seq-primary_k-w', 'w'), binding('double-shift', 'd')]);
	assert.deepEqual(press(engine, 'primary_k', 0, { repeat: true }), { consume: true });
	assert.equal(engine.waiting(), false);
	assert.deepEqual(press(engine, 'shift', 0, { repeat: true }), {});
	assert.deepEqual(press(engine, 'x', 0, { repeat: true }), {});
});

test('a repeat while a sequence waits is consumed and changes nothing', () => {
	const engine = make([binding('seq-primary_k-w', 'w')]);
	press(engine, 'primary_k', 0);
	assert.deepEqual(press(engine, 'primary_k', 10, { repeat: true }), { consume: true });
	assert.equal(engine.waiting(), true);
});

test('an unknown key cancels and is passed on or reported', () => {
	for (const [unknown, consumed] of [
		['pass', {}],
		['report', { consume: true }]
	]) {
		const engine = make([binding('seq-primary_k-w', 'w')], { unknown });
		press(engine, 'primary_k', 0);
		assert.deepEqual(press(engine, 'z', 10), {
			cancelled: 'unknown',
			unknown: ['primary_k', 'z'],
			...consumed
		});
		assert.equal(engine.waiting(), false);
	}
});
