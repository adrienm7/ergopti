// tools/test/mutation/lib/onboarding-page.cjs

/**
 * ==============================================================================
 * MODULE: Onboarding Wizard Page Helpers
 * DESCRIPTION:
 * What the configuration-page suites share: opening the wizard on one page and
 * building and reading its catalogue entries.
 * ==============================================================================
 */

'use strict';

const { snap, open, toPage } = require('./onboarding-dom.cjs');

/** Opens the wizard on one page's step. */
function on(definition, options = {}) {
	const page = open({ ...options, pages: [definition] });
	toPage(page);
	return page;
}

/** A label of one literal segment. */
const label = (text) => [{ text }];
/** A catalogue item that writes one path. */
const item = (path, extra) => ({
	path,
	value: true,
	default: false,
	label: label(path),
	...extra
});
/** What an element's children show. */
const kids = (page, id) => snap(page.el(id)).kids || [];

module.exports = { on, label, item, kids };
