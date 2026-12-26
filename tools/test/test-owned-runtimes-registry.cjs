// tools/test/test-owned-runtimes-registry.cjs

/**
 * ==============================================================================
 * MODULE: Registry Of The Runtimes The Application Owns
 * DESCRIPTION:
 * What the registry refuses and the tables it draws, on a planted registry of a
 * few rows: each malformed row with its message, the counts of the headline,
 * the text of an OS table and the regions replaced in the document. The
 * committed registry is valid, so no refusal shows there.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const Registry = require('../lib/product/owned-runtimes.cjs');
const repoPaths = require('../lib/repo-paths.cjs');

const row = (changes) => ({
	os: 'macos',
	tool: 'curl',
	programs: ['curl'],
	used_for: 'downloads',
	today: 'system',
	current_class: 'system',
	version_needed: 'any',
	if_missing: 'fails',
	pin_possible: 'no',
	decision: 'keep',
	decision_text: 'SYS: kept',
	alternative: null,
	status: 'done',
	...changes
});
const registry = (rows, changes) => ({
	version: 1,
	decision_classes: { keep: { label: 'Kept' }, own: { label: 'Owned' } },
	current_classes: { system: 'x' },
	statuses: { done: { label: 'done' }, todo: { label: 'to do', follow_up: true } },
	rows,
	...changes
});

// ==============================
// ======= 1/ Refusals =======
// ==============================

const valid = registry([row(), row({ os: 'linux' }), row({ tool: 'git', programs: [] })]);
assert.equal(Registry.validate(valid), valid);
const swapped = Object.fromEntries(Object.entries(row()).reverse());
const { status: _status, ...short } = row();
const WHERE = 'row 0 (macos curl)';
const REFUSED = [
	[registry([row()], { version: 2 }), 'unsupported version 2'],
	...['decision_classes', 'current_classes', 'statuses'].flatMap((list) => [
		[registry([row()], { [list]: {} }), `"${list}" is empty`],
		[registry([row()], { [list]: undefined }), `"${list}" is empty`]
	]),
	[registry([]), '"rows" is empty'],
	[registry({ length: 1 }), '"rows" is empty'],
	...[swapped, short, { ...row(), more: 1 }].map((bad) => [
		registry([bad]),
		`${WHERE} keys must be os, tool, programs, used_for, today, current_class, version_needed, if_missing, pin_possible, decision, decision_text, alternative, status`
	]),
	[registry([row({ os: 'bsd' })]), 'row 0 (bsd curl) has an unknown os'],
	...[
		...['used_for', 'today', 'version_needed', 'if_missing', 'pin_possible', 'decision_text']
	].flatMap((key) =>
		['', ' ', 'a\nb', 3].map((value) => [
			registry([row({ [key]: value })]),
			`${WHERE} needs a one-line "${key}"`
		])
	),
	[registry([row({ tool: '' })]), 'row 0 (macos ) needs a one-line "tool"'],
	...['', 3, undefined].map((alternative) => [
		registry([row({ alternative })]),
		`${WHERE} "alternative" is a non-empty string or null`
	]),
	...['curl', ['curl', ''], ['curl', 3]].map((programs) => [
		registry([row({ programs })]),
		`${WHERE} "programs" must list program names`
	]),
	[registry([row({ current_class: 'x' })]), `${WHERE} has an unknown current_class`],
	[registry([row({ decision: 'x' })]), `${WHERE} has an unknown decision`],
	[registry([row({ status: 'x' })]), `${WHERE} has an unknown status`],
	[registry([row(), row({ tool: 'git' }), row()]), 'row 2 (macos curl) is listed twice']
];
for (const [data, message] of REFUSED)
	assert.throws(
		() => Registry.validate(data),
		(error) => {
			assert.equal(error.message.replace(/^\S+\/owned_runtimes\.json: /, ''), message);
			return true;
		}
	);
assert.ok(Registry.load().rows.length > 0);
assert.deepEqual([...Registry.REGIONS], ['headline', 'macos', 'linux', 'windows']);

// ==============================
// ======= 2/ Tables =======
// ==============================

const drawn = registry([
	row(),
	row({ tool: 'a|b', status: 'todo' }),
	row({ tool: 'git', decision: 'own' }),
	row({ os: 'linux', alternative: 'wget' }),
	row({ os: 'windows', tool: 'x', status: 'todo' })
]);
const cells = (region, data = drawn) =>
	Registry.render(data, region)
		.split('\n')
		.map((line) => line.split(' | ').map((cell) => cell.replace(/^\| |\s*\|$/g, '').trim()));
const [title, rule, ...counts] = cells('headline');
assert.deepEqual(title, [
	'Table rows (a row can group several OS tools)',
	'macOS',
	'Linux',
	'Windows',
	'Total'
]);
assert.ok(rule.every((cell) => /^-{3,}$/.test(cell)));
assert.deepEqual(counts, [
	['Rows inventoried', '3', '1', '1', '5'],
	['Kept, done', '1', '1', '0', '2'],
	['Kept, to do', '1', '0', '1', '2'],
	['Owned, done', '1', '0', '0', '1'],
	['Rows with work left (any class)', '1', '0', '1', '2']
]);
const [heads, , ...linux] = cells('linux');
assert.deepEqual(heads, [
	'Tool',
	'Used for (source)',
	'Today',
	'Class today',
	'Version needed',
	'If missing or wrong',
	'Pin possible?',
	'Decision',
	'State'
]);
assert.deepEqual(linux, [
	[
		'curl',
		'downloads',
		'system',
		'system',
		'any',
		'fails',
		'no',
		'SYS: kept (alternative noted: wget)',
		'done'
	]
]);
const macos = Registry.render(drawn, 'macos').split('\n');
assert.equal(macos.length, 5);
assert.equal(new Set(macos.map((line) => line.length)).size, 1, 'the columns are aligned');
assert.ok(macos[3].startsWith('| a\\|b |'), 'a pipe stays inside its cell');
assert.ok(macos[2].startsWith('| curl |'), 'a column is as wide as its longest cell');
const narrow = registry([row({ os: 'macos' }), row({ os: 'linux' }), row({ os: 'windows' })]);
assert.ok(
	Registry.render(narrow, 'headline').split('\n')[0].endsWith('| Total |'),
	'or as wide as its title'
);
const follow = { done: { label: 'done' } };
assert.throws(() => Registry.render(registry([row()], { statuses: follow }), 'headline'), {
	message: /: no status is marked "follow_up": true$/
});
assert.throws(() => Registry.render(registry([row()]), 'linux'), { message: /: no linux row$/ });
assert.throws(() => Registry.render(drawn, 'bsd'), {
	message: 'unknown owned-runtimes region "bsd"'
});

// ==============================
// ======= 3/ The document =======
// ==============================

const GENERATOR = repoPaths.rel('tools.codegen', 'network/codegen-owned-runtimes.cjs');
const begin = (region) => `<!-- BEGIN GENERATED ${region}: ${GENERATOR}; do not edit -->\n`;
const end = (region) => `\n<!-- END GENERATED ${region} -->`;
const documentWith = (body) =>
	[
		'Intro.',
		...Registry.REGIONS.map((region) => begin(region) + body(region) + end(region)),
		'Outro.'
	].join('\n\n');
const before = documentWith(() => 'stale');
const after = documentWith((region) => `\n${Registry.render(drawn, region)}\n`);
assert.equal(Registry.splice(before, drawn), after);
assert.equal(Registry.splice(after, drawn), after, 'a fresh document does not move');
const refused = (doc, message) =>
	assert.throws(
		() => Registry.splice(doc, drawn),
		(error) => error.message.endsWith(`owned-runtimes.md ${message}`)
	);
refused(before.replace(begin('linux'), ''), 'must hold one "linux" begin marker');
refused(before + begin('headline'), 'must hold one "headline" begin marker');
refused(before.replace(end('windows'), ''), 'has no "windows" end marker');
refused(
	`${end('headline')}\n${before.replace(end('headline'), '')}`,
	'has no "headline" end marker'
);
assert.equal(
	Registry.splice(
		begin('headline').repeat(1) + before.slice(before.indexOf('stale')),
		drawn
	).startsWith(begin('headline')),
	true,
	'a marker may open the document'
);
const { current, next } = Registry.generate();
assert.equal(next, Registry.splice(current, Registry.load()));

console.log('owned runtimes registry: ok');
