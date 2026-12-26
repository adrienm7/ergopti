// tools/test/tools-codegen/h-l/locale-tables-edges.test.cjs

/**
 * ==============================================================================
 * MODULE: Locale Table Codegen Edges
 * DESCRIPTION:
 * One locale alone out of step between the two shared files already stops the
 * run, and each written file is named from the repository root.
 * ==============================================================================
 */

'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const path = require('node:path');
const { REPO_ROOT } = require('#paths');
const { load } = require('../helpers/memory-sandbox.cjs');
const { shared, appPath } = require('../../../lib/paths.cjs');

const ORDER = shared('core', 'i18n', 'data', 'locale_order.json');
const NAMES = shared('core', 'i18n', 'data', 'locale_names.json');

function generate(order, locales) {
	return load('app/codegen-locale-tables.cjs', {
		files: { [ORDER]: JSON.stringify({ order }), [NAMES]: JSON.stringify({ locales }) }
	});
}

const LOCALES = { fr: { name: 'Français', flag: 'f' }, ja: { name: '日本語', flag: 'j' } };

test('a single ordered locale without a name is refused', () => {
	const run = generate(['fr', 'ja', 'de'], LOCALES);
	assert.equal(run.exit, 1);
	assert.equal(run.writes.size, 0);
});

test('a single named locale outside the order is refused', () => {
	const run = generate(['fr'], LOCALES);
	assert.equal(run.exit, 1);
	assert.equal(run.writes.size, 0);
});

test('the written files are listed relative to the repository, with forward slashes', () => {
	const run = generate(['fr', 'ja'], LOCALES);
	const expected = ['macos', 'linux', 'windows'].map((os) => {
		const file = appPath(`${os}/_generated/locale_table.${os === 'windows' ? 'ahk' : 'lua'}`);
		return `  wrote ${path.relative(REPO_ROOT, file).split(path.sep).join('/')}`;
	});
	assert.deepEqual(run.logs.slice(0, 3), expected);
});
