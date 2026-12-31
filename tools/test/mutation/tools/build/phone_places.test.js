// tools/test/mutation/tools/build/phone_places.test.js

/**
 * ==============================================================================
 * MODULE: Places Of The Keys Under Android's Bars Tests
 * DESCRIPTION:
 * Asks key-places.cjs ({ergoptia.android}/tools) about windows drawn to the pixel: what
 * each Android keeps for its bars, which key one of them touches, and what is empty.
 *
 * ROOT CAUSE ENCODED:
 * The keyboard once lay under the arrow of a recent Android and no test could see it.
 * These answers are what a run on a real phone is judged by: one pixel read wrong
 * passes a key nobody can press.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import test from 'node:test';
import { pathToFileURL } from 'node:url';

import repoPaths from '../../../../lib/repo-paths.cjs';

const { default: Places } = await import(
	pathToFileURL(repoPaths.abs('ergoptia.android', 'tools', 'key-places.cjs')).href
);
const NONE = { left: 0, top: 0, right: 0, bottom: 0 };

/** A window from 100 to 900 across and 1000 to 2000 down, with these keys. */
function state(keys, more = {}) {
	return {
		...{ api: 35, screen: [1000, 2000], usable: [1000, 2000], window: [100, 1000, 900, 2000] },
		insets: { navigationBars: NONE, captionBar: NONE },
		keys: Object.entries(keys).map(([says, place]) => ({ says, place })),
		tree: { shown: true },
		...more
	};
}
const bars = (navigationBars, captionBar = {}) => ({
	insets: { navigationBars: { ...NONE, ...navigationBars }, captionBar: { ...NONE, ...captionBar } }
});

test('an Android before 11 tells its bar by what it leaves, below or beside', () => {
	const old = (usable) => state({}, { api: 29, window: [0, 1000, 1000, 2000], usable });
	assert.deepEqual(Places.barsOf(old([1000, 1900])), { ...NONE, bottom: 100 });
	assert.deepEqual(Places.barsOf(old([950, 2000])), { ...NONE, right: 50 });
	assert.deepEqual(Places.barsOf(old([1000, 2100])), NONE, 'a window above its limit');
	assert.equal(Places.BARS_SINCE, 30);
	const since = state({}, { api: 30, usable: [1000, 1900], ...bars({ bottom: 7 }) });
	assert.deepEqual(Places.barsOf(since), { ...NONE, bottom: 7 }, 'Android 11 tells each bar');
});

test('the larger of the two bars counts on each side', () => {
	const both = bars({ left: 1, top: 9, bottom: 30 }, { left: 5, right: 2, bottom: 20 });
	assert.deepEqual(Places.barsOf(state({}, both)), { left: 5, top: 9, right: 2, bottom: 30 });
});

test('a key is covered from the first pixel under a bar, on each side', () => {
	const sides = bars({ left: 50, right: 60, bottom: 70 });
	const inside = { a: [150, 1000, 200, 1100], b: [700, 1000, 840, 1930] };
	assert.deepEqual(Places.covered(state(inside, sides)), []);
	assert.deepEqual(
		Places.covered(
			state(
				{
					...{ left: [149, 1000, 200, 1100], right: [700, 1000, 841, 1100] },
					low: [200, 1800, 300, 1931],
					...inside
				},
				sides
			)
		),
		['left', 'right', 'low']
	);
});

test('a button of Android covers the keys it shares a pixel with, not those beside it', () => {
	const button = (place) => ({
		tree: {
			shown: true,
			inside: [{ class: 'x.navigationbar.KeyButtonView', shown: true, place }]
		}
	});
	const around = {
		...{ left: [300, 1500, 400, 1600], right: [500, 1500, 600, 1600] },
		...{ above: [400, 1400, 500, 1500], below: [400, 1600, 500, 1700] },
		corner: [500, 1600, 600, 1700]
	};
	const place = [400, 1500, 500, 1600];
	assert.deepEqual(Places.covered(state(around, button(place))), []);
	for (const [name, larger] of Object.entries({
		left: [399, 1500, 500, 1600],
		right: [400, 1500, 501, 1600],
		above: [400, 1499, 500, 1600],
		below: [400, 1500, 500, 1601]
	}))
		assert.deepEqual(Places.covered(state(around, button(larger))), [name]);
});

test('an empty band is one where the lowest key would fit', () => {
	const empty = (last, more) =>
		Places.emptyBelow(state({ low: last, first: [100, 1000, 200, 1050] }, more));
	assert.equal(empty([100, 1700, 200, 1850]), 150, 'as high as the key');
	assert.equal(empty([100, 1701, 200, 1851]), 0);
	assert.equal(empty([100, 1700, 200, 1850], bars({ bottom: 1 })), 0, 'the bar is no band');
	// Of two keys that end together, the first one gives the height.
	const pair = { tall: [100, 1500, 200, 1850], small: [200, 1800, 300, 1850] };
	assert.equal(Places.emptyBelow(state(pair)), 0);
});

test('what is wrong is told with the keys and the moment', () => {
	const low = { a: [100, 1900, 200, 2000], b: [200, 1900, 300, 2000] };
	assert.deepEqual(Places.placed(state(low), ''), []);
	assert.deepEqual(Places.placed(state(low, bars({ bottom: 1 })), ' once open'), [
		'under the bar of Android once open: a, b'
	]);
	assert.deepEqual(Places.placed(state({ a: low.a }, bars({ bottom: 1 })), ''), [
		'under the bar of Android: a'
	]);
	assert.deepEqual(Places.placed(state({ a: [100, 1998, 200, 1999] }), ''), [
		'an empty band of 1 pixels under the keys'
	]);
});

test('a finger presses the middle of a place', () => {
	assert.deepEqual(Places.middle([10, 100, 21, 160]), { x: 16, y: 130 });
});
