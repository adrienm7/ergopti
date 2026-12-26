// tools/test/tools-codegen/m-s/proxy-precedence.test.cjs

/**
 * ==============================================================================
 * MODULE: Proxy Precedence Projection Behaviour Tests
 * DESCRIPTION:
 * Projects fixture policies into shell text and runs the result, so precedence
 * and the relay inventory are judged by what bash expands.
 * ==============================================================================
 */

'use strict';

const { expand: repoPath } = require('#paths');
const test = require('node:test');
const { bashExecutable } = require('../../../lib/host/git-bash.cjs');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const { execFileSync } = require('node:child_process');
const { REPO, withTree, runScript, read, put } = require('../helpers/script-tree.cjs');

const SCRIPT = `${repoPath('{tools.codegen}')}/network/codegen-proxy-precedence.cjs`;
const { project, generate, nested, flat, SOURCE, SCRIPTS } = require(path.join(REPO, SCRIPT));

// ==========================================
// ==========================================
// ======= 1/ Fixtures =====================
// ==========================================
// ==========================================

const POLICY = {
	environment_precedence: { https: ['all_proxy', 'HTTPS_PROXY', 'https_proxy'] },
	system_lookup_environment_exclusions: ['no_proxy', 'ftp_proxy']
};

const OLD_NESTED = '${https_proxy:-${HTTPS_PROXY:-${all_proxy:-}}}';
const OLD_FLAT = '${HTTPS_PROXY:-}${https_proxy:-}${HTTP_PROXY:-}${http_proxy:-}';
const NEW_NESTED = '${all_proxy:-${HTTPS_PROXY:-${https_proxy:-}}}';
const NEW_FLAT = '${no_proxy:-}${ftp_proxy:-}';

const shellText = (nestedPart, flatPart) =>
	`p="${nestedPart}"\n[ -n "${flatPart}" ] && any=1\nq="${nestedPart}"\n[ -n "${flatPart}" ]\n`;

/** What bash expands an expression to under an environment of proxy names only. */
const expand = (expression, env) =>
	execFileSync(bashExecutable(), ['-c', `printf %s "${expression}"`], {
		encoding: 'utf8',
		env: { PATH: process.env.PATH, ...env }
	});

// ==========================================
// ==========================================
// ======= 2/ Rendering ====================
// ==========================================
// ==========================================

test('the nested expansion takes the first set name in policy order', () => {
	const names = ['a_proxy', 'b_proxy', 'c_proxy'];
	const expression = nested(names);
	assert.equal(expression, '${a_proxy:-${b_proxy:-${c_proxy:-}}}');
	assert.equal(expand(expression, { a_proxy: '1', b_proxy: '2', c_proxy: '3' }), '1');
	assert.equal(expand(expression, { a_proxy: '', b_proxy: '2', c_proxy: '3' }), '2');
	assert.equal(expand(expression, { c_proxy: '3' }), '3');
	assert.equal(expand(expression, {}), '');
});

test('the inventory concatenates every set name', () => {
	assert.equal(flat(['a', 'B_x']), '${a:-}${B_x:-}');
	assert.equal(expand(flat(['a_proxy', 'b_proxy']), { a_proxy: '1', b_proxy: '2' }), '12');
});

test('both expansions of a script are rewritten everywhere, nothing else', () => {
	assert.equal(project(shellText(OLD_NESTED, OLD_FLAT), POLICY), shellText(NEW_NESTED, NEW_FLAT));
	// Already projected text of the real names is stable.
	assert.equal(project('echo $HOME', POLICY), 'echo $HOME');
});

test('expansions that are not the https precedence or the inventory are left alone', () => {
	for (const text of [
		'${http_proxy:-${HTTP_PROXY:-${all_proxy:-}}}',
		'${https_proxy:-${HTTPS_PROXY:-}}',
		'${https_proxy:-${all_proxy:-}}',
		'${HTTPS_PROXY:-${all_proxy:-}}',
		'${HTTPS_PROXY:-}${https_proxy:-}${HTTP_PROXY:-}${ftp_proxy:-}',
		'${HTTPS_PROXY:-}${https_proxy:-}${HTTP_PROXY:-}'
	])
		assert.equal(project(text, POLICY), text, text);
});

for (const [name, change, message] of [
	['a missing precedence', (p) => delete p.environment_precedence, 'distinct arrays'],
	['missing exclusions', (p) => delete p.system_lookup_environment_exclusions, 'distinct arrays'],
	['a list that is a string', (p) => (p.environment_precedence.https = 'ab'), 'distinct arrays'],
	['a single name', (p) => (p.environment_precedence.https = ['a']), 'distinct arrays'],
	['a repeated name', (p) => (p.environment_precedence.https = ['a', 'a']), 'distinct arrays'],
	['a name with a space', (p) => (p.environment_precedence.https = ['a b', 'c']), 'identifiers'],
	['a name led by a digit', (p) => (p.environment_precedence.https = ['1a', 'c']), 'identifiers'],
	['a command in a name', (p) => (p.environment_precedence.https = ['a', 'c}$(x)']), 'identifiers'],
	['a numeric name', (p) => (p.system_lookup_environment_exclusions = ['a', 5]), 'identifiers'],
	// null and true spell valid identifiers once coerced to text.
	['a null name', (p) => (p.system_lookup_environment_exclusions = ['a', null]), 'identifiers'],
	['a boolean name', (p) => (p.environment_precedence.https = [true, 'a']), 'identifiers']
]) {
	test(`${name} is refused`, () => {
		const policy = JSON.parse(JSON.stringify(POLICY));
		change(policy);
		assert.throws(
			() => project('', policy),
			(error) => error instanceof TypeError && error.message.includes(message)
		);
	});
}

test('no policy at all is refused', () => {
	assert.throws(() => project('', undefined), /distinct arrays/);
	assert.throws(() => project('', null), /distinct arrays/);
});

// ==========================================
// ==========================================
// ======= 3/ Generation ===================
// ==========================================
// ==========================================

const tree = (script) => ({
	files: { [SOURCE]: JSON.stringify(POLICY), [SCRIPTS[0]]: script }
});

test('generate rewrites the listed script and then checks clean', () => {
	withTree(tree(shellText(OLD_NESTED, OLD_FLAT)), (root) => {
		assert.throws(() => generate(root, { check: true }), {
			message: `${SCRIPTS[0]} drifted from ${SOURCE}.`
		});
		assert.equal(read(root, SCRIPTS[0]), shellText(OLD_NESTED, OLD_FLAT), 'a check writes nothing');
		const expected = shellText(NEW_NESTED, NEW_FLAT);
		assert.deepEqual(generate(root), { [SCRIPTS[0]]: expected });
		assert.equal(read(root, SCRIPTS[0]), expected);
		// The projected precedence no longer starts with https_proxy; it is still recognised.
		assert.deepEqual(generate(root, { check: true }), { [SCRIPTS[0]]: expected });
		assert.deepEqual(generate(root), { [SCRIPTS[0]]: expected });
	});
});

test('a listed script that spells no precedence fails loudly, on every call', () => {
	withTree(tree('echo ${https_proxy:-}\n'), (root) => {
		for (let i = 0; i < 2; i++)
			assert.throws(() => generate(root), {
				message: `${SCRIPTS[0]} spells no proxy precedence to project.`
			});
	});
});

test('the command line writes, or only verifies with --check', () => {
	withTree({ copy: [SCRIPT], ...tree(shellText(OLD_NESTED, OLD_FLAT)) }, (root) => {
		const check = runScript(root, SCRIPT, ['--check']);
		assert.notEqual(check.status, 0);
		assert.match(check.stderr, /drifted from/);
		assert.equal(read(root, SCRIPTS[0]), shellText(OLD_NESTED, OLD_FLAT));
		assert.equal(runScript(root, SCRIPT).status, 0);
		assert.equal(read(root, SCRIPTS[0]), shellText(NEW_NESTED, NEW_FLAT));
		assert.equal(runScript(root, SCRIPT, ['--check']).status, 0);
		put(root, 'load.cjs', `require('./${SCRIPT}');\n`);
		put(root, SCRIPTS[0], shellText(OLD_NESTED, OLD_FLAT));
		assert.equal(runScript(root, 'load.cjs').status, 0);
		assert.equal(
			read(root, SCRIPTS[0]),
			shellText(OLD_NESTED, OLD_FLAT),
			'requiring writes nothing'
		);
	});
});

test('the shipped script agrees with the shipped policy', () => {
	const outputs = generate(REPO, { check: true });
	assert.equal(outputs[SCRIPTS[0]], fs.readFileSync(path.join(REPO, SCRIPTS[0]), 'utf8'));
});

test('the scripts another generator owns agree with the shipped policy too', () => {
	const { OWNED_ELSEWHERE } = require(path.join(REPO, SCRIPT));
	const policy = JSON.parse(fs.readFileSync(path.join(REPO, SOURCE), 'utf8'));
	assert.equal(OWNED_ELSEWHERE.length, 1);
	for (const rel of OWNED_ELSEWHERE) {
		const text = fs.readFileSync(path.join(REPO, rel), 'utf8');
		assert.equal(project(text, policy), text, rel);
	}
});
