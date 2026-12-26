// tools/test/test-layout-licences.cjs

/**
 * ==============================================================================
 * MODULE: Every Layout Says Its Licence
 * DESCRIPTION:
 * The details of a layout name its licence beside its author, linked to its
 * official text, or say that none is known; an arrangement this repository
 * re-encoded says so. Read over the whole library, through the page's own code.
 *
 * ROOT CAUSE ENCODED:
 * 1. The page showed the author and the site only: a licence that asks to be
 *    named and to have changes stated (Optimot, CC BY-NC-SA 4.0) was not met.
 * 2. The licence lived in a sentence for developers. It now has an identifier,
 *    which must agree with that sentence.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');
const repoPaths = require('../lib/repo-paths.cjs');

const ANALYZER = repoPaths.abs('analyzer');
const read = (...segments) => fs.readFileSync(path.join(ANALYZER, ...segments), 'utf8');
const french = JSON.parse(
	fs.readFileSync(path.join(repoPaths.abs('i18n'), 'data', 'locales', 'fr.json'), 'utf8')
);

const holder = {};
vm.runInNewContext(read('_generated', 'analysis_data.js'), holder);
const DATA = holder.LAYOUT_ANALYSIS_DATA;
assert.ok(DATA.layouts.length > 800, 'the whole library is read');

const page = read('src', 'web', 'comparer_page.js');
const start = page.indexOf('\t\tfunction renderCredit(layout) {');
const body = page.slice(start, page.indexOf('\n\t\t}\n', start) + 5);
assert.ok(start > 0, 'the page has the credit writer');

/** What the page writes for a layout: the words, and the licence's address. */
function credit(layout) {
	const nodes = {};
	const element = () => {
		const node = { parts: [], append: (part) => node.parts.push(part) };
		Object.defineProperty(node, 'textContent', {
			set: (text) => (node.parts = text ? [text] : [])
		});
		return node;
	};
	const routed = [];
	const write = vm.runInNewContext(`(${body.trim()})`, {
		DATA,
		INFO: { routeLink: (link) => routed.push(link) },
		$: (id) => (nodes[id] ??= element()),
		el: (tag, className, text) => ({ tag, text }),
		t: (key, values = {}) =>
			Object.entries(values).reduce(
				(text, [name, value]) => text.replace(`{${name}}`, value),
				french[key]
			)
	});
	write(layout);
	const parts = nodes['la-details-licence'].parts;
	const link = parts.find((part) => part.tag === 'a');
	assert.ok(!link || routed.includes(link), 'the application opens the licence itself');
	return { text: parts.map((part) => part.text ?? part).join(''), href: link?.href };
}

const byId = (id) => DATA.layouts.find((layout) => layout.id === id);
for (const layout of DATA.layouts) {
	const { text, href } = credit(layout);
	assert.ok(text, `${layout.id} says something of its licence`);
	if (href) assert.match(href, /^https:\/\//, `${layout.id}: ${href}`);
	else assert.match(text, /^licence non précisée/, layout.id);
}
for (const id of ['optimot', 'optimot_fr'])
	assert.deepEqual(credit(byId(id)), {
		text: 'Licence CC BY-NC-SA 4.0 · disposition réencodée',
		href: 'https://creativecommons.org/licenses/by-nc-sa/4.0/legalcode'
	});
assert.equal(credit(byId('ergopti')).text, 'Licence MIT', 'made here, not re-encoded');
assert.equal(credit(byId('qwerty')).text, 'licence non précisée');
assert.equal(credit({ ...byId('qwerty'), origin: 'user' }).text, '', 'the visitor’s own layout');

// The identifier says what the sentence beside it says.
for (const [id, source] of Object.entries(DATA.library_sources)) {
	const stated = Object.values(DATA.licences).find(({ name }) =>
		source.licence.replaceAll('-', ' ').startsWith(name.replaceAll('-', ' '))
	);
	const known = DATA.licences[source.licence_id];
	if (stated) assert.equal(known, stated, `${id}: « ${source.licence} »`);
	else if (/^no license/.test(source.licence)) assert.equal(source.licence_id, null, id);
}
const used = new Set([
	...DATA.layouts.map((layout) => layout.licence),
	...Object.values(DATA.library_sources).map((source) => source.licence_id)
]);
assert.deepEqual(
	Object.keys(DATA.licences).filter((licence) => !used.has(licence)),
	[],
	'a licence no layout has'
);
console.log(`layout-licences: ${DATA.layouts.length} layouts say theirs.`);
