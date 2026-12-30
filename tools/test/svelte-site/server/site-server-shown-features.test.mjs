// tools/test/svelte-site/server/site-server-shown-features.test.mjs

/**
 * ==============================================================================
 * MODULE: Shown Features Test
 * DESCRIPTION:
 * The features a page chooses to show: in its order, in its language, and never
 * one the system does not have.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import { test } from 'node:test';
import { loadSite } from '../support/site-routes-loader.mjs';

const words = (language) => ({ name: `N ${language}`, summary: `S ${language}.`, keywords: [] });
const feature = (id, state, more = {}) => ({
	id,
	states: { android: { state } },
	on: { android: null },
	text: { en: { ...words('en'), ...more }, fr: { ...words('fr'), ...more } }
});
const model = {
	features: [
		feature('plain', 'done'),
		{ ...feature('whole', 'beta', { details: 'D.', example: 'E.' }), on: { android: false } },
		feature('signs', 'done', { details: 'Le mot : « été ».' }),
		feature('later', 'planned')
	]
};
const { shownFeatures } = await loadSite('lib/server/features.server.js', {
	'../../content/data/_generated/user_features.json': { default: model }
});

test('the features come in the order asked, in the language of the page', () => {
	assert.deepEqual(shownFeatures(['whole', 'plain'], 'android', 'fr'), [
		{ id: 'whole', name: 'N fr', summary: 'S fr.', details: 'D.', example: 'E.', on: false },
		{ id: 'plain', name: 'N fr', summary: 'S fr.', details: null, example: null, on: null }
	]);
	assert.equal(shownFeatures(['plain'], 'android')[0].name, 'N en', 'English without a prefix');
});

test('a French text never breaks before its double signs', () => {
	const [{ details }] = shownFeatures(['signs'], 'android', 'fr');
	assert.equal(details, 'Le mot\u00a0: «\u00a0été\u00a0».');
	assert.equal(shownFeatures(['signs'], 'android')[0].details, 'Le mot : « été ».');
});

test('a feature the system does not have, or that does not exist, stops the build', () => {
	for (const id of ['later', 'unknown'])
		assert.throws(() => shownFeatures([id], 'android', 'en'), {
			message: `features: android has no « ${id} »`
		});
});
