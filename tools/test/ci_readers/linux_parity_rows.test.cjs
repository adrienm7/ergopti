// tools/test/ci_readers/linux_parity_rows.test.cjs

/**
 * ==============================================================================
 * MODULE: Linux Parity Rows Tests
 * DESCRIPTION:
 * linux-feature-parity.cjs gives each feature of the Linux manifest one row of evidence, and
 * refuses evidence that is incomplete, contradicts the manifest or names no tracked file.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const path = require('node:path');
const test = require('node:test');
const { REPO_ROOT } = require('../../lib/repo-paths.cjs');
const { buildParityRows, summarize } = require('../linux-feature-parity.cjs');

const HERE = path.basename(__filename);
const DEFAULTS = {
	registered: 'unverified',
	production_caller: 'unverified',
	persisted: 'not_applicable',
	applied: 'no',
	hardware_proven: 'unverified',
	proof_tier: 'declaration',
	intentional: true,
	evidence: []
};
const PROVEN = { registered: 'yes', proof_tier: 'unit', evidence: [HERE] };
const absent = (name, platforms, reason = '') =>
	`\t{ path = "${name}", reason_key = "${reason}", platforms = { ${platforms.map((each) => `"${each}"`).join(', ')} } },`;
const MANIFEST = [
	'M.features = {',
	...['b.two', 'a.one', 'c.three'].map((name) => `\t{ path = "${name}" },`),
	'}',
	'M.unavailable = {',
	absent('z.gap', ['hs', 'ahk']),
	absent('y.why', ['hs', 'ahk'], 'reason.y'),
	absent('x.win', ['ahk']),
	absent('w.mac', ['hs']),
	absent('v.other', ['web']),
	'}'
].join('\n');
const CONFIG = {
	schema_version: 2,
	owner: 'linux',
	supported_defaults: DEFAULTS,
	evidence_groups: { group: { members: ['a.one', 'b.two'], ...PROVEN } },
	overrides: { 'b.two': { hardware_proven: 'yes', applied: 'yes' } }
};
const rowsOf = (config = {}, manifest = MANIFEST) =>
	buildParityRows({ manifest, evidenceConfig: { ...CONFIG, ...config }, rootDirectory: __dirname });
const refuses = (message, config, manifest) =>
	assert.throws(() => rowsOf(config, manifest), { message });
const inDefaults = (more) => ({ supported_defaults: { ...DEFAULTS, ...more } });

test('each feature has its row, in the order of its path', () => {
	const supported = {
		status: 'claimed_supported',
		owner: 'linux',
		declared: true,
		reason: { kind: 'declared_for_linux', key: '' }
	};
	const missing = (name, kind, key = '') => ({
		path: name,
		status: 'unavailable',
		owner: 'linux',
		declared: false,
		reason: { kind, key },
		registered: 'no',
		production_caller: 'no',
		persisted: 'no',
		applied: 'no',
		hardware_proven: 'no',
		proof_tier: 'declaration',
		intentional: kind !== 'linux_parity_gap',
		evidence: []
	});
	assert.deepEqual(rowsOf(), [
		{ path: 'a.one', ...supported, ...DEFAULTS, ...PROVEN },
		{ path: 'b.two', ...supported, ...DEFAULTS, ...PROVEN, hardware_proven: 'yes', applied: 'yes' },
		{ path: 'c.three', ...supported, ...DEFAULTS },
		missing('v.other', 'platform_restricted'),
		missing('w.mac', 'macos_specific'),
		missing('x.win', 'windows_specific'),
		missing('y.why', 'declared_reason', 'reason.y'),
		missing('z.gap', 'linux_parity_gap')
	]);
});

test('the summary counts what is claimed, proven and still open', () => {
	assert.deepEqual(summarize(rowsOf()), {
		total: 8,
		claimed_supported: 3,
		unavailable: 5,
		parity_gaps: 1,
		proven_above_declaration: 2,
		hardware_proven: 1,
		hardware_pending: 2,
		unverified_supported: 3
	});
	const settled = {
		...DEFAULTS,
		registered: 'no',
		production_caller: 'no',
		hardware_proven: 'not_applicable'
	};
	const count = (more) =>
		summarize(
			rowsOf({ supported_defaults: { ...settled, ...more }, evidence_groups: {}, overrides: {} })
		);
	assert.deepEqual([count({}).unverified_supported, count({}).hardware_pending], [0, 0]);
	for (const field of ['registered', 'production_caller', 'persisted', 'applied'])
		assert.equal(count({ [field]: 'unverified' }).unverified_supported, 3, field);
	assert.equal(count({ hardware_proven: 'no' }).hardware_pending, 3);
	const absentRow = {
		status: 'unavailable',
		hardware_proven: 'yes',
		registered: 'unverified',
		reason: {},
		proof_tier: 'declaration'
	};
	assert.deepEqual(
		[summarize([absentRow]).hardware_proven, summarize([absentRow]).unverified_supported],
		[0, 0]
	);
});

test('evidence that lacks a field, or gives it another value, is refused', () => {
	for (const field of Object.keys(DEFAULTS)) {
		const { [field]: _, ...rest } = DEFAULTS;
		refuses(`supported_defaults is missing evidence field ${field}`, { supported_defaults: rest });
	}
	for (const field of [
		'registered',
		'production_caller',
		'persisted',
		'applied',
		'hardware_proven'
	])
		refuses(
			`supported_defaults.${field} has invalid state maybe`,
			inDefaults({ [field]: 'maybe' })
		);
	refuses(
		'supported_defaults.proof_tier has invalid value rumor',
		inDefaults({ proof_tier: 'rumor' })
	);
	refuses('supported_defaults.intentional must be boolean', inDefaults({ intentional: 'yes' }));
	refuses('supported_defaults.evidence must be an array', inDefaults({ evidence: 'x' }));
	for (const proof_tier of ['unit', 'integration', 'os', 'hardware'])
		assert.equal(rowsOf(inDefaults({ proof_tier, evidence: [HERE] })).length, 8);
	for (const state of ['yes', 'no', 'not_applicable', 'unverified'])
		assert.equal(rowsOf(inDefaults({ applied: state, evidence: [HERE] })).length, 8);
});

test('a claim of proof names a file that exists', () => {
	const bare = 'supported_defaults claims proof without a tracked evidence path';
	refuses(bare, inDefaults({ proof_tier: 'unit' }));
	for (const field of [
		'registered',
		'production_caller',
		'persisted',
		'applied',
		'hardware_proven'
	])
		refuses(bare, inDefaults({ [field]: 'yes' }));
	for (const evidence of [[7], [''], [HERE, null]])
		refuses('supported_defaults has an invalid evidence path', inDefaults({ evidence }));
	refuses(
		'supported_defaults evidence path does not exist: no/file.cjs',
		inDefaults({ evidence: [HERE, 'no/file.cjs'] })
	);
	const config = {
		...CONFIG,
		evidence_groups: {},
		supported_defaults: { ...DEFAULTS, evidence: ['{tools.test}/linux-feature-parity.cjs'] }
	};
	assert.equal(
		buildParityRows({ manifest: MANIFEST, evidenceConfig: config, rootDirectory: REPO_ROOT })
			.length,
		8
	);
});

test('the evidence says its schema, its owner and its three parts', () => {
	refuses('Linux evidence schema_version must be 2', { schema_version: 1 });
	for (const owner of ['', 7]) refuses('Linux evidence owner must be non-empty', { owner });
	for (const part of ['supported_defaults', 'evidence_groups', 'overrides'])
		refuses('Linux evidence must define supported_defaults, evidence_groups, and overrides', {
			[part]: undefined
		});
});

test('a group of evidence names supported features, each in one group', () => {
	const group = (value) => ({ evidence_groups: { group: value } });
	for (const value of [null, {}, { members: [] }, { members: 'a.one' }])
		refuses('Linux evidence group group must declare non-empty members', group(value));
	refuses(
		'evidence_groups.group.applied has invalid state maybe',
		group({ members: ['a.one'], applied: 'maybe' })
	);
	refuses(
		'Linux evidence group group targets unavailable path x.win',
		group({ members: ['x.win'] })
	);
	refuses('Linux evidence group group names unknown path q', group({ members: ['q'] }));
	refuses('Linux feature a.one belongs to more than one evidence group', {
		evidence_groups: { group: { members: ['a.one'] }, other: { members: ['c.three', 'a.one'] } }
	});
});

test('an exception names a supported feature, and is held to the same fields', () => {
	refuses('Linux evidence override names unknown path q', { overrides: { q: {} } });
	refuses('Linux evidence override targets unavailable path x.win', { overrides: { 'x.win': {} } });
	refuses('c.three.applied has invalid state maybe', {
		overrides: { 'c.three': { applied: 'maybe' } }
	});
});

test('a feature listed twice is refused', () => {
	refuses('duplicate Linux feature path a.one', {}, MANIFEST.replace('"c.three"', '"a.one"'));
	refuses(
		'Linux path is both supported and unavailable: c.three',
		{},
		MANIFEST.replace('"w.mac"', '"c.three"')
	);
});
