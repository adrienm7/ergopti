// tools/test/mutation/tools/site-seo/config-unfilled.test.js

/**
 * ==============================================================================
 * MODULE: Site SEO Unfilled Name Mutation Suite
 * DESCRIPTION:
 * A configuration read without the manifests names the first field left to fill.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import test from 'node:test';

import { validateConfig } from '../../../../site-seo/lib/config.js';
import { config } from './lib/fixtures.js';

test('the first unfilled product field is the one named', () => {
	const source = config((c) => {
		c.site_name = '{first.display}';
		c.tagline = '{second.display}';
	});
	assert.throws(() => validateConfig(source), {
		message: 'site-seo config: unfilled {first.display}; pass the manifests'
	});
});
