// tools/test/tools-codegen/helpers/onboarding-catalogue-fixture.cjs

/**
 * ==============================================================================
 * MODULE: Onboarding Catalogue Codegen Behaviour
 * DESCRIPTION:
 * What the first-run wizard data promises: the pages, items, labels and controls
 * each platform gets from a declaration, and the refusal of every declaration
 * that would ship a broken page. A copy of the generator runs on a synthetic
 * project in a temporary folder.
 * ==============================================================================
 */

'use strict';

const { pages, feature, control, magic } = require('./onboarding-catalogue-mutators.cjs');

const { expand: repoPath } = require('#paths');
const test = require('node:test');
const { makeTree } = require('./script-tree-glossary.cjs');
const { SHARED, fixture, writeFixture, entry, setting } = require('./onboarding-fixture.cjs');

const SCRIPT = `${repoPath('{tools.codegen}')}/settings/codegen-onboarding-catalogue.cjs`;

const tree = makeTree([SCRIPT, `${SHARED}/layouts/data/keycodes/key_names.json`]);

test.after(() => tree.remove());

writeFixture(tree, fixture());

const generator = tree.require(SCRIPT);

function build(mutate) {
	const data = fixture();
	if (mutate) mutate(data);
	writeFixture(tree, data);
	return generator.buildCatalogue();
}

const pageOf = (catalogue, driver, id) =>
	catalogue.platforms[driver].pages.find((page) => page.id === id);

function itemsOf(groups) {
	return groups.flatMap((group) => [...(group.items || []), ...itemsOf(group.groups || [])]);
}

const itemOf = (catalogue, driver, id, itemPath) =>
	itemsOf(pageOf(catalogue, driver, id).groups).find((item) => item.path === itemPath);

const k = (key) => ({ key });

const PLUS = { text: ' + ' };

// ======================================
// ======================================
// ======= 1/ Controls ==================
// ======================================
// ======================================

const controlsOf = (catalogue, driver) =>
	Object.fromEntries(pageOf(catalogue, driver, 'privacy').controls.map((c) => [c.id, c]));

// ======================================
// ======================================
// ======= 2/ Refusals ==================
// ======================================
// ======================================

const REFUSALS = [
	...require('./onboarding-catalogue-refusals-1.cjs').REFUSALS,
	...require('./onboarding-catalogue-refusals-2.cjs').REFUSALS
];

module.exports = {
	SCRIPT,
	tree,
	generator,
	build,
	pageOf,
	itemsOf,
	itemOf,
	k,
	PLUS,
	controlsOf,
	REFUSALS
};
