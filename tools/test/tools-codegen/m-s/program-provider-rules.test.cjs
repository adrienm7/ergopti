// tools/test/tools-codegen/m-s/program-provider-rules.test.cjs

/**
 * ==============================================================================
 * MODULE: Program Provider Rules Codegen Tests
 * DESCRIPTION:
 * The two readers carry the same rules in their own language, and a rule the two
 * languages would not read alike stops the build.
 * ==============================================================================
 */

'use strict';

const { expand: repoPath } = require('#paths');
const test = require('node:test');
const assert = require('node:assert/strict');
const path = require('node:path');
const { REPO } = require('../helpers/script-tree.cjs');

const { renderOutputs } = require(
	path.join(REPO, repoPath('{tools.codegen}'), 'actions', 'codegen-program-provider-rules.cjs')
);

const rules = ({ texts, counts, ...changes } = {}) => ({
	version: 1,
	texts: {
		provider_id: { first: 'a-z', rest: 'a-z_' },
		command: { first: 'A-Z.', rest: '0-9.-' },
		extension: { first: 'x', rest: 'yz' },
		...texts
	},
	counts: {
		folder_entries: 7,
		choices: 5,
		path_folders: 3,
		name_bytes: 11,
		arguments_bytes: 13,
		path_bytes: 17,
		...counts
	},
	ports: ['one', 'two'],
	...changes
});

test('both readers hold the rules, each with the anchors of its language', () => {
	const [lua, ahk] = renderOutputs(rules());
	assert.equal(path.basename(lua.path), 'program_provider_rules_data.lua');
	for (const text of [
		'provider_id = "^[a-z][a-z_]*$"',
		'command = "^[A-Z.][0-9.-]*$"',
		'extension = "^[x][yz]*$"',
		'folder_entries = 7',
		'choices = 5',
		'path_folders = 3',
		'name_bytes = 11',
		'arguments_bytes = 13',
		'path_bytes = 17',
		'ports = { "one", "two" }'
	])
		assert.ok(lua.content.includes(text), text);
	assert.equal(path.basename(ahk.path), 'program_provider_rules.ahk');
	assert.ok(ahk.content.startsWith('\ufeff; _generated/program_provider_rules.ahk\n'));
	for (const text of [
		'"provider_id", "^[a-z][a-z_]*\\z"',
		'"command", "^[A-Z.][0-9.-]*\\z"',
		'"extension", "^[x][yz]*\\z"',
		'Map("folder_entries", 7, "choices", 5, "path_folders", 3, "name_bytes", 11, "arguments_bytes", 13, "path_bytes", 17)',
		'["one", "two"]'
	])
		assert.ok(ahk.content.includes(text), text);
});

test('rules the two languages would not read alike are refused by name', () => {
	const characters = (set) => rules({ texts: { command: { first: set, rest: 'a-z' } } });
	const refused = [
		[rules({ version: 2 }), /version must be 1/],
		[rules({ texts: { extra: { first: 'a', rest: 'a' } } }), /texts must hold exactly/],
		[rules({ counts: { extra: 1 } }), /counts must hold exactly/],
		[{ version: 1 }, /texts must hold exactly/],
		...['', '^a', '%w', '\\d', 'a]', 'a-z-0', '-a', undefined].map((set) => [
			characters(set),
			/command needs « first » and « rest »/
		]),
		[rules({ texts: { command: { first: 'a' } } }), /command needs/],
		[rules({ counts: { choices: 0 } }), /choices must be a positive whole number/],
		[rules({ counts: { choices: 1.5 } }), /choices must be a positive whole number/],
		[rules({ ports: [] }), /ports must be a list of names/],
		[rules({ ports: ['one"'] }), /ports must be a list of names/],
		[rules({ ports: 'one' }), /ports must be a list of names/]
	];
	for (const [broken, reason] of refused) assert.throws(() => renderOutputs(broken), reason);
});
