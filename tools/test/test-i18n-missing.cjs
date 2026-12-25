// tools/test/test-i18n-missing.cjs

/**
 * ==============================================================================
 * MODULE: Missing Translations Report Gate
 * DESCRIPTION:
 * `npm run i18n:missing` (i18n-missing.cjs) is the translators'
 * work list, so each of its categories must find what it names: a key the
 * locale lacks, an empty value, a value still equal to English that the
 * allowlist does not cover or covers only until it is translated (what
 * new:locale-key writes: the report once called every locale complete right
 * after it). The planted catalogues prove each one; the real catalogue must
 * report every locale but English, and `--strict` must fail exactly when work
 * is left.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const path = require('node:path');
const { spawnSync } = require('node:child_process');
const report = require('../locale/i18n-missing.cjs');
const repoPaths = require('../lib/repo-paths.cjs');

const ROOT = repoPaths.REPO_ROOT;
const english = {
	'_meta.name': 'English',
	'a.absent': 'Absent',
	'a.empty': 'Empty',
	'a.same': 'Same',
	'a.pending': 'Pending',
	'a.brand': 'Ergopti',
	'a.count': '{n} files in %s',
	'a.done': 'Done'
};
const french = {
	'_meta.name': 'Français',
	'a.empty': '',
	'a.same': 'Same',
	'a.pending': 'Pending',
	'a.brand': 'Ergopti',
	'a.count': '{count} fichiers',
	'a.done': 'Fait'
};
const found = report.missingTranslations(
	new Map([
		['en', english],
		['fr', french]
	]),
	{
		'a.brand': { reason: 'brand-or-feature-name', locales: '*' },
		// What new:locale-key writes: the gate admits it, the translator must still see it.
		'a.pending': { reason: 'pending-translation', locales: ['fr'] }
	}
);
assert.deepEqual(found, {
	fr: {
		absent: ['a.absent'],
		empty: ['a.empty'],
		untranslated: ['a.same', 'a.pending']
	}
});
assert.throws(() => report.missingTranslations(new Map([['fr', french]]), {}), /no en catalogue/);

const { catalogues, allow } = report.readSources(ROOT);
const real = report.missingTranslations(catalogues, allow);
assert.deepEqual(Object.keys(real).sort(), [...catalogues.keys()].filter((c) => c !== 'en').sort());
const left = Object.values(real).reduce(
	(sum, f) => sum + report.CATEGORIES.reduce((n, c) => n + f[c].length, 0),
	0
);
const strict = spawnSync(
	process.execPath,
	[repoPaths.abs('tools', 'locale', 'i18n-missing.cjs'), '--strict'],
	{
		encoding: 'utf8'
	}
);
assert.equal(strict.status, left > 0 ? 1 : 0, strict.stderr);
const unknown = spawnSync(
	process.execPath,
	[repoPaths.abs('tools', 'locale', 'i18n-missing.cjs'), '--locale', 'xx'],
	{
		encoding: 'utf8'
	}
);
assert.equal(unknown.status, 2);
console.log(
	`i18n:missing: ok (3 categories proven, ${real ? Object.keys(real).length : 0} locales reported, ${left} value(s) left)`
);
