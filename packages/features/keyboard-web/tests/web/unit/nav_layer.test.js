// packages/features/keyboard-web/tests/web/unit/nav_layer.test.js

/**
 * ==============================================================================
 * MODULE: Navigation Layer Tests
 * DESCRIPTION:
 * The browser layer over the generated recommended layers: what a press says
 * the page can show, the drivers' repeat count (set, applied to the last
 * chord of a repeatable action, reset by every send and by a new hold), and
 * the refusals. The resolutions themselves are pinned to the reference loader
 * and the shared corpus by test-keyboard-web-corpora.cjs.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import { test } from 'node:test';
import {
	NAV_EMULATION,
	NAV_PLATFORMS,
	createNavLayer,
	layerIds,
	navBinding
} from '../../../src/web/index.js';

// ============================
// ======= 1/ Fixtures ========
// ============================

const held = (os) => {
	const layer = createNavLayer({ os, layer: 'nav' });
	layer.enter();
	return layer;
};
const arrowLeft = { mods: [], key: 'ArrowLeft' };

// ==========================
// ======= 2/ Tests =========
// ==========================

test('every OS has the nav layer', () => {
	for (const os of NAV_PLATFORMS) assert.ok(layerIds(os).includes('nav'), os);
});

test('caret keys are text, window and media actions are announced', () => {
	const layer = held('windows');
	const left = layer.press('KeyK');
	assert.equal(left.emulation, NAV_EMULATION.TEXT);
	assert.equal(left.action, 'arrow_left');
	assert.equal(typeof left.labelKey, 'string');
	const maximize = layer.press('KeyN');
	assert.equal(maximize.emulation, NAV_EMULATION.ANNOUNCE);
	assert.equal(maximize.kind, 'call');
	assert.equal(layer.press('KeyT').emulation, NAV_EMULATION.ANNOUNCE, 'F2 belongs to an app');
	assert.equal(layer.press('KeyB'), null, 'an unbound key keeps its behaviour');
});

test('a repeat count applies to the next repeatable send, then resets', () => {
	const layer = held('linux');
	assert.equal(layer.press('Digit3').emulation, NAV_EMULATION.COUNT);
	assert.equal(layer.count, 3);
	assert.deepEqual(layer.press('KeyK').chords, [arrowLeft, arrowLeft, arrowLeft]);
	assert.equal(layer.count, 1);
	assert.deepEqual(layer.press('KeyK').chords, [arrowLeft]);
});

test('a non-repeatable send uses the count up without repeating', () => {
	const layer = held('linux');
	layer.press('Digit4');
	assert.equal(layer.press('KeyM').chords.length, 1, 'line_start is not repeatable');
	assert.equal(layer.count, 1);
});

test('only the last chord of a sequence repeats', () => {
	const layer = held('windows');
	layer.press('Digit2');
	const keys = layer.press('KeyV').chords.map((chord) => chord.key);
	assert.deepEqual(keys, ['End', 'Enter', 'Enter']);
});

test('a new hold forgets an unused count', () => {
	const layer = held('windows');
	layer.press('Digit5');
	layer.leave();
	layer.enter();
	assert.equal(layer.count, 1);
});

test('refusals: unknown OS or layer, press outside a hold, double enter', () => {
	assert.throws(() => createNavLayer({ os: 'beos', layer: 'nav' }), /unknown OS/);
	assert.throws(() => createNavLayer({ os: 'linux', layer: 'sym' }), /unknown layer/);
	assert.throws(() => navBinding('linux', 'nav', 42), TypeError);
	const layer = createNavLayer({ os: 'macos', layer: 'nav' });
	assert.throws(() => layer.press('KeyK'), /held/);
	layer.enter();
	assert.throws(() => layer.enter(), /already held/);
});
