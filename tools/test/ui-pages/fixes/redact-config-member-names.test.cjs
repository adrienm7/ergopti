// tools/test/ui-pages/fixes/redact-config-member-names.test.cjs

/**
 * ==============================================================================
 * MODULE: Redaction of Folders Named like Object Members
 * DESCRIPTION:
 * The redactor kept the names the product ships in a plain object, so a folder
 * the user named "constructor" or "__proto__" looked shipped through the object
 * prototype and stayed readable in a published diagnostic.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { test } = require('node:test');
const { loadRedactor } = require('../support/redact-page.cjs');

// Composed: a literal home folder in a tool reads as a hardcoded checkout.
const HOME_ROOT = '/home';

const redact = loadRedactor();

const CONTEXT = { home: '/home/jdoe', user: 'jdoe', config_dir: `${HOME_ROOT}/jdoe/cfg` };

test('a folder named like any member of Object.prototype is masked', () => {
	const names = Object.getOwnPropertyNames(Object.prototype);
	assert.ok(names.includes('constructor') && names.includes('__proto__'));
	for (const name of names) {
		assert.equal(
			redact(`/home/jdoe/cfg/hotstrings/${name}/x`, CONTEXT),
			'<config>/hotstrings/<name>/<name>'
		);
	}
});

test('a shipped name stays readable, whatever its case', () => {
	assert.equal(
		redact(`${HOME_ROOT}/jdoe/cfg/Hotstrings/config.toml`, CONTEXT),
		'<config>/Hotstrings/config.toml'
	);
});
