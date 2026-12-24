// packages/analysis/optimizer/tests/web/unit/page_score_settings.test.js

/**
 * ==============================================================================
 * MODULE: Optimiser Page Score Settings Tests
 * DESCRIPTION:
 * Holds the summary of the score settings beside « Optimize »: each of the
 * reader's own marked, following the keyboard and the Comparer.
 * ==============================================================================
 */

'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const { change, fire, openPage, plain, said } = require('../support/optimizer_page.js');
const { storedKeys } = require('../support/stored_keys.js');

// ====================================
// ======= 1/ Score settings ==========
// ====================================

const SETTINGS_ROWS = ['weights', 'ideal', 'shortcuts', 'forms', 'fingering'];
const rows = (page) =>
	page
		.$('lo-settings-list')
		.children.map((item) => [item.localName, item.className, item.textContent]);
/**
 * A page whose saved fingering is read: a browser reads it at DOMContentLoaded,
 * which the fixture does not send, so it is sent before the mount.
 */
function openWithFingering(local) {
	const page = openPage({ local, mount: false });
	fire(page.document, 'DOMContentLoaded');
	page.window.LAYOUT_OPTIMIZER_PAGE.mount(page.root);
	return page;
}
/** The summary expected with these settings the reader's own. */
const summary = (...custom) =>
	SETTINGS_ROWS.map((id) => {
		const label = said(`layout_analysis.${id}.title`);
		return custom.includes(id)
			? ['li', 'lo-custom-setting', said('layout_optimizer.settings.custom', { label })]
			: ['li', '', said('layout_optimizer.settings.default', { label })];
	});

test('the score settings are summed up as the model’s until the reader changes one', () => {
	const page = openPage();

	assert.deepEqual(rows(page), summary());
});

test('each score setting of the reader’s own is marked, and only it', async () => {
	const { scoreSettings: SCORE, fingering: PROFILES } = await storedKeys();
	const probe = openPage({ mount: false });
	const { E } = probe;
	const ideal = plain(E.defaultIdealLoad());
	ideal.lp += 1;
	ideal.rp -= 1;
	const shortcuts = plain(E.defaultShortcuts());
	shortcuts.letters.a += 1;
	const forms = plain(E.defaultFormFactorWeights());
	forms['40'] += 1;
	const cases = [
		['weights', { [SCORE]: { weights: { sfb: 9 } } }],
		['ideal', { [SCORE]: { idealLoad: ideal } }],
		['shortcuts', { [SCORE]: { shortcuts } }],
		['forms', { [SCORE]: { formWeights: forms } }],
		['fingering', { [PROFILES]: { version: 2, profiles: { iso: { fingers: { KeyQ: 'lr' } } } } }]
	];

	for (const [id, stored] of cases) {
		const local = {};
		for (const [key, value] of Object.entries(stored)) local[key] = JSON.stringify(value);

		assert.deepEqual(rows(openWithFingering(local)), summary(id), id);
	}
});

test('the summary follows the keyboard, whose fingering is its own, and the Comparer', async () => {
	const { scoreSettings: SCORE, fingering: PROFILES } = await storedKeys();
	const page = openWithFingering({
		[PROFILES]: JSON.stringify({ version: 2, profiles: { ortho: { fingers: { KeyQ: 'lr' } } } })
	});
	assert.deepEqual(rows(page), summary());

	change(page.$('lo-keyboard'), 'ortho');
	assert.deepEqual(rows(page), summary('fingering'));

	page.local.setItem(SCORE, JSON.stringify({ weights: { sfb: 9 } }));
	page.window.LAYOUT_ANALYSIS_SCORE_SETTINGS.notify();
	assert.deepEqual(rows(page), summary('weights', 'fingering'));
});
