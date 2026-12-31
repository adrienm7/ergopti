// tools/test/linux-feature-parity.cjs

/**
 * ============================================================================
 * MODULE: Linux Feature Parity Evidence
 * DESCRIPTION:
 * Projects every generated Linux feature claim into explicit implementation
 * and proof dimensions. Missing proof is recorded as unverified, never inferred
 * from a declaration or a source-code reference.
 * ============================================================================
 */

'use strict';

const fs = require('fs');
const path = require('path');
const repoPaths = require('../lib/repo-paths.cjs');

const STATES = new Set(['yes', 'no', 'not_applicable', 'unverified']);
const PROOF_TIERS = new Set(['declaration', 'unit', 'integration', 'os', 'hardware']);
const EVIDENCE_FIELDS = [
	'registered',
	'production_caller',
	'persisted',
	'applied',
	'hardware_proven',
	'proof_tier',
	'intentional',
	'evidence'
];

function fail(message) {
	throw new Error(message);
}

function parsePlatforms(raw) {
	return (raw.match(/"([^"]+)"/g) || []).map((value) => value.slice(1, -1));
}

/** Refuses a table with a row its pattern does not read: it would be left out unseen. */
function requireEveryRow(table, read, side) {
	const written = (table.match(/\bpath\s*=/g) || []).length;
	if (written !== read)
		fail(`Linux generated manifest has ${written} ${side} rows, ${read} of them readable`);
}

function parseLinuxManifest(source) {
	const featureStart = source.indexOf('M.features = {');
	const unavailableStart = source.indexOf('M.unavailable = {');
	if (featureStart < 0 || unavailableStart < featureStart) {
		fail('Linux generated manifest has no features/unavailable boundary');
	}

	const supported = [];
	const supportedSource = source.slice(featureStart, unavailableStart);
	for (const match of supportedSource.matchAll(/\bpath\s*=\s*"([^"]+)"/g)) {
		supported.push({ path: match[1] });
	}

	const unavailable = [];
	const unavailableSource = source.slice(unavailableStart);
	const row =
		/path\s*=\s*"([^"]+)"[^\n]*reason_key\s*=\s*"([^"]*)"[^\n]*platforms\s*=\s*\{([^}]*)\}/g;
	for (const match of unavailableSource.matchAll(row)) {
		unavailable.push({ path: match[1], reason_key: match[2], platforms: parsePlatforms(match[3]) });
	}
	requireEveryRow(supportedSource, supported.length, 'supported');
	requireEveryRow(unavailableSource, unavailable.length, 'unavailable');
	if (supported.length === 0 || unavailable.length === 0) {
		fail('Linux generated manifest yielded an empty supported or unavailable set');
	}
	return { supported, unavailable };
}

function inferredReason(feature) {
	if (feature.reason_key) return { kind: 'declared_reason', key: feature.reason_key };
	const platforms = [...feature.platforms].sort().join(',');
	if (platforms === 'ahk,hs') return { kind: 'linux_parity_gap', key: '' };
	if (platforms === 'ahk') return { kind: 'windows_specific', key: '' };
	if (platforms === 'hs') return { kind: 'macos_specific', key: '' };
	return { kind: 'platform_restricted', key: '' };
}

/** A declared path, its folder named by a manifest id (`{ergoptia.linux}/...`) or not. */
function expandedPath(declared) {
	return typeof declared === 'string' ? repoPaths.expand(declared) : declared;
}

function validateSupportedEvidence(featurePath, evidence, rootDirectory) {
	for (const field of EVIDENCE_FIELDS) {
		if (!Object.hasOwn(evidence, field)) fail(`${featurePath} is missing evidence field ${field}`);
	}
	for (const field of [
		'registered',
		'production_caller',
		'persisted',
		'applied',
		'hardware_proven'
	]) {
		if (!STATES.has(evidence[field]))
			fail(`${featurePath}.${field} has invalid state ${evidence[field]}`);
	}
	if (!PROOF_TIERS.has(evidence.proof_tier)) {
		fail(`${featurePath}.proof_tier has invalid value ${evidence.proof_tier}`);
	}
	if (typeof evidence.intentional !== 'boolean') fail(`${featurePath}.intentional must be boolean`);
	if (!Array.isArray(evidence.evidence)) fail(`${featurePath}.evidence must be an array`);
	const upgraded =
		evidence.proof_tier !== 'declaration' ||
		['registered', 'production_caller', 'persisted', 'applied', 'hardware_proven'].some(
			(field) => evidence[field] === 'yes'
		);
	if (upgraded && evidence.evidence.length === 0) {
		fail(`${featurePath} claims proof without a tracked evidence path`);
	}
	for (const relativePath of evidence.evidence.map(expandedPath)) {
		if (typeof relativePath !== 'string' || relativePath === '') {
			fail(`${featurePath} has an invalid evidence path`);
		}
		if (!fs.existsSync(path.join(rootDirectory, repoPaths.expand(relativePath)))) {
			fail(`${featurePath} evidence path does not exist: ${relativePath}`);
		}
	}
}

function buildParityRows({ manifest, evidenceConfig, rootDirectory }) {
	if (evidenceConfig.schema_version !== 2) fail('Linux evidence schema_version must be 2');
	if (typeof evidenceConfig.owner !== 'string' || evidenceConfig.owner === '') {
		fail('Linux evidence owner must be non-empty');
	}
	if (
		!evidenceConfig.supported_defaults ||
		!evidenceConfig.evidence_groups ||
		!evidenceConfig.overrides
	) {
		fail('Linux evidence must define supported_defaults, evidence_groups, and overrides');
	}
	validateSupportedEvidence('supported_defaults', evidenceConfig.supported_defaults, rootDirectory);

	const parsed = parseLinuxManifest(manifest);
	const supportedPaths = new Set(parsed.supported.map((feature) => feature.path));
	const unavailablePaths = new Set(parsed.unavailable.map((feature) => feature.path));
	const groupedEvidence = new Map();
	for (const [groupName, group] of Object.entries(evidenceConfig.evidence_groups)) {
		if (!group || !Array.isArray(group.members) || group.members.length === 0) {
			fail(`Linux evidence group ${groupName} must declare non-empty members`);
		}
		const { members, ...groupOverride } = group;
		const implementation = { ...evidenceConfig.supported_defaults, ...groupOverride };
		validateSupportedEvidence(`evidence_groups.${groupName}`, implementation, rootDirectory);
		for (const featurePath of members) {
			if (!supportedPaths.has(featurePath)) {
				if (unavailablePaths.has(featurePath)) {
					fail(`Linux evidence group ${groupName} targets unavailable path ${featurePath}`);
				}
				fail(`Linux evidence group ${groupName} names unknown path ${featurePath}`);
			}
			if (groupedEvidence.has(featurePath)) {
				fail(`Linux feature ${featurePath} belongs to more than one evidence group`);
			}
			groupedEvidence.set(featurePath, implementation);
		}
	}

	const paths = new Set();
	const rows = [];
	for (const feature of parsed.supported) {
		if (paths.has(feature.path)) fail(`duplicate Linux feature path ${feature.path}`);
		paths.add(feature.path);
		const override = evidenceConfig.overrides[feature.path] || {};
		const implementation = {
			...evidenceConfig.supported_defaults,
			...(groupedEvidence.get(feature.path) || {}),
			...override
		};
		validateSupportedEvidence(feature.path, implementation, rootDirectory);
		rows.push({
			path: feature.path,
			status: 'claimed_supported',
			owner: evidenceConfig.owner,
			declared: true,
			reason: { kind: 'declared_for_linux', key: '' },
			...implementation
		});
	}
	for (const feature of parsed.unavailable) {
		if (paths.has(feature.path))
			fail(`Linux path is both supported and unavailable: ${feature.path}`);
		paths.add(feature.path);
		const reason = inferredReason(feature);
		rows.push({
			path: feature.path,
			status: 'unavailable',
			owner: evidenceConfig.owner,
			declared: false,
			reason,
			registered: 'no',
			production_caller: 'no',
			persisted: 'no',
			applied: 'no',
			hardware_proven: 'no',
			proof_tier: 'declaration',
			intentional: reason.kind !== 'linux_parity_gap',
			evidence: []
		});
	}
	for (const featurePath of Object.keys(evidenceConfig.overrides)) {
		if (!paths.has(featurePath)) fail(`Linux evidence override names unknown path ${featurePath}`);
		if (rows.find((row) => row.path === featurePath)?.status !== 'claimed_supported') {
			fail(`Linux evidence override targets unavailable path ${featurePath}`);
		}
	}
	return rows.sort((left, right) => left.path.localeCompare(right.path));
}

function summarize(rows) {
	const count = (predicate) => rows.filter(predicate).length;
	return {
		total: rows.length,
		claimed_supported: count((row) => row.status === 'claimed_supported'),
		unavailable: count((row) => row.status === 'unavailable'),
		parity_gaps: count((row) => row.reason.kind === 'linux_parity_gap'),
		proven_above_declaration: count((row) => row.proof_tier !== 'declaration'),
		hardware_proven: count(
			(row) => row.status === 'claimed_supported' && row.hardware_proven === 'yes'
		),
		hardware_pending: count(
			(row) =>
				row.status === 'claimed_supported' && ['no', 'unverified'].includes(row.hardware_proven)
		),
		unverified_supported: count(
			(row) =>
				row.status === 'claimed_supported' &&
				[row.registered, row.production_caller, row.persisted, row.applied].some(
					(state) => state === 'unverified'
				)
		)
	};
}

module.exports = { buildParityRows, parseLinuxManifest, summarize };
