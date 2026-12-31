// tools/test/test-commit-scopes.cjs

/**
 * ==============================================================================
 * MODULE: Commit Scope List Gate
 * DESCRIPTION:
 * Proves the closed commit scope list (the commit-scopes library) and its
 * projections:
 * 1. the list holds the root scopes, every module name and the transition
 *    scopes of the folders that exist, and nothing for a folder that is gone;
 * 2. a subject with an unknown scope, more than the maximum, an unsorted or
 *    repeated scope, or a space after a comma is refused; a subject without
 *    a scope, a merge or a revert subject passes;
 * 3. a module named like a root scope is refused;
 * 4. the commitlint configuration and the VS Code and Zed scope lists hold
 *    exactly the derived list (codegen-commit-scopes.cjs);
 * 5. the commit-msg hook, the pre-push hook and CI run the scope check.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const os = require('node:os');
const { spawnSync } = require('node:child_process');
const repoPaths = require('../lib/repo-paths.cjs');
const commitScopes = require('../lib/modules/commit-scopes.cjs');
const projections = require('../codegen/repository/codegen-commit-scopes.cjs');

// 1. Derivation on a planted tree.
const plantedPaths = {
	rel: (id) => ({ zz_site: 'zz/site', zz_gone: 'zz/gone', 'zz_lab.ui': 'zz/lab/ui' })[id],
	expand: (t) => t.replace('{zz_app}', 'zz/app')
};
const plantedFiles = [
	'zz/site/index.html',
	'zz/lab/ui/a.js',
	'zz/app/tap_hold/a.lua',
	'zz/app/_generated/x.lua',
	'zz/app/App Cloner.app/x',
	'zz/app/menu/m.toml'
];
const derived = commitScopes.deriveScopes({
	source: {
		root: ['ci', 'docs'],
		max_scopes: 3,
		transition: { paths: ['zz_site', 'zz_gone', 'zz_lab.ui'], areas: ['{zz_app}', '{zz_none}'] }
	},
	files: plantedFiles,
	registry: [{ name: 'menu' }, { name: 'zz-module' }],
	paths: plantedPaths
});
assert.deepEqual(derived.scopes, [
	'app',
	'ci',
	'docs',
	'menu',
	'tap-hold',
	'zz-lab',
	'zz-module',
	'zz-site'
]);
assert.deepEqual(derived.transition, ['app', 'tap-hold', 'zz-lab', 'zz-site']);
assert.deepEqual(derived.modules, ['menu', 'zz-module']);

// 3. A module cannot take a root scope's name.
assert.throws(
	() =>
		commitScopes.deriveScopes({
			source: { root: ['ci'], max_scopes: 3 },
			files: [],
			registry: [{ name: 'ci' }],
			paths: plantedPaths
		}),
	/takes the name of a root scope/
);

// 2. Subject rules.
const allowed = ['ci', 'docs', 'hotstrings', 'macos', 'windows'];
const check = (subject) => commitScopes.checkSubject(subject, allowed, 3);
assert.deepEqual(check('feat(ci,docs,hotstrings): add a gate'), []);
assert.deepEqual(check('fix(windows)!: drop a key'), []);
assert.deepEqual(check('chore: tidy'), []);
assert.deepEqual(check('Revert "fix(stuff): x"'), []);
assert.deepEqual(check("Merge branch 'dev'"), []);
assert.deepEqual(check('fix(stuff): x'), ['unknown scope « stuff »']);
assert.deepEqual(check('fix(docs,ci): x'), ['scopes must be in alphabetical order: (ci,docs)']);
assert.deepEqual(check('fix(ci,ci): x'), ['a scope is repeated']);
assert.deepEqual(check('fix(ci,docs,macos,windows): x'), ['4 scopes, at most 3']);
assert.match(check('fix(ci, docs): x')[0], /no space/);
assert.match(check('fix(): x')[0], /no space/);

// The real list holds the root scopes and the transition areas of today.
const real = commitScopes.deriveScopes();
const source = commitScopes.readSource();
for (const scope of source.root)
	assert.ok(real.scopes.includes(scope), `root scope ${scope} missing`);
for (const scope of real.scopes) assert.match(scope, commitScopes.SCOPE_PATTERN);
assert.deepEqual(real.scopes, [...real.scopes].sort());

// 4. The projections hold exactly the derived list.
const rendered = projections.renderCurrent();
for (const [key, rel] of Object.entries(projections.OUTPUTS))
	assert.deepEqual(
		projections.readJson(rel),
		rendered[key],
		`${rel} is stale: run npm run gen:commit-scopes`
	);
assert.deepEqual(
	projections.readJson(projections.OUTPUTS.commitlint).rules['scope-enum'][2],
	real.scopes
);

// 5. Every entry point runs the check: the commit identity gate (commit-msg hook
// and CI) for a pending message and a range, verify-change (pre-push) for a range.
const read = (rel) => fs.readFileSync(path.join(repoPaths.REPO_ROOT, rel), 'utf8');
const identity = read(repoPaths.rel('tools.lint', 'check-commit-identity.cjs'));
assert.equal(
	(identity.match(/commitScopes\.refuseSubjects\(/g) || []).length,
	2,
	'the commit identity gate checks the scopes of a pending message and of a range'
);
assert.match(
	read(repoPaths.rel('tools.test', 'verify-change.cjs')),
	/commitScopes\.refuseSubjects\(\s*commitScopes\.rangeSubjects\(range, execFileSync\)/,
	'verify-change checks the scopes of a pushed range'
);
assert.match(read('.husky/commit-msg'), /check-commit-identity\.cjs" --pending/);
assert.match(
	read(repoPaths.rel('github.workflows', 'ci.yml')),
	/check-commit-identity\.cjs --range/
);
assert.match(read('.husky/pre-push'), /run --silent verify -- "--range=/);
const refused = commitScopes.refuseSubjects([
	{ sha: 'abcdef0123456789', subject: 'fix(zz-nowhere): x' }
]);
assert.match(refused[0] || '', /^abcdef0123 « fix\(zz-nowhere\): x »: unknown scope/);

// 6. The command line a developer runs by hand.
const cli = require.resolve('../lint/check-commit-scopes.cjs');
const run = (...args) => {
	const result = spawnSync(process.execPath, [cli, ...args], { encoding: 'utf8' });
	return { status: result.status, stdout: result.stdout, stderr: result.stderr };
};
assert.deepEqual(run('--list'), { status: 0, stdout: `${real.scopes.join('\n')}\n`, stderr: '' });
const folder = fs.mkdtempSync(path.join(os.tmpdir(), 'commit-scopes-'));
try {
	const message = path.join(folder, 'MSG');
	fs.writeFileSync(message, '# fix(zz-comment): x\r\n\r\n  \r\nfix(ci): x\r\nfix(zz-body): y\r\n');
	assert.deepEqual(run('--pending', message), {
		status: 0,
		stdout: 'check-commit-scopes: OK (--pending, 1 commit(s)).\n',
		stderr: ''
	});
	fs.writeFileSync(message, '\n  \nfix(zz-nowhere): x\n');
	assert.deepEqual(run('--pending', message), {
		status: 1,
		stdout: '',
		stderr:
			'check-commit-scopes: refused.\n' +
			'  pending « fix(zz-nowhere): x »: unknown scope « zz-nowhere »\n' +
			`Allowed scopes (${real.scopes.length}): ${real.scopes.join(', ')}\n`
	});
	fs.writeFileSync(message, '# only a comment\n');
	const { pendingSubject } = require(cli);
	assert.equal(pendingSubject(message), '');
} finally {
	fs.rmSync(folder, { recursive: true, force: true });
}
assert.deepEqual(run('--range', 'HEAD..HEAD'), {
	status: 0,
	stdout: 'check-commit-scopes: OK (--range, 0 commit(s)).\n',
	stderr: ''
});
for (const args of [[], ['--pending'], ['--range'], ['--bogus', 'HEAD..HEAD']]) {
	const refused = run(...args);
	assert.equal(refused.status, 1, args.join(' '));
	assert.match(
		refused.stderr,
		/Error: usage: --list \| --pending <message-file> \| --range <base>\.\.<head>/
	);
}

console.log(
	`commit scopes: ok (${real.scopes.length} scopes: ${real.root.length} root, ${real.modules.length} modules, ${real.transition.length} transition)`
);
