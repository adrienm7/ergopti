// tools/test/test-lib-competitors-readme.cjs

/**
 * ==============================================================================
 * MODULE: Competitors README Section Test
 * DESCRIPTION:
 * Renders the section of a planted module line by line, in English and with the
 * words of another language, and replaces it between its markers only.
 *
 * ROOT CAUSE ENCODED:
 * The gate compares the READMEs with this same renderer, so a line it lost was
 * lost on both sides and stayed green.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const repoPaths = require('../lib/repo-paths.cjs');
const section = require('../lib/site/competitors/competitors-readme.cjs');
const PACKAGES = repoPaths.rel('packages');

const URL_OF = 'https://planted.example.org/';
const full = {
	name: 'Full',
	url: URL_OF,
	version: 'Full 2.1',
	checked: '2026-12-21',
	platforms: ['macos', 'firmware'],
	licence: 'open-source',
	price: 'free',
	references: [
		{ label: 'Manual', url: `${URL_OF}manual`, why: 'Its limits.' },
		{ label: 'Log', url: `${URL_OF}log` }
	]
};
const bare = { ...full, name: 'Bare', version: 'Bare 1', platforms: ['web'] };
for (const key of ['licence', 'price', 'references']) delete bare[key];
const byId = new Map([
	['full', full],
	['bare', bare]
]);
// From an application's folder up to the root.
const UP = '../'.repeat(2);
const compared = {
	dir: 'apps/beta',
	file: {
		competitors: [
			{
				id: 'full',
				summary: 'Close to ours.',
				product_ref: `${PACKAGES}/features/alpha`,
				better: ['Small.', 'Fast.'],
				taken: [{ what: 'Its menu', ref: 'branch:menu:two' }],
				differences: ['Opens on a key.'],
				notes: 'Read in English.'
			},
			{ id: 'bare', better: [], taken: [], differences: [] }
		]
	}
};
const lines = (words) => {
	const all = section.renderReadmeSection(compared, byId, words).split('\n');
	assert.equal(all[0], section.README_BEGIN);
	assert.equal(all.at(-1), section.README_END);
	assert.deepEqual([all[1], all.at(-2)], ['', ''], 'Markdown needs an empty line at each marker');
	return all.slice(2, -2);
};

const english = lines();
const facts = english.indexOf('') + 1;
const command = /^run `node (.+)`\.$/.exec(english[facts - 2]);
assert.ok(
	fs.statSync(path.join(repoPaths.REPO_ROOT, command[1])).isFile(),
	'the introduction names the generator'
);
assert.equal(section.REGENERATE, `node ${command[1]}`);
assert.match(english[0], /\[competitors\.json\]\(competitors\.json\)/);
assert.deepEqual(english.slice(facts), [
	`- **[Full](${URL_OF})**, compared with Full 2.1 on 2026-12-21 (macOS, keyboard firmware; open-source, free).`,
	'  - Close to ours.',
	`  Shared facts: [${PACKAGES}/features/alpha](${UP}${PACKAGES}/features/alpha/competitors.json).`,
	`  - [Manual](${URL_OF}manual): Its limits.`,
	`  - [Log](${URL_OF}log)`,
	'  - Does better: Small.',
	'  - Does better: Fast.',
	'  - Taken: Its menu (branch menu:two)',
	'  - Deliberate difference: Opens on a key.',
	'  - Read in English.',
	`- **[Bare](${URL_OF})**, compared with Bare 1 on 2026-12-21 (web; license not stated).`
]);

const other = lines({
	intro: 'INTRO',
	compared: (version, day) => `C(${version}|${day})`,
	platforms: { macos: 'P-MAC', firmware: 'P-FW', web: 'P-WEB' },
	licences: { 'open-source': 'L-OPEN' },
	noLicence: 'L-NONE',
	shared: 'SHARED',
	better: 'BETTER',
	taken: 'TAKEN',
	difference: 'DIFF',
	colon: '~',
	semicolon: '|',
	say: (text) => `<${text}>`
});
assert.deepEqual(other, [
	'INTRO',
	'',
	`- **[Full](${URL_OF})**, C(<Full 2.1>|2026-12-21) (P-MAC, P-FW| L-OPEN, <free>).`,
	'  - <Close to ours.>',
	`  SHARED [${PACKAGES}/features/alpha](${UP}${PACKAGES}/features/alpha/competitors.json).`,
	`  - [<Manual>](${URL_OF}manual)~ <Its limits.>`,
	`  - [<Log>](${URL_OF}log)`,
	'  - BETTER <Small.>',
	'  - BETTER <Fast.>',
	'  - TAKEN <Its menu> (branch menu:two)',
	'  - DIFF <Opens on a key.>',
	'  - <Read in English.>',
	`- **[Bare](${URL_OF})**, C(<Bare 1>|2026-12-21) (P-WEB| L-NONE).`
]);

assert.throws(
	() =>
		section.renderReadmeSection(
			compared,
			new Map([...byId, ['full', { ...full, platforms: ['beos'] }]])
		),
	/« beos » has no display name/
);

const { README_BEGIN: begin, README_END: end } = section;
assert.equal(section.replaceReadmeSection(`a\n${begin}old${end}\nb`, '$& new'), 'a\n$& new\nb');
assert.equal(section.replaceReadmeSection(`${begin}${end}`, 'new'), 'new', 'at the very start');
for (const readme of [
	'none',
	begin,
	end,
	`${end} ${begin}`,
	`${begin} ${begin} ${end}`,
	`${begin} ${end} ${begin}`,
	`${begin} ${end} ${end}`
])
	assert.throws(
		() => section.replaceReadmeSection(readme, 'new'),
		(error) => error.message.includes(begin) && error.message.includes(end),
		readme
	);
console.log('[OK] competitors README section: every line of it, in two languages.');
