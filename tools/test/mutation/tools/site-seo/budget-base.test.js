// tools/test/mutation/tools/site-seo/budget-base.test.js

/**
 * ==============================================================================
 * MODULE: Browser Performance Budget Default Base Mutation Suite
 * DESCRIPTION:
 * Without a base path the budget opens each page at the root of its server.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import test from 'node:test';

import { runBrowserBudget } from '../../../../site-seo/lib/browser-budget.js';
import { fakeBrowser } from './lib/fake-browser.js';
import { config, folder } from './lib/fixtures.js';

test('without a base the pages are opened at the server root', async (t) => {
	const fake = fakeBrowser();
	const chromium = { launch: async () => fake.browser };
	const site = { files: new Set(), pages: [{ path: '/p', indexable: true }] };
	await runBrowserBudget(config(), site, folder(t), { chromium });
	const [, url] = fake.log.find(([kind]) => kind === 'goto');
	assert.match(url, /^http:\/\/127\.0\.0\.1:\d+\/p$/);
});
