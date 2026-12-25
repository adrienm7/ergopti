// tools/test/ui-pages/scripts/redact-survivors.test.cjs

/**
 * ==============================================================================
 * MODULE: Diagnostics Redaction Spellings
 * DESCRIPTION:
 * Pins that each spelling of the configuration directory is searched once, even
 * when its forward-slash form is the directory as given.
 *
 * FEATURES & RATIONALE:
 * 1. A placeholder that names the directory shows a second search: what a
 *    replacement wrote would be replaced again.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { loadWindowScript } = require('../support/mutation-ui-script.cjs');

const { apply } = loadWindowScript('redact.js').ErgoptiRedact;

const rules = {
	home_placeholder: '~',
	account_placeholder: '<user>',
	secret_placeholder: '<secret>',
	email_placeholder: '<email>',
	foreign_home_markers: [],
	shared_profile_names: [],
	path_name_max_words: 3,
	// Holds the directory as the home pass leaves it, which only one search meets
	config_placeholder: '<~/.erg>',
	config_name_placeholder: '<name>',
	config_known_names: [],
	min_account_name_length: 3,
	token_prefixes: [],
	bearer_min_length: 8,
	secret_keys: [],
	secret_value_min_length: 6
};

assert.equal(
	apply('at ~/.erg/x', rules, { home: '/u/bob', config_dir: '/u/bob/.erg' }),
	'at <~/.erg>/<name>'
);

console.log('[OK] diagnostics redaction spellings');
