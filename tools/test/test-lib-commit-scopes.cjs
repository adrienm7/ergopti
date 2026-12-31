// tools/test/test-lib-commit-scopes.cjs

/**
 * ==============================================================================
 * MODULE: Commit Scope Rules Test
 * DESCRIPTION:
 * Derives the scope list of planted repositories and reads planted histories:
 * the source refused field by field, the folders that name a scope, and the
 * subjects a revision range yields.
 *
 * ROOT CAUSE ENCODED:
 * The scope test reads this repository's own valid source, so no refusal of an
 * invalid one and no reading of a real Git log was ever exercised.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { REPO_ROOT } = require('../lib/repo-paths.cjs');
const scopes = require('../lib/modules/commit-scopes.cjs');

assert.ok(fs.statSync(path.join(REPO_ROOT, scopes.SOURCE_REL)).isFile(), 'the source is a file');

const root = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-scopes-'));
const read = (source) => {
	const file = path.join(root, scopes.SOURCE_REL);
	fs.mkdirSync(path.dirname(file), { recursive: true });
	fs.writeFileSync(file, JSON.stringify(source));
	return scopes.readSource(root);
};
try {
	const valid = { schema: 1, root: ['ci', 'docs-site'], max_scopes: 1 };
	assert.deepEqual(read(valid), valid, 'one scope at most is a valid bound');
	for (const [change, said] of [
		[{ schema: 2 }, /schema 2/],
		[{ root: 'ci' }, /root must/],
		[{ root: undefined }, /root must/],
		[{ root: ['ci', 'Docs'] }, /root must/],
		[{ max_scopes: 0 }, /max_scopes must/],
		[{ max_scopes: 1.5 }, /max_scopes must/],
		[{ max_scopes: '3' }, /max_scopes must/]
	])
		assert.throws(
			() => read({ ...valid, ...change }),
			(error) => said.test(error.message) && error.message.startsWith(scopes.SOURCE_REL),
			JSON.stringify(change)
		);
} finally {
	fs.rmSync(root, { recursive: true, force: true });
}

for (const [folder, scope] of [
	['Tap_Hold', 'tap-hold'],
	['a_b_c', 'a-b-c'],
	['i18n', 'i18n'],
	['_private', null],
	['.github', null],
	['shared_', null],
	['.', null],
	['2fa', null],
	['with space', null]
])
	assert.equal(scopes.folderScope(folder), scope, folder);

const known = (table, id) => {
	assert.ok(Object.hasOwn(table, id), `${id} was asked although nothing names it`);
	return table[id];
};
const paths = {
	rel: (id) =>
		known(
			{ 'studio.pages': 'apps/studio', zoo: 'apps/zoo', gone: 'apps/gone', '_x.y': 'apps/x' },
			id
		),
	expand: (template) => known({ '{app}': 'apps/app', '{gone}': 'apps/gone' }, template)
};
const files = [
	'apps/zoo/a',
	'apps/studio/a.js',
	'apps/app/tap_hold/x.ahk',
	'apps/app/_private/y.lua',
	'apps/x/z'
];
const transition = (block) => [...scopes.transitionScopes(block, files, paths)].sort();
assert.deepEqual(transition({ paths: ['studio.pages', 'gone'] }), ['studio']);
assert.deepEqual(transition({ areas: ['{app}', '{gone}'] }), ['app', 'tap-hold']);
assert.deepEqual(transition({}), []);
assert.throws(() => transition({ paths: ['_x.y'] }), /« _x\.y »/);

const list = scopes.deriveScopes({
	source: {
		root: ['site', 'ci'],
		max_scopes: 2,
		transition: { paths: ['zoo', 'studio.pages'], areas: ['{app}'] }
	},
	files,
	registry: [{ name: 'planted' }, { name: 'app' }],
	paths
});
assert.deepEqual(list, {
	scopes: ['app', 'ci', 'planted', 'site', 'studio', 'tap-hold', 'zoo'],
	root: ['ci', 'site'],
	modules: ['planted', 'app'],
	transition: ['studio', 'tap-hold', 'zoo'],
	maxScopes: 2
});
assert.deepEqual(
	scopes.deriveScopes({ source: { root: ['ci'], max_scopes: 1 }, files, registry: [], paths })
		.scopes,
	['ci'],
	'without a transition block, no folder names a scope'
);
assert.throws(
	() =>
		scopes.deriveScopes({
			source: { root: ['ci'], max_scopes: 1 },
			files,
			registry: [{ name: 'ci' }],
			paths
		}),
	/« ci »/
);

for (const [subject, said] of [
	['fix(ci): x', []],
	['fix(ci)!: x', []],
	['fix: x', []],
	['fix!: x', []],
	["Merge branch 'dev'", []],
	['Revert "fix(nope): x"', []],
	['fix(ci,site): x', []],
	['fix(nope): x', ['unknown scope « nope »']],
	['fix(nope)!: x', ['unknown scope « nope »']],
	['fix(ci,ci): x', ['a scope is repeated']],
	['fix(site,ci): x', ['scopes must be in alphabetical order: (ci,site)']],
	['fix(app,ci,site): x', ['3 scopes, at most 2']],
	['fix(ci, site): x', ['« ci, site »: separate scopes with a comma and no space']],
	['fix(): x', ['« »: separate scopes with a comma and no space'.replace('« »', '«  »')]]
])
	assert.deepEqual(scopes.checkSubject(subject, list.scopes, 2), said, subject);

// A range is read from Git as one hash and one subject per line.
let asked;
const commits = scopes.rangeSubjects('base..head', (...call) => {
	asked = call;
	return '0123456789abcdef\x1ffix(nope): one\nnoise without a separator\nfedcba9876543210\x1ffix(ci): two\n';
});
assert.deepEqual(commits, [
	{ sha: '0123456789abcdef', subject: 'fix(nope): one' },
	{ sha: 'fedcba9876543210', subject: 'fix(ci): two' }
]);
const [command, args, options] = asked;
assert.equal(command, 'git');
assert.deepEqual(args, ['log', '--format=%H%x1f%s', 'base..head']);
assert.equal(options.cwd, REPO_ROOT);
assert.equal(options.encoding, 'utf8', 'the log is text, not bytes');
assert.ok(options.maxBuffer >= 64 * 1024 * 1024, 'the log of a long history fits');

assert.deepEqual(scopes.refuseSubjects(commits, list), [
	'0123456789 « fix(nope): one »: unknown scope « nope »'
]);
const [first] = commits;
assert.deepEqual(scopes.refuseSubjects([{ ...first, subject: 'fix(planted): one' }], list), []);
assert.equal(
	scopes.refuseSubjects([{ ...first, subject: 'fix(no-such-scope): one' }]).length,
	1,
	"without a list, the repository's own is derived"
);
// The list is derived only when there is a commit to check.
const deriving = Object.defineProperty({}, 'scopes', {
	get() {
		throw new Error('the scope list was read for no commit');
	}
});
assert.deepEqual(scopes.refuseSubjects([], deriving), []);
console.log('[OK] commit scope rules: sources, folders and histories are read as declared.');
