// tools/test/svelte-site/server/site-server-layout-keys.test.mjs

/**
 * ==============================================================================
 * MODULE: Site Layout Keys Picture
 * DESCRIPTION:
 * A still drawing of a layout keeps no focus stop, name or data of keyviz, and
 * draws every key as an outline without a stylesheet.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import { test } from 'node:test';
import { loadServerModule } from '../support/mutation-site-server-loader.mjs';

const keys = await loadServerModule('layout-keys.server.js');

test('a picture loses what a figure must not carry and paints the keys', () => {
	const svg = [
		'<svg viewBox="0 0 1 1" role="img" aria-label="Keys" aria-labelledby="t" tabindex="0">',
		'<desc id="d">a long\ndescription</desc><rect class="keyviz-cap" data-code="KeyA"/>',
		'<desc>x</desc><rect class="keyviz-shadow" data-key-id="k1" data-other="kept"/>',
		'<rect class="keyviz-top" aria-x=""/><rect class="keyviz-dead-hatch" id="h"/>',
		'<svg x="1"/></svg>'
	].join('');
	assert.equal(
		keys.pictureOf(svg),
		'<svg aria-hidden="true" focusable="false" viewBox="0 0 1 1">' +
			'<rect class="keyviz-cap" fill="white" stroke="black"/>' +
			'<rect class="keyviz-shadow" fill="none" data-other="kept"/>' +
			'<rect class="keyviz-top" fill="none"/><rect class="keyviz-dead-hatch" fill="none" id="h"/>' +
			'<svg x="1"/></svg>'
	);
});
