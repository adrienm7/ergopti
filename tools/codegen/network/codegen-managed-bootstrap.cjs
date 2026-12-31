// tools/codegen/network/codegen-managed-bootstrap.cjs
// Embeds the canonical private bootstrap policy in the signed native image.

'use strict';

const { expand: repoPath, abs: repoAbs } = require('../../lib/repo-paths.cjs');
const fs = require('node:fs');
const path = require('node:path');
const shared = repoAbs('ergoptia.shared');
const output = repoAbs(
	'ergoptia.macos',
	'launcher/Sources/ErgoptiPlus/_generated/ManagedBootstrapPolicy.generated.swift'
);

function strictJSON(bytes) {
	const source = bytes.toString('utf8');
	if (!Buffer.from(source).equals(bytes)) throw new Error('Policy is not UTF-8.');
	const value = JSON.parse(source);
	const tokens = source.match(
		/"(?:[^"\\]|\\.)*"|-?(?:0|[1-9]\d*)(?:\.\d+)?(?:[eE][+-]?\d+)?|true|false|null|[{}\[\],:]/g
	);
	let at = 0;
	function read() {
		const opening = tokens[at++];
		if (opening === '{') {
			const seen = new Set();
			while (tokens[at] !== '}') {
				const key = JSON.parse(tokens[at++]);
				if (seen.has(key)) throw new Error('Duplicate policy field.');
				seen.add(key);
				at++;
				read();
				if (tokens[at] === ',') at++;
			}
			at++;
		} else if (opening === '[') {
			while (tokens[at] !== ']') {
				read();
				if (tokens[at] === ',') at++;
			}
			at++;
		}
	}
	read();
	return value;
}

function render(bootstrapBytes, proxyBytes) {
	const policy = strictJSON(bootstrapBytes);
	const proxy = strictJSON(proxyBytes);
	const source = proxy.native_pac?.source_acquisition;
	const sourceFields = [
		'route',
		'credentials',
		'credential_scope',
		'allowed_schemes',
		'required_status',
		'encodings',
		'strict_decoding',
		'forbid_https_downgrade'
	];
	if (
		!source ||
		typeof source !== 'object' ||
		Array.isArray(source) ||
		Object.keys(source).sort().join() !== sourceFields.sort().join() ||
		source.route !== 'direct' ||
		source.credentials !== 'native-default' ||
		source.credential_scope !== 'initial_authority' ||
		source.required_status !== 200 ||
		source.strict_decoding !== true ||
		source.forbid_https_downgrade !== true ||
		JSON.stringify(source.allowed_schemes) !== JSON.stringify(['http', 'https']) ||
		JSON.stringify(source.encodings) !==
			JSON.stringify(['utf-8', 'utf-8-bom', 'utf-16le-bom', 'utf-16be-bom']) ||
		!Number.isSafeInteger(proxy.native_pac.max_script_bytes) ||
		proxy.native_pac.max_script_bytes < 1 ||
		proxy.native_pac.max_script_bytes > 2147483647 ||
		!Number.isSafeInteger(proxy.redirects?.max_hops) ||
		proxy.redirects.max_hops < 1 ||
		proxy.redirects.max_hops > 2147483647
	)
		throw new Error('Invalid native PAC source policy.');
	const fallback = proxy.pac_unavailable_fallback;
	const knownStages = new Set(
		JSON.parse(
			fs.readFileSync(
				path.join(shared, 'core/network/data/native_http_failure_stages.json'),
				'utf8'
			)
		).stages.map((row) => row.code)
	);
	if (
		!fallback ||
		typeof fallback !== 'object' ||
		Array.isArray(fallback) ||
		Object.keys(fallback).sort().join() !==
			'explicit_environment_relay,pac_selected_relay_failure,route,stages' ||
		fallback.route !== 'direct' ||
		fallback.explicit_environment_relay !== 'no_fallback' ||
		fallback.pac_selected_relay_failure !== 'no_fallback' ||
		!Array.isArray(fallback.stages) ||
		fallback.stages.length === 0 ||
		new Set(fallback.stages).size !== fallback.stages.length ||
		fallback.stages.some((stage) => !knownStages.has(stage))
	)
		throw new Error('Invalid PAC-unavailable fallback policy.');
	const fields = [
		'schema_version',
		'maximum_metadata_bytes',
		'hmac_domain',
		'trust_environment',
		'maximum_certificate_bytes',
		'maximum_certificate_files'
	];
	if (
		Object.keys(policy).sort().join() !== fields.sort().join() ||
		policy.schema_version !== 1 ||
		!Number.isSafeInteger(policy.maximum_metadata_bytes) ||
		policy.maximum_metadata_bytes <= 0 ||
		!Number.isSafeInteger(policy.maximum_certificate_bytes) ||
		policy.maximum_certificate_bytes <= 0 ||
		!Number.isSafeInteger(policy.maximum_certificate_files) ||
		policy.maximum_certificate_files <= 0 ||
		typeof policy.hmac_domain !== 'string' ||
		!/^[A-Z0-9_]+\n$/.test(policy.hmac_domain) ||
		!Array.isArray(policy.trust_environment) ||
		policy.trust_environment.length !== 2 ||
		proxy.schema_version !== 1 ||
		!Number.isSafeInteger(proxy.max_proxy_bytes) ||
		proxy.max_proxy_bytes <= 0
	) {
		throw new Error('Invalid bootstrap policy.');
	}
	for (const names of [
		policy.trust_environment,
		proxy.system_lookup_environment_exclusions,
		proxy.environment_bypass_precedence
	]) {
		if (
			!Array.isArray(names) ||
			names.length === 0 ||
			new Set(names).size !== names.length ||
			names.some((name) => typeof name !== 'string' || !/^[A-Za-z_][A-Za-z0-9_]*$/.test(name))
		) {
			throw new Error('Invalid bootstrap environment names.');
		}
	}
	const names = [
		...proxy.system_lookup_environment_exclusions,
		...proxy.environment_bypass_precedence,
		...policy.trust_environment
	];
	if (new Set(names).size !== names.length)
		throw new Error('Overlapping bootstrap environment names.');
	const literal = (value) => JSON.stringify(value);
	return (
		'// Sources/ErgoptiPlus/_generated/ManagedBootstrapPolicy.generated.swift\n' +
		repoPath(
			'// Generated by {tools.codegen}/network/codegen-managed-bootstrap.cjs; do not edit.\n'
		) +
		'// Sources: common/ai/data/managed_ollama_bootstrap.json and network/proxy_policy.json.\n\n' +
		'enum ManagedNetworkBootstrapPolicy {\n' +
		`\tstatic let maximumMetadataBytes = ${policy.maximum_metadata_bytes}\n` +
		`\tstatic let hmacDomain = ${literal(policy.hmac_domain)}\n` +
		`\tstatic let trustEnvironment = ${literal(policy.trust_environment)}\n` +
		`\tstatic let allowedEnvironment = ${literal(names)}\n` +
		`\tstatic let maximumProxyBytes = ${proxy.max_proxy_bytes}\n` +
		`\tstatic let maximumCertificateBytes = ${policy.maximum_certificate_bytes}\n` +
		`\tstatic let maximumCertificateFiles = ${policy.maximum_certificate_files}\n` +
		`\tstatic let maximumPACSourceBytes = ${proxy.native_pac.max_script_bytes}\n` +
		`\tstatic let maximumPACRedirects = ${proxy.redirects.max_hops}\n` +
		`\tstatic let pacSourceRoute = ${literal(source.route)}\n` +
		`\tstatic let pacSourceCredentials = ${literal(source.credentials)}\n` +
		`\tstatic let pacSourceCredentialScope = ${literal(source.credential_scope)}\n` +
		`\tstatic let pacSourceSchemes = ${literal(source.allowed_schemes)}\n` +
		`\tstatic let pacSourceStatus = ${source.required_status}\n` +
		`\tstatic let pacSourceEncodings = ${literal(source.encodings)}\n` +
		`\tstatic let pacSourceStrictDecoding = ${source.strict_decoding}\n` +
		`\tstatic let pacSourceForbidsDowngrade = ${source.forbid_https_downgrade}\n` +
		`\tstatic let pacUnavailableFallbackStages: Set<String> = ${literal(fallback.stages)}\n` +
		'}\n'
	);
}

function renderOutputs(bootstrapBytes, proxyBytes, environmentBytes) {
	// Standalone Go extraction needs the same physical embed inputs as the
	// native producer. Keep their bytes owned by the canonical JSON policies.
	if (!Buffer.isBuffer(environmentBytes)) throw new Error('Serve environment bytes are required.');
	strictJSON(environmentBytes);
	const go = repoAbs('ergoptia.shared', 'core/network/native/go/native_http');
	return new Map([
		[output, Buffer.from(render(bootstrapBytes, proxyBytes))],
		[path.join(go, 'managed_ollama_bootstrap.json'), bootstrapBytes],
		[path.join(go, 'proxy_policy.json'), proxyBytes],
		[path.join(go, 'managed_ollama_environment.json'), environmentBytes]
	]);
}

function generate() {
	const outputs = renderOutputs(
		fs.readFileSync(path.join(shared, 'ai/data/managed_ollama_bootstrap.json')),
		fs.readFileSync(path.join(shared, 'core/network/data/proxy_policy.json')),
		fs.readFileSync(path.join(shared, 'ai/data/managed_ollama_environment.json'))
	);
	for (const [file, bytes] of outputs) {
		if (process.argv.includes('--check')) {
			if (!fs.readFileSync(file).equals(bytes)) throw new Error('Bootstrap policy drift.');
		} else {
			fs.mkdirSync(path.dirname(file), { recursive: true });
			fs.writeFileSync(file, bytes);
		}
	}
}

if (require.main === module) generate();
module.exports = { render, renderOutputs };
