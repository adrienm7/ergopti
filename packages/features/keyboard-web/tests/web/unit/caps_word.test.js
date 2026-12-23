// packages/features/keyboard-web/tests/web/unit/caps_word.test.js

/**
 * ==============================================================================
 * MODULE: CapsWord Session Tests
 * DESCRIPTION:
 * The browser CapsWord session as the Linux manager runs it: capitals while
 * on, the delimiter typed as is and ending it, the kinds of key, CapsLock,
 * a deletion keeping it, pointer kinds, the idle delay on a keystroke and on
 * the timer, and the refusals. The policy itself replays the shared corpus in
 * test-keyboard-web-corpora.cjs.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import { test } from 'node:test';
import {
	CAPS_WORD_DEFAULTS,
	CAPS_WORD_END,
	capsWordKeyName,
	capsWordText,
	compilePolicy,
	createCapsWord,
	pointerKindOfEvent
} from '../../../src/web/index.js';

// ============================
// ======= 1/ Fixtures ========
// ============================

const defaults = () => compilePolicy(CAPS_WORD_DEFAULTS).policy;
const started = (policy = defaults(), at = 0) => {
	const session = createCapsWord(policy);
	session.activate(at);
	return session;
};

// ==========================
// ======= 2/ Tests =========
// ==========================

test('the manifest defaults compile', () => {
	assert.equal(compilePolicy(CAPS_WORD_DEFAULTS).ok, true);
	assert.throws(() => {
		CAPS_WORD_DEFAULTS.terminators.push('minus');
	});
});

test('letters are capitals until a delimiter, which is typed as is', () => {
	const session = started();
	assert.deepEqual(session.typeText('éa', 1), { text: 'ÉA', ended: false, reason: null });
	assert.deepEqual(session.typeText(',', 2), {
		text: ',',
		ended: true,
		reason: CAPS_WORD_END.DELIMITER
	});
	assert.equal(session.active, false);
	assert.deepEqual(session.typeText('b', 3), { text: 'b', ended: false, reason: null });
});

test('a letter whose capital is two characters stays as typed', () => {
	assert.equal(capsWordText('ßa'), 'ßA');
});

test('a key ends it as its kind says, CapsLock always, a deletion never by default', () => {
	const session = started();
	for (const key of ['Backspace', 'Delete']) {
		assert.equal(session.pressKey(capsWordKeyName(key), 1).ended, false);
		assert.equal(session.pressKey(capsWordKeyName(key), 1, ['ctrl']).ended, false);
	}
	const key_kinds = { ...CAPS_WORD_DEFAULTS.key_kinds, navigation: false, deletion: true };
	const changed = started(compilePolicy({ ...CAPS_WORD_DEFAULTS, key_kinds }).policy);
	assert.equal(changed.pressKey(capsWordKeyName('ArrowLeft'), 1).ended, false);
	assert.equal(changed.pressKey(capsWordKeyName('Delete'), 2).reason, CAPS_WORD_END.KEY);
	assert.equal(session.pressKey(capsWordKeyName('ArrowLeft'), 2).reason, CAPS_WORD_END.KEY);
	const again = started();
	assert.equal(again.pressKey(capsWordKeyName('CapsLock'), 1).reason, CAPS_WORD_END.CAPS_LOCK);
	const keyed = started();
	assert.equal(keyed.pressKey(capsWordKeyName('Tab'), 1).reason, CAPS_WORD_END.DELIMITER_KEY);
	assert.equal(capsWordKeyName('a'), null);
});

test('a pointer kind ends it only while checked', () => {
	const pointer = { ...CAPS_WORD_DEFAULTS.pointer, pointer_motion: false };
	const policy = compilePolicy({ ...CAPS_WORD_DEFAULTS, pointer }).policy;
	const session = started(policy);
	assert.equal(session.pointer(pointerKindOfEvent({ type: 'pointermove' })).ended, false);
	assert.equal(session.pointer(pointerKindOfEvent({ type: 'pointerup', button: 0 })).ended, false);
	assert.equal(
		session.pointer(pointerKindOfEvent({ type: 'pointerdown', button: 2 })).reason,
		CAPS_WORD_END.POINTER
	);
	assert.equal(pointerKindOfEvent({ type: 'pointerdown', button: 4 }), 'other_buttons');
	assert.equal(
		pointerKindOfEvent({ type: 'pointerdown', button: 0, pointerType: 'touch' }),
		'gesture'
	);
});

test('the idle delay ends it on the next keystroke or on the timer', () => {
	const policy = compilePolicy({ ...CAPS_WORD_DEFAULTS, idle_timeout_seconds: 1 }).policy;
	const typed = started(policy, 100);
	assert.equal(typed.deadline(), 1100);
	assert.equal(typed.typeText('a', 600).text, 'A');
	assert.equal(typed.deadline(), 1600);
	assert.deepEqual(typed.typeText('b', 1600), {
		text: 'b',
		ended: true,
		reason: CAPS_WORD_END.IDLE
	});
	const timed = started(policy, 0);
	assert.equal(timed.tick(999).ended, false);
	assert.equal(timed.tick(1000).reason, CAPS_WORD_END.IDLE);
	assert.equal(timed.deadline(), null);
	const never = started(compilePolicy({ ...CAPS_WORD_DEFAULTS, idle_timeout_seconds: 0 }).policy);
	assert.equal(never.deadline(), null);
	assert.equal(never.tick(1e12).ended, false);
});

test('settings changed mid-session apply at once', () => {
	const session = started();
	session.setPolicy(compilePolicy({ ...CAPS_WORD_DEFAULTS, terminators: [] }).policy);
	assert.equal(session.typeText(' ', 1).ended, false);
});

test('refusals: no policy, no clock, a second activation, an undeclared kind', () => {
	assert.throws(() => createCapsWord({ idleMs: null }), TypeError);
	const session = started();
	assert.throws(() => session.activate(1), /already active/);
	assert.throws(() => session.typeText('a'), TypeError);
	assert.throws(() => session.pointer('wheel'), /undeclared/);
	assert.throws(() => pointerKindOfEvent({ type: 'pointerdown' }), TypeError);
	assert.equal(session.toggle(5), false);
	assert.equal(session.toggle(6), true);
});
