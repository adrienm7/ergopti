// tools/test/tools-codegen/m-s/managed-bootstrap.test.cjs

/**
 * ==============================================================================
 * MODULE: Managed Bootstrap Policy Codegen Behaviour
 * DESCRIPTION:
 * This policy is compiled into a signed native image, so the generator must
 * refuse anything loose. Each rule is broken once on a valid fixture pair, then
 * the Swift projection, the embedded copies and the drift check are verified.
 * ==============================================================================
 */

'use strict';

const { expand: repoPath } = require('#paths');
const PRODUCTS = require('../../../lib/product/products.cjs').manifest;
const { test } = require('node:test');
const assert = require('node:assert/strict');
const { sandbox } = require('../helpers/script-tree-lua.cjs');

const SCRIPT = 'network/codegen-managed-bootstrap.cjs';
const SHARED = repoPath('{ergoptia.shared}');
const SWIFT = `${repoPath('{ergoptia.macos}')}/launcher/Sources/${PRODUCTS.products.app.former[0].file_stem}/_generated/ManagedBootstrapPolicy.generated.swift`;
const GO = `${SHARED}/core/network/native/go/native_http`;
const INPUTS = {
	bootstrap: `${SHARED}/ai/data/managed_ollama_bootstrap.json`,
	proxy: `${SHARED}/core/network/data/proxy_policy.json`,
	environment: `${SHARED}/ai/data/managed_ollama_environment.json`
};
const STAGES = `${SHARED}/core/network/data/native_http_failure_stages.json`;

const bootstrap = () => ({
	schema_version: 1,
	maximum_metadata_bytes: 11,
	hmac_domain: 'DOMAIN_V1\n',
	trust_environment: ['TRUST_A', 'trust_b'],
	maximum_certificate_bytes: 22,
	maximum_certificate_files: 33
});
const proxy = () => ({
	schema_version: 1,
	max_proxy_bytes: 44,
	system_lookup_environment_exclusions: ['EXCLUDE_ME'],
	environment_bypass_precedence: ['_BYPASS1'],
	redirects: { max_hops: 7 },
	native_pac: {
		max_script_bytes: 55,
		source_acquisition: {
			route: 'direct',
			credentials: 'native-default',
			credential_scope: 'initial_authority',
			allowed_schemes: ['http', 'https'],
			required_status: 200,
			encodings: ['utf-8', 'utf-8-bom', 'utf-16le-bom', 'utf-16be-bom'],
			strict_decoding: true,
			forbid_https_downgrade: true
		}
	},
	pac_unavailable_fallback: {
		route: 'direct',
		explicit_environment_relay: 'no_fallback',
		pac_selected_relay_failure: 'no_fallback',
		stages: ['dns', 'tls']
	}
});

const stageFile = JSON.stringify({ stages: [{ code: 'dns' }, { code: 'tls' }] });
const load = (t) => sandbox(t, [SCRIPT], { [STAGES]: stageFile }).require(SCRIPT);
const bytes = (value) => Buffer.from(typeof value === 'string' ? value : JSON.stringify(value));

/** Renders the valid pair after one edit of it. */
function renderWith(module, edit) {
	const pair = { bootstrap: bootstrap(), proxy: proxy() };
	edit(pair.bootstrap, pair.proxy);
	return module.render(bytes(pair.bootstrap), bytes(pair.proxy));
}

// ===================================
// ===================================
// ======= 1/ Refusals ===============
// ===================================
// ===================================

/** Each value in turn must be refused when stored at a dotted place. */
function refuses(module, side, place, values, reason) {
	const parts = place.split('.');
	const field = parts.pop();
	for (const value of values)
		assert.throws(
			() =>
				renderWith(module, (b, p) => {
					let at = side === 'bootstrap' ? b : p;
					for (const part of parts) at = at[part];
					at[field] = value;
				}),
			reason,
			`${side}.${place}=${JSON.stringify(value)}`
		);
}

test('the PAC source acquisition policy admits one exact shape', (t) => {
	const module = load(t);
	const reason = /Invalid native PAC source policy/;
	const table = {
		'native_pac.source_acquisition': [undefined, null, 'x', [], {}],
		'native_pac.source_acquisition.route': ['relay'],
		'native_pac.source_acquisition.credentials': ['none'],
		'native_pac.source_acquisition.credential_scope': ['any'],
		'native_pac.source_acquisition.required_status': [204, '200'],
		'native_pac.source_acquisition.strict_decoding': [false, 1],
		'native_pac.source_acquisition.forbid_https_downgrade': [false, 1],
		'native_pac.source_acquisition.allowed_schemes': [['http'], ['https', 'http']],
		'native_pac.source_acquisition.encodings': [['utf-8']],
		'native_pac.source_acquisition.extra': [1],
		'native_pac.max_script_bytes': [0, 1.5, '55', 2147483648],
		'redirects.max_hops': [0, 1.5, '7', 2147483648],
		redirects: [undefined],
		native_pac: [undefined]
	};
	for (const [place, values] of Object.entries(table))
		refuses(module, 'proxy', place, values, reason);
});

test('the PAC-unavailable fallback names known stages once and never relays', (t) => {
	const module = load(t);
	const table = {
		pac_unavailable_fallback: [undefined, null, 'x', [], {}],
		'pac_unavailable_fallback.extra': [1],
		'pac_unavailable_fallback.route': ['relay'],
		'pac_unavailable_fallback.explicit_environment_relay': ['fallback'],
		'pac_unavailable_fallback.pac_selected_relay_failure': ['fallback'],
		'pac_unavailable_fallback.stages': ['dns', [], ['dns', 'dns'], ['dns', 'unknown']]
	};
	for (const [place, values] of Object.entries(table))
		refuses(module, 'proxy', place, values, /Invalid PAC-unavailable fallback/);
});

test('the bootstrap budgets, domain and schema versions are strict', (t) => {
	const module = load(t);
	const reason = /Invalid bootstrap policy/;
	const integers = [0, -1, 1.5, '11'];
	const table = {
		extra: [1],
		schema_version: [2],
		maximum_metadata_bytes: integers,
		maximum_certificate_bytes: integers,
		maximum_certificate_files: integers,
		hmac_domain: [3, 'NOLF', 'lower\n', '\n', 'A B\n', 'A\nB\n', 'x A\n', ['A\n']],
		trust_environment: ['ab', ['A'], ['A', 'B', 'C']]
	};
	for (const [place, values] of Object.entries(table))
		refuses(module, 'bootstrap', place, values, reason);
	refuses(module, 'proxy', 'schema_version', [2], reason);
	refuses(module, 'proxy', 'max_proxy_bytes', integers, reason);
});

test('environment names are unique identifiers that never overlap', (t) => {
	const module = load(t);
	for (const [side, place] of [
		['proxy', 'system_lookup_environment_exclusions'],
		['proxy', 'environment_bypass_precedence']
	])
		refuses(
			module,
			side,
			place,
			['A', [], ['A', 'A'], [1], ['1A'], ['A-B'], ['A B'], ['']],
			/Invalid bootstrap environment names/
		);
	refuses(
		module,
		'bootstrap',
		'trust_environment',
		[
			['A', 'A'],
			['A', '1B']
		],
		/environment names/
	);
	refuses(module, 'proxy', 'system_lookup_environment_exclusions', [['_BYPASS1']], /Overlapping/);
	refuses(module, 'proxy', 'environment_bypass_precedence', [['TRUST_A']], /Overlapping/);
});

test('the policy bytes must be UTF-8 JSON without a duplicated field', (t) => {
	const module = load(t);
	const good = bytes(proxy());
	assert.throws(() => module.render(Buffer.from([0x22, 0xff, 0x22]), good), /Policy is not UTF-8/);
	assert.throws(() => module.render(bytes('{'), good), SyntaxError);
	for (const source of [
		'{"a":1,"a":2}',
		'{"a":1,"\\u0061":2}',
		'{"x":{"a":1,"b":[],"a":2}}',
		'[1,true,null,{"a":"}","a":2e+3}]',
		'{"x":[{"k":-1.5},{"k":1,"k":1}]}'
	])
		assert.throws(() => module.render(bytes(source), good), /Duplicate policy field/, source);
	assert.throws(
		() => module.render(bytes(bootstrap()), bytes('{"a":{},"a":{}}')),
		/Duplicate policy field/
	);
	// The same name in sibling objects is not a duplicate: it reaches the schema check.
	assert.throws(
		() => module.render(bytes('{"a":{"k":"\\"k\\":"},"b":[{"k":1},{"k":1}]}'), good),
		/Invalid bootstrap policy/
	);
});

// ===================================
// ===================================
// ======= 2/ Outputs ================
// ===================================
// ===================================

test('Swift receives every value of both policies', (t) => {
	const swift = renderWith(load(t), () => {});
	const body = swift.slice(swift.indexOf('enum '));
	assert.equal(
		body,
		[
			'enum ManagedNetworkBootstrapPolicy {',
			'static let maximumMetadataBytes = 11',
			'static let hmacDomain = "DOMAIN_V1\\n"',
			'static let trustEnvironment = ["TRUST_A","trust_b"]',
			'static let allowedEnvironment = ["EXCLUDE_ME","_BYPASS1","TRUST_A","trust_b"]',
			'static let maximumProxyBytes = 44',
			'static let maximumCertificateBytes = 22',
			'static let maximumCertificateFiles = 33',
			'static let maximumPACSourceBytes = 55',
			'static let maximumPACRedirects = 7',
			'static let pacSourceRoute = "direct"',
			'static let pacSourceCredentials = "native-default"',
			'static let pacSourceCredentialScope = "initial_authority"',
			'static let pacSourceSchemes = ["http","https"]',
			'static let pacSourceStatus = 200',
			'static let pacSourceEncodings = ["utf-8","utf-8-bom","utf-16le-bom","utf-16be-bom"]',
			'static let pacSourceStrictDecoding = true',
			'static let pacSourceForbidsDowngrade = true',
			'static let pacUnavailableFallbackStages: Set<String> = ["dns","tls"]'
		].join('\n\t') + '\n}\n'
	);
	// The largest native 32-bit values are still admitted.
	const limits = renderWith(load(t), (b, p) => {
		p.native_pac.max_script_bytes = 2147483647;
		p.redirects.max_hops = 2147483647;
	});
	assert.match(limits, /maximumPACSourceBytes = 2147483647\n/);
	assert.match(limits, /maximumPACRedirects = 2147483647\n/);
});

test('the Go embed inputs are the policy bytes themselves', (t) => {
	const box = sandbox(t, [SCRIPT], { [STAGES]: stageFile });
	const module = box.require(SCRIPT);
	const [a, b, c] = [bytes(bootstrap()), bytes(proxy()), bytes('{ "any": 1 }\n')];
	const outputs = module.renderOutputs(a, b, c);
	assert.deepEqual(
		[...outputs.keys()],
		[
			box.abs(SWIFT),
			box.abs(`${GO}/managed_ollama_bootstrap.json`),
			box.abs(`${GO}/proxy_policy.json`),
			box.abs(`${GO}/managed_ollama_environment.json`)
		]
	);
	const [swift, ...copies] = outputs.values();
	assert.equal(swift.toString(), module.render(a, b));
	assert.deepEqual(copies, [a, b, c]);
	for (const missing of [undefined, '{}'])
		assert.throws(
			() => module.renderOutputs(a, b, missing),
			/Serve environment bytes are required/
		);
	assert.throws(() => module.renderOutputs(a, b, bytes('{"a":1,"a":1}')), /Duplicate/);
});

test('the command writes the outputs, and --check reports drift without writing', (t) => {
	const box = sandbox(t, [SCRIPT], {
		[STAGES]: stageFile,
		[INPUTS.bootstrap]: JSON.stringify(bootstrap()),
		[INPUTS.proxy]: JSON.stringify(proxy()),
		[INPUTS.environment]: '{}',
		[SWIFT]: 'stale',
		[`${GO}/.keep`]: ''
	});
	const drifted = box.run(SCRIPT, '--check');
	assert.notEqual(drifted.status, 0);
	assert.match(drifted.stderr, /Bootstrap policy drift/);
	assert.equal(box.read(SWIFT), 'stale');
	assert.equal(box.run(SCRIPT).status, 0);
	assert.match(box.read(SWIFT), /maximumMetadataBytes = 11/);
	assert.equal(box.read(`${GO}/managed_ollama_environment.json`), '{}');
	assert.equal(box.run(SCRIPT, '--check').status, 0);
});
