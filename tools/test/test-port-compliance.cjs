// tools/test/test-port-compliance.cjs

/**
 * ==============================================================================
 * MODULE: Port Contract Single-Source Compliance Tests
 * DESCRIPTION:
 * Enforces that the generated common/core/ports/_generated/contracts.json is the one and only
 * source of truth for the port method/arity surface, and that the AHK driver's
 * hand-written ADAPTER_* dispatch maps stay in sync with it.
 *
 * Previously this script validated a hand-typed table of JS adapter stubs
 * (HS_ADAPTERS) — itself a fourth mirror of the contract that had to be kept in
 * sync by hand. That mirror is gone: contracts.json is now projected directly
 * from the spec.js files by tools/codegen/settings/codegen-contracts-json.cjs, and the
 * macOS + Linux drivers validate their real adapters against that JSON at
 * runtime in their own Lua suites.
 *
 * FEATURES & RATIONALE:
 * 1. Freshness gate: re-projects the contracts from the spec.js files and diffs
 *    against the committed contracts.json. A spec change that forgets to run
 *    `npm run codegen:contracts` fails CI loudly instead of letting the JSON go
 *    stale (which would silently weaken every downstream compliance check).
 * 2. AHK ADAPTER_* parity: the AHK adapters expose `global ADAPTER_<NAME> :=
 *    Map("method", Func, …)` dispatch maps. We text-parse each adapter file and
 *    assert every map key is a declared contract method, and that no required
 *    method is missing — catching renames/typos/drift against the single source
 *    without needing an AHK runtime.
 * ==============================================================================
 */

'use strict';

const fs = require('fs');
const path = require('path');
const {
	buildContracts,
	buildEnums,
	serialise
} = require('../codegen/settings/codegen-contracts-json.cjs');
const { shared } = require('../lib/paths.cjs');

const ROOT = path.join(__dirname, '../..');
const CONTRACTS_PATH = shared('core/ports/_generated/contracts.json');
const AHK_ADAPTERS_DIRS = [
	path.join(ROOT, 'apps/ergoptia/src/windows/updater/adapters'),
	path.join(ROOT, 'apps/ergoptia/src/windows/shortcuts/adapters'),
	path.join(ROOT, 'apps/ergoptia/src/windows/layouts/adapters'),
	path.join(ROOT, 'apps/ergoptia/src/windows/hotstrings/adapters'),
	path.join(ROOT, 'apps/ergoptia/src/windows/diagnostics/adapters'),
	path.join(ROOT, 'apps/ergoptia/src/windows/clipboard/adapters'),
	path.join(ROOT, 'apps/ergoptia/src/windows/apps/adapters'),
	path.join(ROOT, 'apps/ergoptia/src/windows/ai/adapters'),
	path.join(ROOT, 'apps/ergoptia/src/windows/tray/adapters'),
	path.join(ROOT, 'apps/ergoptia/src/windows/platform/system'),
	path.join(ROOT, 'apps/ergoptia/src/windows/platform/input'),
	path.join(ROOT, 'apps/ergoptia/src/windows/platform/focus'),
	path.join(ROOT, 'apps/ergoptia/src/windows/core/ui/adapters'),
	path.join(ROOT, 'apps/ergoptia/src/windows/core/process/adapters'),
	path.join(ROOT, 'apps/ergoptia/src/windows/core/network/adapters'),
	path.join(ROOT, 'apps/ergoptia/src/windows/core/lifecycle'),
	path.join(ROOT, 'apps/ergoptia/src/windows/core/fs/adapters'),
	path.join(ROOT, 'apps/ergoptia/src/windows/core/events'),
	path.join(ROOT, 'apps/ergoptia/src/windows/core/crypto')
];

const PASS = '✓';
const FAIL = '✗';

let totalPass = 0;
let totalFail = 0;

function pass(msg) {
	console.log(`  ${PASS}  ${msg}`);
	totalPass++;
}
function fail(msg, detail) {
	console.log(`  ${FAIL}  ${msg}`);
	if (detail) for (const d of detail) console.log(`       - ${d}`);
	totalFail++;
}

// ==================================================
// ==================================================
// ======= 1/ Freshness Gate ========================
// ==================================================
// ==================================================

console.log('\nPort contract single-source compliance');
console.log('='.repeat(50));

// Compare line-ending-normalised so the gate is robust to git autocrlf:
// contracts.json has no explicit .gitattributes eol rule, so it is checked out
// CRLF on Windows while the codegen always emits LF — a raw compare would then
// report a false "stale" on Windows checkouts.
const normalizeEol = (s) => s.replace(/\r\n/g, '\n');
const committed = fs.existsSync(CONTRACTS_PATH) ? fs.readFileSync(CONTRACTS_PATH, 'utf8') : null;
const regenerated = serialise(buildContracts(), buildEnums());

if (committed === null) {
	fail('contracts.json exists', ['file not found — run `npm run codegen:contracts`']);
} else if (normalizeEol(committed) !== normalizeEol(regenerated)) {
	fail('contracts.json is up to date with common/core/ports/*.spec.js', [
		'contracts.json is STALE — run `npm run codegen:contracts` and commit the result'
	]);
} else {
	pass('contracts.json is up to date with the spec.js single source');
}

// Parse whichever contracts we trust as the source for the parity check below:
// the regenerated projection (so the check is meaningful even if the committed
// file is stale).
const contracts = JSON.parse(regenerated).ports;

// ==================================================
// ==================================================
// ======= 2/ Port → ADAPTER_ Name Mapping ==========
// ==================================================
// ==================================================

/**
 * Converts a PascalCase port name to the UPPER_SNAKE suffix used by the AHK
 * ADAPTER_* globals (e.g. "HttpClient" → "HTTP_CLIENT", "KeyState" →
 * "KEY_STATE").
 * @param {string} pascal
 * @returns {string}
 */
function pascalToUpperSnake(pascal) {
	return pascal
		.replace(/([a-z0-9])([A-Z])/g, '$1_$2')
		.replace(/([A-Z]+)([A-Z][a-z])/g, '$1_$2')
		.toUpperCase();
}

// Build UPPER_SNAKE → portName lookup for every known port.
const snakeToPort = {};
for (const portName of Object.keys(contracts)) {
	snakeToPort[pascalToUpperSnake(portName)] = portName;
}

// ==================================================
// ==================================================
// ======= 3/ AHK ADAPTER_* Parity ==================
// ==================================================
// ==================================================

/**
 * Extracts every `global ADAPTER_<NAME> := Map( … )` block from an AHK source
 * file and returns { NAME: [methodKeys] }.
 * @param {string} src
 * @returns {Object<string,string[]>}
 */
function parseAdapterMaps(src) {
	const maps = {};
	const re = /global\s+ADAPTER_([A-Z_]+)\s*:=\s*Map\(([\s\S]*?)\)/g;
	let m;
	while ((m = re.exec(src)) !== null) {
		const name = m[1];
		const body = m[2];
		// Map keys are the double-quoted tokens; values are bare Func identifiers.
		const keys = [];
		const keyRe = /"([^"]+)"/g;
		let k;
		while ((k = keyRe.exec(body)) !== null) keys.push(k[1]);
		maps[name] = keys;
	}
	return maps;
}

const ahkFiles = AHK_ADAPTERS_DIRS.flatMap((dir) =>
	fs
		.readdirSync(dir)
		.filter((f) => f.endsWith('.ahk'))
		.map((f) => path.join(dir, f))
);

let adapterMapCount = 0;
const coveredPorts = new Set();
for (const file of ahkFiles) {
	const src = fs.readFileSync(file, 'utf8');
	const maps = parseAdapterMaps(src);
	for (const [name, keys] of Object.entries(maps)) {
		adapterMapCount++;
		const portName = snakeToPort[name];
		if (!portName) {
			fail(`ADAPTER_${name}: maps to a known port`, [
				`no port contract matches ADAPTER_${name} (expected one of ${Object.keys(snakeToPort).join(', ')})`
			]);
			continue;
		}
		coveredPorts.add(portName);
		const contractMethods = Object.keys(contracts[portName].methods);
		const requiredMethods = contractMethods.filter(
			(mth) => contracts[portName].methods[mth].required
		);

		const violations = [];
		// Every map key must be a declared contract method (no drift/typos).
		for (const key of keys) {
			if (!contractMethods.includes(key)) {
				violations.push(`unknown method "${key}" not in ${portName} contract`);
			}
		}
		// Every required method must be present in the dispatch map.
		for (const req of requiredMethods) {
			if (!keys.includes(req)) {
				violations.push(`missing required method "${req}"`);
			}
		}

		if (violations.length === 0) {
			pass(`ADAPTER_${name} ⇄ ${portName} (${keys.length} method(s))`);
		} else {
			fail(`ADAPTER_${name} ⇄ ${portName}`, violations);
		}
	}
}

if (adapterMapCount === 0) {
	fail('AHK ADAPTER_* maps found', [
		'no ADAPTER_* Map() definitions parsed — parser or layout drift'
	]);
}

// Completeness gate: every port whose adapter file exists in adapters/ must
// declare an ADAPTER_ dispatch map. The original test only validated maps that
// were present, so a deleted or renamed map passed silently; this catches it.
// Ports implemented outside adapters/ (e.g. TooltipRenderer lives in ui/tooltip)
// have no adapter file and are reported as informational, not failures.
const failBeforeCompleteness = totalFail;
const portsImplementedElsewhere = [];
for (const portName of Object.keys(contracts)) {
	if (coveredPorts.has(portName)) continue;
	const adapterName = pascalToUpperSnake(portName).toLowerCase();
	const adapterFile =
		AHK_ADAPTERS_DIRS.map((dir) => path.join(dir, `${adapterName}.ahk`)).find((f) =>
			fs.existsSync(f)
		) || path.join(AHK_ADAPTERS_DIRS[0], `${adapterName}.ahk`);
	if (fs.existsSync(adapterFile)) {
		fail(`${portName}: adapter file declares an ADAPTER_ map`, [
			`${path.basename(adapterFile)} exists but has no global ADAPTER_${pascalToUpperSnake(portName)} := Map(…) — a missing dispatch map silently weakens the contract gate`
		]);
	} else {
		portsImplementedElsewhere.push(portName);
	}
}
if (totalFail === failBeforeCompleteness) {
	const elsewhere = portsImplementedElsewhere.length
		? ` (${portsImplementedElsewhere.length} outside adapters/: ${portsImplementedElsewhere.join(', ')})`
		: '';
	pass(
		`completeness: every adapter file declares its ADAPTER_ map — ${coveredPorts.size}/${Object.keys(contracts).length} ports covered${elsewhere}`
	);
}

// ==================================================
// ==================================================
// ======= 4/ HTTP Redirect Header Inventory ========
// ==================================================
// ==================================================

// Linux consumes the canonical list. Pin the existing macOS native owner's
// inventory until it can adopt the shared binding without changing its gates.
const redirectPolicy = JSON.parse(
	fs.readFileSync(shared('core/network/data/http/redirect_policy.json'), 'utf8')
);
const sensitiveHeaders = redirectPolicy.sensitive_headers;
const validHeaderInventory =
	Array.isArray(sensitiveHeaders) &&
	sensitiveHeaders.length > 0 &&
	sensitiveHeaders.every((name) => typeof name === 'string' && /^[a-z][a-z0-9-]*$/.test(name)) &&
	new Set(sensitiveHeaders).size === sensitiveHeaders.length;
if (validHeaderInventory) pass('HTTP redirect sensitive-header inventory is valid and unique');
else fail('HTTP redirect sensitive-header inventory is valid and unique');

const macHttpSource = fs.readFileSync(
	path.join(ROOT, 'apps/ergoptia/src/macos/core/network/adapters/http_client.lua'),
	'utf8'
);
const macHeaderBlock = macHttpSource.match(/local SENSITIVE_HEADERS = \{([\s\S]*?)\n\}/);
const macHeaders = macHeaderBlock
	? [...macHeaderBlock[1].matchAll(/\["([^"]+)"\]\s*=\s*true/g)].map((match) => match[1])
	: [];
if (
	validHeaderInventory &&
	JSON.stringify([...sensitiveHeaders].sort()) === JSON.stringify(macHeaders.sort())
) {
	pass('macOS native redirect header inventory matches the shared policy');
} else {
	fail('macOS native redirect header inventory matches the shared policy', [
		'credential inventory drift or unrecognized native table'
	]);
}

// The hop limit is pinned the same way: the native owner keeps a literal so
// loading the adapter never reads the shared tree.
const macMaxRedirects = macHttpSource.match(/^local MAX_REDIRECTS = (\d+)$/m);
if (macMaxRedirects && Number(macMaxRedirects[1]) === redirectPolicy.buffered_get.max_hops) {
	pass('macOS native redirect hop limit matches the shared policy');
} else {
	fail('macOS native redirect hop limit matches the shared policy', [
		'MAX_REDIRECTS must equal buffered_get.max_hops of core/network/data/http/redirect_policy.json'
	]);
}

// ==================================================
// ==================================================
// ======= 5/ HTTP Header Byte Boundary =============
// ==================================================
// ==================================================

// The byte inventory belongs to the common HTTP contract. Header config
// escaping alone cannot protect the wire boundary after native decoding.
const headerPolicy = JSON.parse(
	fs.readFileSync(shared('core/network/data/http/header_policy.json'), 'utf8')
);
const forbiddenHeaderBytes = headerPolicy.forbidden_bytes;
if (
	Array.isArray(forbiddenHeaderBytes) &&
	forbiddenHeaderBytes.every((byte) => Number.isInteger(byte) && byte >= 0 && byte <= 255) &&
	new Set(forbiddenHeaderBytes).size === forbiddenHeaderBytes.length &&
	JSON.stringify([...forbiddenHeaderBytes].sort((a, b) => a - b)) === '[0,10,13]'
) {
	pass('HTTP header policy refuses NUL, LF and CR without rejecting legal tabs');
} else {
	fail('HTTP header policy refuses NUL, LF and CR without rejecting legal tabs');
}

// ==================================================
// ==================================================
// ======= 6/ HTTP Transport Scheme Boundary ========
// ==================================================
// ==================================================

const transportPolicy = JSON.parse(
	fs.readFileSync(shared('core/network/data/http/transport_policy.json'), 'utf8')
);
const httpSchemes = transportPolicy.allowed_schemes;
if (
	Array.isArray(httpSchemes) &&
	new Set(httpSchemes).size === httpSchemes.length &&
	JSON.stringify([...httpSchemes].sort()) === '["http","https"]'
) {
	pass('HTTP transport policy allows HTTP and HTTPS without native file protocols');
} else {
	fail('HTTP transport policy allows HTTP and HTTPS without native file protocols');
}

// ==================================================
// ==================================================
// ======= 7/ Summary ===============================
// ==================================================
// ==================================================

console.log('');
console.log(`Total: ${totalPass + totalFail} check(s) — ${totalPass} passed, ${totalFail} failed`);
console.log('');

process.exit(totalFail > 0 ? 1 : 0);
