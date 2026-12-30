// tools/test/tools-codegen/m-s/onboarding-catalogue-bare.test.cjs

/**
 * ==============================================================================
 * MODULE: Onboarding Catalogue From Bare Sources
 * DESCRIPTION:
 * Leaves out of the sources each table the wizard can do without, and expects the
 * page with less in it; without a page, the message that names it.
 *
 * ROOT CAUSE ENCODED:
 * A preset or a language pack may be removed one day. The wizard of every system
 * is built from one run, so a missing optional table must not stop them all.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const test = require('node:test');
const { build, pageOf, itemsOf } = require('../helpers/onboarding-catalogue-fixture.cjs');
const { fixture } = require('../helpers/onboarding-fixture.cjs');

const DRIVERS = ['windows', 'macos', 'linux'];
const paths = (catalogue, driver, id) =>
	itemsOf(pageOf(catalogue, driver, id).groups).map((item) => item.path);

/** The switches of the hotstring page, once these sources are changed. */
const hotstrings = (driver, change) => paths(build(change), driver, 'hotstrings');
/** Leaves out of the features the hotstring groups no file describes any more. */
const without = (data, names) => {
	const { manifest } = data;
	manifest.entries = manifest.entries.filter(
		(entry) => !names.some((name) => `${entry.path_prefix}.`.includes(`.${name}.`))
	);
	manifest.sections.hotstrings.subsections = manifest.sections.hotstrings.subsections.filter(
		(name) => !names.includes(name)
	);
};

test('a system without any tap-hold preset is named, whichever table lacks it', () => {
	const refusal = (system) => ({
		message: `onboarding page tap_holds recommends no tap-hold key on ${system}`
	});
	assert.throws(() => build((d) => delete d.defaults.tap_hold.keys), refusal('ahk'));
	assert.throws(() => build((d) => delete d.defaults.hs_tap_hold), refusal('hs'));
});

test('without a language pack, the page keeps the hotstrings of every language', () => {
	for (const driver of DRIVERS) {
		const all = hotstrings(driver);
		const left = hotstrings(driver, (d) => {
			delete d.hotstrings.index.languages;
			without(d, ['frenchrolls']);
		});
		assert.ok(all.some((one) => one.includes('.frenchrolls.')));
		assert.deepEqual(
			left,
			all.filter((one) => !one.includes('.frenchrolls.'))
		);
	}
});

test('an extension that binds no file adds no hotstring', () => {
	const [group] = Object.keys(fixture().hotstrings.extension.extension.hotstring_bindings);
	const gone = [group, 'repeats'];
	for (const driver of DRIVERS) {
		const all = hotstrings(driver);
		const left = hotstrings(driver, (d) => {
			d.hotstrings.extension = { extension: {} };
			d.hotstrings.autocorrection._meta.sections_order = ['names', '-', 'errors'];
			without(d, gone);
		});
		const stays = (one) => !gone.some((name) => one.includes(`.${name}.`));
		assert.ok(!all.every(stays));
		assert.deepEqual(left, all.filter(stays));
	}
});

test('without a page, the first one of the order is asked for by its name', () => {
	assert.throws(() => build((d) => delete d.manifest.onboarding.pages), {
		message: '[onboarding.pages.shortcuts] is missing'
	});
});
