// tools/test/svelte-site/components/site-try-link.test.mjs

/**
 * ==============================================================================
 * MODULE: Site Try Link Mutation Tests
 * DESCRIPTION:
 * Pins the address the « Essayer » page gives its frame, for every form of the
 * visited address.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import { openSite, run } from '../../../mutation/modules/svelte-site/index.mjs';

await run('site try link', async () => {
	const link = await openSite().import('lib/js/tryLink.js');
	const { trySrc } = link;

	// The names shared with the framed page (try_page.js).
	assert.equal(link.TRY_LAYOUT_MESSAGE, 'ergopti-studio:try-layout');
	assert.equal(link.TRY_DEFAULT_LAYOUT, 'ergopti');
	assert.deepEqual([...link.TRY_ANCHORS], ['input-text', 'keyboard_emulation']);
	assert.ok(Object.isFrozen(link.TRY_ANCHORS));

	// Prerendering, then the layout: absent, empty, given, written to be escaped.
	assert.equal(trySrc('/try.html', '', ''), '/try.html?lang=fr');
	assert.equal(trySrc('/try.html', '?other=1', ''), '/try.html?lang=fr');
	assert.equal(trySrc('/try.html', '?layout=', ''), '/try.html?lang=fr');
	assert.equal(trySrc('/try.html', '?layout=bepo', ''), '/try.html?lang=fr&layout=bepo');
	assert.equal(trySrc('/try.html', '?layout=a%26b', ''), '/try.html?lang=fr&layout=a%26b');

	// The anchor: only the two known ones, and only the first # is the mark.
	assert.equal(trySrc('/t', '', '#input-text'), '/t?lang=fr#input-text');
	assert.equal(trySrc('/t', '', 'keyboard_emulation'), '/t?lang=fr#keyboard_emulation');
	assert.equal(trySrc('/t', '?layout=x', '#input-text'), '/t?lang=fr&layout=x#input-text');
	assert.equal(trySrc('/t', '', '#elsewhere'), '/t?lang=fr');
	assert.equal(trySrc('/t', '', '##input-text'), '/t?lang=fr');
	assert.equal(trySrc('/t', '', 'input#-text'), '/t?lang=fr');
});
