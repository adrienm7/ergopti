// tools/test/test-mutation-shortcut-sequences-app-scope.cjs

/**
 * ==============================================================================
 * MODULE: Shortcut Sequence Engine, Longer Sequences Of Another Application
 * DESCRIPTION:
 * A longer sequence sharing a shorter one's beginning, limited to another
 * application, made the shorter one wait and then time out: longer sequences
 * were counted without asking whether they apply where the user is.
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

const { Engine } = sandboxOf([...CORE_FILES, ENGINE_FILE]).ShortcutSequenceEngine;

const only = (app) => ({ mode: 'only', apps: [app] });
const engine = () =>
	new Engine({
		double_window_ms: 300,
		step_wait_ms: 1000,
		unknown: 'pass',
		bindings: [
			{ trigger: 'seq-primary_k-s', action: 'short', scope: only('code') },
			{ trigger: 'seq-primary_k-s-t', action: 'long', scope: only('term') }
		]
	});

test('a sequence fires at once when the longer one belongs to another application', () => {
	const pages = engine();
	pages.press('primary_k', 0, { app: 'code' });
	assert.deepEqual(plain(pages.hints('code').map(({ step, action }) => ({ step, action }))), [
		{ step: 's', action: 'short' }
	]);
	const decision = pages.press('s', 10, { app: 'code' });
	assert.equal(decision.fire && decision.fire.action, 'short');
	assert.equal(pages.waiting(), false);
});

test('the longer sequence still waits and fires in its own application', () => {
	const pages = engine();
	pages.press('primary_k', 0, { app: 'term' });
	assert.equal(pages.press('s', 10, { app: 'term' }).waiting, true);
	assert.equal(pages.press('t', 20, { app: 'term' }).fire.action, 'long');
});
