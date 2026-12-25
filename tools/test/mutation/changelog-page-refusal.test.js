// tools/test/mutation/changelog-page-refusal.test.js

/**
 * ==============================================================================
 * MODULE: Changelog Page Refusal Regression Tests
 * DESCRIPTION:
 * A blocked build stays blocked when the catalogue has no sentence for it (the
 * button was enabled and posted the install), and a phase named after an
 * inherited property is not a phase.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import test from 'node:test';
import { installer, button, panel } from './lib/changelog-install.js';

test('a blocked build posts nothing even without the sentence that says why', () => {
	const page = installer(
		{ __install_blocked_key: 'changelog_window.install_blocked_source_run' },
		{ strings: {} }
	);
	assert.equal(button(page).disabled, true);
	page.g.requestInstall();
	assert.deepEqual(page.take(), []);
});

test('an inherited property name is no install phase', () => {
	const page = installer();
	const before = panel(page);
	page.g.setInstallProgress({ tag: 'v3.0.0', phase: 'toString' });
	assert.deepEqual(panel(page), before);
});
