// tools/test/tools-codegen/h-l/handwriting-credits.test.cjs

/**
 * ==============================================================================
 * MODULE: Credits of the Handwriting Model
 * DESCRIPTION:
 * The writings the model learned from ask to be named. One list of the
 * handwriting package names them; the licenses page of the site and the
 * settings of the phones must each say the same.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const test = require('node:test');
const repoPaths = require('#paths');

const credits = JSON.parse(
	fs.readFileSync(repoPaths.abs('handwriting.package', 'catalog/common/credits.json'), 'utf8')
);
const settings = fs.readFileSync(
	repoPaths.abs('packages', 'features/touch-keyboard/catalog/common/settings/pages.json'),
	'utf8'
);
/** The help of the section of the writing area, the only one that tells its gestures. */
const help = settings
	.split('\n')
	.find((line) => line.includes('"help"') && line.includes('zigzag'));

test('every writing the model learned from is named where its license asks for it', () => {
	assert.ok(credits.length > 0 && help);
	for (const { name, authors, url, licence } of credits) {
		for (const language of ['en', 'fr']) {
			const page = fs.readFileSync(
				repoPaths.abs('site', `content/legal/${language}/licences.md`),
				'utf8'
			);
			const line = page.split('\n').find((one) => one.includes(`[${name}](${url})`));
			assert.ok(line?.endsWith(licence) && line.includes(authors), `${name} in ${language}`);
		}
		for (const said of [name, licence, ...authors.split(', ')])
			assert.ok(help.includes(said), `${said} in the settings`);
	}
});
