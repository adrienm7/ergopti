// tools/test/tools-codegen/a-g/contracts-json.test.cjs

/**
 * ==============================================================================
 * MODULE: Port Contracts Projection
 * DESCRIPTION:
 * Runs codegen-contracts-json.cjs on fixture specs and a fixture log vocabulary
 * in a throwaway tree: what reaches contracts.json, in which order, and which
 * specs or enums are refused.
 * ==============================================================================
 */

'use strict';

const { expand: repoPath } = require('#paths');
const test = require('node:test');
const assert = require('node:assert/strict');
const { makeTree } = require('../helpers/script-tree-catalogue.cjs');

// ==========================================
// ==========================================
// ======= 1/ Fixture =======================
// ==========================================
// ==========================================

const SCRIPT = `${repoPath('{tools.codegen}')}/settings/codegen-contracts-json.cjs`;
const PORTS = `${repoPath('{ergoptia.shared}')}/core/ports`;
const VOCABULARY = `${repoPath('{ergoptia.shared}')}/core/logger/data/vocabulary.json`;
const OUTPUT = `${PORTS}/_generated/contracts.json`;

const spec = (contract) => `module.exports = { portContract: ${JSON.stringify(contract)} };\n`;

const vocabulary = () => ({
	reason: ['', 'a.b', 'c_d-e2'],
	phase: ['', 'boot'],
	log_tag: ['A', 'B-C_2'],
	evidence_field: ['field_1', 'other'],
	unrelated: ['ignored']
});

/** A tree with the given spec files and vocabulary. */
function load(t, { specs, words = vocabulary() } = {}) {
	const files = {
		[VOCABULARY]: JSON.stringify(words),
		[`${PORTS}/notes.js`]: 'not a spec {\n'
	};
	const declared = specs || {
		// File order differs from port name order.
		'a.spec.js': spec({
			name: 'zeta',
			version: '2.0.0',
			methods: { stop: { arity: 0, required: false }, go: { arity: 2 } }
		}),
		'b.spec.js': spec({ name: 'alpha', methods: { read: { arity: 1, required: true } } })
	};
	for (const [name, text] of Object.entries(declared)) files[`${PORTS}/${name}`] = text;
	const repo = makeTree(t, { copy: [SCRIPT], files });
	return { repo, api: require(repo.path(SCRIPT)) };
}

// ==========================================
// ==========================================
// ======= 2/ Contracts =====================
// ==========================================
// ==========================================

test('ports and methods come out sorted, with default version and required', (t) => {
	const { api } = load(t);
	const { ports } = api.buildContracts();
	assert.deepEqual(Object.keys(ports), ['alpha', 'zeta']);
	assert.deepEqual(Object.keys(ports.zeta.methods), ['go', 'stop']);
	assert.deepEqual(ports, {
		alpha: { version: '1.0.0', methods: { read: { arity: 1, required: true } } },
		zeta: {
			version: '2.0.0',
			methods: { go: { arity: 2, required: true }, stop: { arity: 0, required: false } }
		}
	});
});

const REFUSED = [
	[
		'no portContract',
		'module.exports = { other: 1 };\n',
		/x\.spec\.js: does not export a portContract object/
	],
	['a scalar contract', spec('port'), /does not export a portContract object/],
	['no name', spec({ methods: {} }), /x\.spec\.js: portContract missing name or methods/],
	['no methods', spec({ name: 'x' }), /portContract missing name or methods/]
];

for (const [what, text, message] of REFUSED) {
	test(`a spec with ${what} is refused by file name`, (t) => {
		const { api } = load(t, { specs: { 'x.spec.js': text } });
		assert.throws(() => api.buildContracts(), message);
	});
}

// ==========================================
// ==========================================
// ======= 3/ Closed vocabulary =============
// ==========================================
// ==========================================

test('the four closed enums are copied, and nothing else', (t) => {
	const { api } = load(t);
	const expected = vocabulary();
	delete expected.unrelated;
	assert.deepEqual(api.buildEnums(), expected);
});

for (const name of ['reason', 'phase', 'log_tag', 'evidence_field']) {
	test(`${name} must be a non-empty list`, (t) => {
		for (const bad of [undefined, [], 'a']) {
			const { api } = load(t, { words: { ...vocabulary(), [name]: bad } });
			assert.throws(
				() => api.buildEnums(),
				new RegExp(`vocabulary\\.json: "${name}" must be a non-empty list`)
			);
		}
	});
}

const CODE = ['A', 'a b', 'a..b', 'a.', '.a', '1a', 'a-', 'xA', 'a_', 5];
const MALFORMED = {
	reason: CODE,
	phase: CODE,
	log_tag: ['', 'a', 'Ab', 'A B', 'A--B', 'A_', '_A', '1A', 'aA', 'A-b', ['A']],
	evidence_field: ['', 'A', '1a', '_a', 'a.b', 'a-b', 'xA', 'a b', ['a']]
};

for (const [name, members] of Object.entries(MALFORMED)) {
	test(`a malformed ${name} member is refused and quoted`, (t) => {
		for (const member of members) {
			const { api } = load(t, { words: { ...vocabulary(), [name]: [member] } });
			assert.throws(
				() => api.buildEnums(),
				(error) => error.message.endsWith(`${name} member ${JSON.stringify(member)} is malformed`),
				JSON.stringify(member)
			);
		}
	});
}

test('every member shape keeps its legal punctuation', (t) => {
	const words = {
		reason: ['ab1.c2_d3-e4'],
		phase: ['ab1.c2_d3-e4'],
		log_tag: ['AB1-C2_D3'],
		evidence_field: ['ab_1_']
	};
	const { api } = load(t, { words });
	assert.deepEqual(api.buildEnums(), words);
});

test('members must be sorted and unique', (t) => {
	for (const [members, pair] of [
		[['b', 'a'], '"b" before "a"'],
		[['a', 'a'], '"a" before "a"'],
		[['a', 'c', 'b'], '"c" before "b"']
	]) {
		const { api } = load(t, { words: { ...vocabulary(), phase: members } });
		assert.throws(
			() => api.buildEnums(),
			(error) => error.message.endsWith(`phase must be sorted and unique (${pair})`)
		);
	}
});

// ==========================================
// ==========================================
// ======= 4/ File and command ==============
// ==========================================
// ==========================================

test('the file opens with its banner keys, counts the ports and ends with a newline', (t) => {
	const { api } = load(t);
	const text = api.serialise({ ports: { p: 1, q: 2 } }, { reason: [''] });
	assert.equal(
		text,
		JSON.stringify(
			{
				_generated: `GENERATED by ${repoPath('{tools.codegen}')}/settings/codegen-contracts-json.cjs — DO NOT EDIT.`,
				_source: `${PORTS}/*.spec.js`,
				_enums_source: VOCABULARY,
				_regenerate: 'npm run codegen:contracts',
				port_count: 2,
				ports: { p: 1, q: 2 },
				enums: { reason: [''] }
			},
			null,
			'\t'
		) + '\n'
	);
});

test('the command writes contracts.json and names the count', (t) => {
	const { repo, api } = load(t);
	const run = repo.run(SCRIPT);
	assert.equal(run.status, 0, run.stderr);
	assert.equal(repo.read(OUTPUT), api.serialise(api.buildContracts(), api.buildEnums()));
	assert.equal(run.stdout, `codegen:contracts — wrote 2 port contract(s) to ${OUTPUT}\n`);
});

test('the command writes nothing when the vocabulary is refused', (t) => {
	const { repo } = load(t, { words: { ...vocabulary(), phase: [] } });
	const run = repo.run(SCRIPT);
	assert.equal(run.status, 1);
	assert.ok(!repo.exists(OUTPUT));
});
