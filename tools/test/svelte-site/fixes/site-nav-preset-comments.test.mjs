// tools/test/svelte-site/fixes/site-nav-preset-comments.test.mjs

/**
 * ==============================================================================
 * MODULE: Navigation Preset Comments
 * DESCRIPTION:
 * A comment after a table header or a binding of the navigation preset is TOML:
 * the binding is drawn, never dropped in silence (nav-preset-comments).
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import { test } from 'node:test';
import { loadKeyboard } from '../support/site-keyboard-loader.mjs';

test('a commented header and a commented binding are read', async () => {
	const { keyboard } = await loadKeyboard();
	const preset = [
		'[layers.nav.all] # every system',
		'"KeyA" = "left" # the arrow',
		'"KeyB" = "a # b"',
		'[layers.nav.linux]# only there',
		'"KeyC" = "home"\t# start of line'
	].join('\n');
	assert.deepEqual(keyboard.readNavLayer(preset, 'linux'), {
		KeyA: 'left',
		KeyB: 'a # b',
		KeyC: 'home'
	});
});
