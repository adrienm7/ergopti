// tools/test/tools-codegen/h-l/linux-shell-messages-missing.test.cjs

/**
 * ==============================================================================
 * MODULE: Linux Shell Messages Codegen, One Missing Message
 * DESCRIPTION:
 * A locale that lacks a single shell message of the source locale stops the
 * generation before anything is written.
 * ==============================================================================
 */

'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const { load } = require('../helpers/memory-sandbox.cjs');
const { appPath } = require('../../../lib/paths.cjs');

const data = (...parts) => appPath('_shared', 'core', 'i18n', 'data', ...parts);

test('one missing message is enough to refuse a locale', () => {
	const order = JSON.parse(fs.readFileSync(data('locale_order.json'), 'utf8')).order;
	const code = order.find((name) => name !== 'en');
	const file = data('locales', `${code}.json`);
	const catalogue = JSON.parse(fs.readFileSync(file, 'utf8'));
	const key = Object.keys(catalogue).find((name) => name.startsWith('linux_shell.'));
	delete catalogue[key];
	assert.throws(
		() =>
			load('app/codegen-linux-shell-messages.cjs', {
				files: { [file]: JSON.stringify(catalogue) }
			}),
		(error) => error.message === `${code}.json lacks ${key}`
	);
});
