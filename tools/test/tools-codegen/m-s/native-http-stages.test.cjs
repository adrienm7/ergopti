// tools/test/tools-codegen/m-s/native-http-stages.test.cjs

/**
 * ==============================================================================
 * MODULE: Native HTTP Failure Stage Generator Behaviour
 * DESCRIPTION:
 * Swift, Python and Go must accept exactly the same closed set of failure
 * stages and reasons, and an ambiguous authority or a damaged marker must be
 * refused instead of rewriting a host file.
 * ==============================================================================
 */

'use strict';

const { expand: repoPath } = require('#paths');
const test = require('node:test');
const assert = require('node:assert/strict');
const { spawnSync } = require('node:child_process');
const {
	render,
	rewrite,
	OUTPUTS
} = require('../../../codegen/network/codegen-native-http-failure-stages.cjs');
const { makeTree } = require('../helpers/script-tree-theme.cjs');

const SCRIPT = `${repoPath('{tools.codegen}')}/network/codegen-native-http-failure-stages.cjs`;
const SOURCE = `${repoPath('{ergoptia.shared}')}/core/network/data/native_http_failure_stages.json`;

// =================================
// =================================
// ======= 1/ Fixtures =============
// =================================
// =================================

const authority = () => ({
	schema_version: 1,
	stages: [
		{ symbol: 'dnsLookup', code: 'native_dns', reasons: ['timeout'] },
		{ symbol: 'tls2', code: 'native_tls_setup', reasons: ['refused', 'bad_cert'] }
	]
});

const bytes = (value) => Buffer.from(typeof value === 'string' ? value : JSON.stringify(value));
const edit = (mutate) => {
	const value = authority();
	mutate(value);
	return value;
};
const stage = (index) => ({
	symbol: `s${index}`,
	code: `native_${'x'.repeat(index + 1)}`,
	reasons: ['r']
});

// =================================
// =================================
// ======= 2/ Host code ============
// =================================
// =================================

test('each host receives the same stages and reasons in order', () => {
	const { swift, python, go } = render(bytes(authority()));
	assert.equal(
		swift,
		'enum ManagedHTTPFailureStage: String, CaseIterable {\n' +
			'\tcase dnsLookup = "native_dns"\n' +
			'\tcase tls2 = "native_tls_setup"\n' +
			'\n\tfunc permits(reason: String) -> Bool {\n\t\tswitch self {\n' +
			'\t\tcase .dnsLookup: return ["timeout"].contains(reason)\n' +
			'\t\tcase .tls2: return ["refused", "bad_cert"].contains(reason)\n' +
			'\t\t}\n\t}\n}\n'
	);
	assert.equal(
		go,
		'func validNativeFailureStage(stage, reason string) bool {\n\tswitch stage {\n' +
			'\tcase "native_dns":\n\t\tswitch reason {\n\t\tcase "timeout":\n\t\t\treturn true\n\t\t}\n' +
			'\tcase "native_tls_setup":\n\t\tswitch reason {\n\t\tcase "refused", "bad_cert":\n' +
			'\t\t\treturn true\n\t\t}\n' +
			'\t}\n\treturn false\n}\n\n'
	);
	const run = spawnSync(
		'python3',
		[
			'-I',
			'-c',
			'import json,sys\nexec(sys.stdin.read())\nprint(json.dumps({k: sorted(v) for k, v in FAILURE_STAGES.items()}))'
		],
		{ input: python, encoding: 'utf8' }
	);
	assert.equal(run.status, 0, run.stderr);
	assert.deepEqual(JSON.parse(run.stdout), {
		native_dns: ['timeout'],
		native_tls_setup: ['bad_cert', 'refused']
	});
	// The Python text keeps the formatter's shape, so a format run changes nothing.
	assert.ok(python.includes('    "native_dns": frozenset(["timeout"]),\n'), python);
	assert.ok(
		python.includes(
			'    "native_tls_setup": frozenset(\n        [\n            "refused",\n' +
				'            "bad_cert",\n        ]\n    ),\n'
		),
		python
	);
});

test('the widest closed sets are accepted', () => {
	const stages = Array.from({ length: 32 }, (_, i) => stage(i));
	stages[0].reasons = Array.from({ length: 32 }, (_, i) => 'a'.repeat(i + 1));
	stages[1].symbol = 'a'.repeat(64);
	stages[1].code = `native_${'a'.repeat(63)}`;
	assert.match(render(bytes({ schema_version: 1, stages })).swift, /case s31 = /);
});

// =================================
// =================================
// ======= 3/ Refusals =============
// =================================
// =================================

test('an ambiguous or unreadable authority is refused', () => {
	const text = JSON.stringify(authority());
	const invalidUtf8 = Buffer.from(text.replace('timeout', 'tim\x00out'));
	invalidUtf8[invalidUtf8.indexOf(0)] = 0xff;
	assert.throws(() => render(invalidUtf8), /not UTF-8/);
	assert.throws(() => render(bytes(text.replace('timeout', 'time\\u006fut'))), /Escaped/);
	for (const [from, to] of [
		['"schema_version":1', '"schema_version":1,"schema_version":1'],
		['"stages":', '"stages" : [],"stages":'],
		['"symbol":"tls2"', '"symbol":"a","symbol":"tls2"'],
		['"code":"native_dns"', '"code":"native_a","code":"native_dns"'],
		['"reasons":["timeout"]', '"reasons":["a"],"reasons":["timeout"]']
	]) {
		assert.ok(text.includes(from), from);
		assert.throws(() => render(bytes(text.replace(from, to))), /Duplicate or escaped/, to);
	}
});

test('the authority envelope is closed', () => {
	for (const mutate of [
		(a) => (a.extra = 1),
		(a) => delete a.schema_version,
		(a) => (a.schema_version = 2),
		(a) => (a.stages = {}),
		(a) => (a.stages = []),
		(a) => (a.stages = Array.from({ length: 33 }, (_, i) => stage(i)))
	])
		assert.throws(() => render(bytes(edit(mutate))), /Invalid failure-stage authority/);
});

test('every row is closed, unique and well formed', () => {
	const row = (name, value) => (a) => (a.stages[1][name] = value);
	for (const mutate of [
		row('extra', 1),
		row('symbol', 5),
		row('code', ['native_a']),
		row('symbol', 'Tls'),
		row('symbol', 'a_b'),
		row('symbol', 'a'.repeat(65)),
		row('symbol', 'dnsLookup'),
		row('code', 'tls'),
		row('code', 'xnative_tls'),
		row('code', 'native_tls2'),
		row('code', 'native_'),
		row('code', `native_${'a'.repeat(64)}`),
		row('code', 'native_dns'),
		row('reasons', 'refused'),
		row('reasons', []),
		row(
			'reasons',
			Array.from({ length: 33 }, (_, i) => 'a'.repeat(i + 1))
		),
		row('reasons', ['a', 'a']),
		row('reasons', [1]),
		row('reasons', ['A']),
		row('reasons', ['a b']),
		row('reasons', ['']),
		row('reasons', ['a'.repeat(33)]),
		row('reasons', ['ok', 'complete'])
	])
		assert.throws(
			() => render(bytes(edit(mutate))),
			/Invalid closed failure-stage row/,
			String(mutate)
		);
	// A row lacking a field is caught by the field count before the row is read.
	assert.throws(() => render(bytes(edit((a) => delete a.stages[1].reasons))), /Duplicate or/);
});

// =================================
// =================================
// ======= 4/ Host files ===========
// =================================
// =================================

const BEGIN = 'BEGIN GENERATED NATIVE HTTP FAILURE STAGES';
const END = 'END GENERATED NATIVE HTTP FAILURE STAGES';
const host = (comment, body) =>
	`head\n${comment} ${BEGIN}\n${body}${comment} ${END}\ntail ${comment}\n`;

test('only the marked span is replaced, with the language comment', () => {
	for (const [name, comment] of [
		['swift', '//'],
		['go', '//'],
		['python', '#']
	])
		assert.equal(
			rewrite(host(comment, 'old\nold\n'), name, 'NEW\n'),
			host(comment, `${comment} Generated from ${SOURCE}; do not edit this span.\nNEW\n`)
		);
});

test('missing, repeated or reversed markers are refused', () => {
	const good = host('//', '');
	for (const source of [
		'no markers\n',
		good.replace(`// ${END}\n`, ''),
		good.replace(`// ${BEGIN}\n`, ''),
		good + `// ${BEGIN}\n`,
		good + `// ${END}\n`,
		host('#', '')
	])
		assert.throws(() => rewrite(source, 'swift', 'x'), /missing or repeated/, source);
	assert.throws(() => rewrite(`// ${END}\n// ${BEGIN}\n`, 'swift', 'x'), /reversed/);
});

test('the command rewrites all three hosts and --check reports drift', (t) => {
	const files = { [SOURCE]: authority() };
	for (const [name, file] of Object.entries(OUTPUTS))
		files[file] = host(name === 'python' ? '#' : '//', 'stale\n');
	const tree = makeTree(t, { copy: [SCRIPT], files });
	const drift = tree.run(SCRIPT, ['--check']);
	assert.notEqual(drift.status, 0);
	assert.match(drift.stderr, /binding drift/);
	for (const file of Object.values(OUTPUTS)) assert.equal(tree.read(file), files[file]);

	assert.equal(tree.run(SCRIPT).status, 0);
	const rendered = render(bytes(authority()));
	for (const [name, file] of Object.entries(OUTPUTS))
		assert.equal(tree.read(file), rewrite(files[file], name, rendered[name]));
	assert.equal(tree.run(SCRIPT, ['--check']).status, 0);
});
