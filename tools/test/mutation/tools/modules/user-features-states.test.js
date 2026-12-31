// tools/test/mutation/tools/modules/user-features-states.test.js

/**
 * ==============================================================================
 * MODULE: User Features, The States Read In The Data
 * DESCRIPTION:
 * What user-features.cjs ({tools.lib}/features) says of a feature on each system when
 * the data hold little: actions of another system, a phone row kept for one phone, a
 * setting nobody named.
 *
 * ROOT CAUSE ENCODED:
 * The features of the repository are complete, so nothing showed what a gap gives. A
 * gap read as « done » would promise on the site what the app does not do.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import test from 'node:test';

import described from '../../../../lib/features/user-features.cjs';

const { derivedState } = described;
const NONE = {
	settings: new Map(),
	actions: new Map(),
	phone: new Map(),
	ios: { rows: new Map(), skipped: { elsewhere: {}, later: {}, after_2_0: {}, system: {} } }
};
const ABSENT = { state: 'absent', reason: null };
const DONE = { state: 'done' };

test('an action is there on the computers one of its actions runs on', () => {
	const sources = { ...NONE, actions: new Map([['lamps', new Set(['hs'])]]) };
	const lamps = { covers: { actions: ['gone', 'lamps'] } };
	assert.deepEqual(derivedState(lamps, 'macos', sources), DONE);
	assert.deepEqual(derivedState(lamps, 'windows', sources), ABSENT);
	const gone = { covers: { actions: ['gone'] } };
	assert.equal(derivedState(gone, 'macos', sources), null, 'an action nobody has says nothing');
});

test('hotstrings are on every computer, and what covers nothing says nothing', () => {
	for (const system of ['windows', 'macos', 'linux']) {
		assert.deepEqual(derivedState({ covers: { hotstrings: ['x'] } }, system, NONE), DONE);
		assert.equal(derivedState({}, system, NONE), null);
	}
});

test('a phone row kept for another phone is not on Android, one that names none is', () => {
	const phone = new Map([
		['both', {}],
		['here', { platforms: ['android', 'ios'] }],
		['apple', { platforms: ['ios'] }]
	]);
	const android = (...ids) =>
		derivedState({ covers: { phone: ids } }, 'android', { ...NONE, phone });
	assert.deepEqual(android('both'), DONE);
	assert.deepEqual(android('apple', 'here'), DONE);
	assert.deepEqual(android('apple'), ABSENT);
	assert.equal(android('gone'), null);
});

test('iOS says why it lacks a setting, but not of one it has under another name', () => {
	const skipped = {
		elsewhere: { moved: '' },
		later: { late: '' },
		after_2_0: { next: '' },
		system: { refused: '' }
	};
	const ios = (...ids) =>
		derivedState({ covers: { phone: ids } }, 'ios', { ...NONE, ios: { ...NONE.ios, skipped } });
	assert.deepEqual(ios('late'), { state: 'planned' });
	assert.deepEqual(ios('next', 'refused'), { state: 'planned' });
	assert.deepEqual(ios('refused'), { state: 'impossible' });
	assert.equal(ios('moved', 'late', 'refused'), null);
	assert.equal(ios('gone'), null);
});

test('a system without a word and a setting without a name are shown as unknown', () => {
	const all = described.readAll();
	const files = structuredClone(all.files);
	const features = files.flatMap(({ data }) => data.features);
	const planted = features.find(({ id }) => id === 'workflows');
	delete planted.systems.linux;
	planted.covers = { ...planted.covers, phone: ['gone'] };
	const shown = described
		.loadUserFeatures({ ...all, files })
		.features.find(({ id }) => id === 'workflows');
	assert.deepEqual(shown.states.linux, { state: null, reason: null, see: null, note: null });
	assert.deepEqual(shown.settings.at(-1), {
		id: 'gone',
		name: { en: null, fr: null },
		systems: []
	});
});
