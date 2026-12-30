// tools/test/test-repo-url-single-source.cjs

/**
 * ==============================================================================
 * MODULE: Repository URL Single Source
 * DESCRIPTION:
 * The GitHub owner and repository of Ergopti live in
 * {updater}/data/defaults.json. Every link the
 * app builds (releases, changelog, bug reports, feature requests) derives from
 * those two fields. Two kinds of drift reached users before this gate:
 * 1. a WRONG repository — the Linux service file and the demo extension
 *    pointed at github.com/ergopti/ergopti, which does not exist;
 * 2. a TYPED copy of the right one in driver code — the Linux changelog bridge
 *    hardcoded the URL and its allow-pattern, so moving the repository would
 *    have silently broken its links while every other surface followed.
 * Scans tracked files under {ergoptia}/ and {github}/. Tests,
 * corpora and the example extension (which users copy as a standalone file)
 * may spell the URL; driver code may not.
 *
 * HOSTS AND IDENTIFIERS (PAR-83):
 * The same rule covers the other typed identifiers declared once in
 * common/core/text/data/identifiers.json: the external hosts (GitHub, Ollama, Hugging
 * Face), the bundle ids, the service labels, the Ergoptia.ahk/.exe/.app
 * names and the folder of the embedded macOS engine (app.engine_bundle).
 * Their code-line copies per file are held to
 * {tools.lint}/baselines/identifier-literal-baseline.json, which may only go down
 * (`--shrink` writes a lower count back). The Lua sites of macOS and Linux read
 * common/core/text/engine/identifiers.lua, the shell scripts common/core/text/data/identifiers.sh
 * ({tools.test}/test-shell-identifiers-sourcing.cjs), the Node tools
 * {tools.lib}/product/identifiers.cjs and the Swift tests Identifiers.generated.swift.
 * What stays in the baseline has no generated copy to read (AHK, PowerShell,
 * C++, Objective-C, the SwiftPM manifest), is a source-bound owned-runtime
 * input, or names an upstream Go module path rather than a host.
 * ==============================================================================
 */

'use strict';

const fs = require('fs');
const path = require('path');
const repoPaths = require('../lib/repo-paths.cjs');
const vm = require('vm');
const assert = require('node:assert/strict');
const { trackedUnder } = require('../lib/drivers/driver-files.cjs');
const { runnerPath } = require('../lib/drivers/driver-tests.cjs');

const ROOT = repoPaths.REPO_ROOT;
const SP = repoPaths.expand('{ergoptia}/src');
const DEFAULTS = `${SP}/common/updater/data/defaults.json`;
const { owner, repo } = JSON.parse(fs.readFileSync(path.join(ROOT, DEFAULTS), 'utf8')).github;

// Source files whose URLs are executable logic rather than documentation
const CODE_EXTENSIONS = new Set([
	'.lua',
	'.ahk',
	'.js',
	'.cjs',
	'.mjs',
	'.swift',
	'.ps1',
	'.sh',
	'.py'
]);

// Paths allowed to spell the canonical URL: fixtures, tests and the example
// extension users copy as a self-contained file
const EXAMPLE_EXTENSION = new RegExp(String.raw`^${repoPaths.expand('{ergoptia.extensions}')}/`);
// The Linux layout installer users pipe from GitHub: it runs before anything
// else is fetched, so it cannot read the defaults and holds the one typed copy,
// which the check below pins to them.
const PASTED_INSTALLER = repoPaths.rel('ergopti.linux.xkb_installation', 'install.sh');
const pastedInstallerUrl = /^REPO_URL="([^"]+)"$/m.exec(
	fs.readFileSync(path.join(ROOT, PASTED_INSTALLER), 'utf8')
);
assert.equal(
	pastedInstallerUrl && pastedInstallerUrl[1],
	`https://github.com/${owner}/${repo}.git`,
	`${PASTED_INSTALLER} must clone the repository of ${DEFAULTS}`
);

// Only canonical test trees hold intentional foreign and copied URLs: a nested
// directory named tests inside production code must not escape either policy.
const FIXTURE_PATH = new RegExp(
	String.raw`^${repoPaths.expand('{ergoptia}')}/src/(?:(?:windows|macos|linux|common)/tests|common/lua/test)/`
);

/** Classifies the canonical test trees without admitting adjacent owners. */
function isFixturePath(file) {
	return FIXTURE_PATH.test(runnerPath(file));
}

// Self-test: canonical roots are fixtures; a production folder named tests is not.
for (const [file, expected] of [
	[repoPaths.expand('{ergoptia.linux}/tests/unit/x.lua'), true],
	[repoPaths.expand('{ergoptia.shared}/tests/x_contract.lua'), true],
	[repoPaths.expand('{ergoptia.macos}/modules/tests/x.lua'), false],
	[repoPaths.rel('lab.ui', 'tests/x.js'), false]
])
	assert.equal(isFixturePath(file), expected, `fixture classification of ${file}`);

// A generator's committed output (windows/_generated/exe_version_info.ahk names
// the issue tracker {tools.lib}/product/app-metadata.cjs derives from the defaults).
const GENERATED_OUTPUT = new RegExp(
	String.raw`^${repoPaths.expand('{ergoptia}')}/src/(?:windows|macos|linux|common)/(?:[^/]+/)*_generated/`
);

// Any GitHub repository whose name is an Ergopti one; "%." is the Lua pattern
// spelling of the dot, which the changelog allow-pattern used
const ERGOPTI_REPO = /github(?:\.|%\.)com\/(?:repos\/)?([A-Za-z0-9-]+)\/(ergopti[A-Za-z0-9_-]*)/gi;

const escapeRegex = (text) => text.replace(/[.*+?^${}()|[\]\\]/g, '\\$&');
const CANONICAL = new RegExp(
	`github(?:\\.|%\\.)com\\/(?:repos\\/)?${escapeRegex(owner)}\\/${escapeRegex(repo)}(?![A-Za-z0-9_-])`,
	'i'
);

/** Applies the same URL policy to indexed source and its adversarial controls. */
function violations(file, text) {
	const errors = [];
	const fixture = isFixturePath(file);
	// Generated output spells what its generator derived from the defaults, as the
	// identifier scan below already admits; its generator is held to the rule.
	const literalAllowed =
		fixture ||
		EXAMPLE_EXTENSION.test(file) ||
		file === PASTED_INSTALLER ||
		GENERATED_OUTPUT.test(file);
	text.split('\n').forEach((line, index) => {
		for (const match of fixture ? [] : line.matchAll(ERGOPTI_REPO)) {
			if (
				match[1].toLowerCase() !== owner.toLowerCase() ||
				match[2].toLowerCase() !== repo.toLowerCase()
			) {
				errors.push(`${file}:${index + 1}: ${match[0]} is not the repository ${owner}/${repo}`);
			}
		}
		if (CODE_EXTENSIONS.has(path.extname(file)) && !literalAllowed && CANONICAL.test(line)) {
			errors.push(`${file}:${index + 1}: a typed repository URL — derive it from ${DEFAULTS}`);
		}
	});
	return errors;
}

const canonicalUrl = `https://github.com/${owner}/${repo}`;
const foreignUrl = `https://github.com/${owner}-other/${repo}`;
// Generated output may carry the derived URL; a hand-written sibling may not.
assert.deepEqual(
	violations(repoPaths.expand('{ergoptia.windows}/_generated/x.ahk'), canonicalUrl),
	[]
);
assert.equal(
	violations(repoPaths.expand('{ergoptia.windows}/x_generated/x.ahk'), canonicalUrl).length,
	1
);
assert.equal(violations(repoPaths.expand('{ergoptia.windows}/x.ahk'), canonicalUrl).length, 1);

// Classify complete fixture roots, never a filename that production can inherit.
const TEST_ROOT_CASES = [
	repoPaths.expand('{ergoptia.windows}/tests/'),
	repoPaths.expand('{ergoptia.macos}/tests/'),
	repoPaths.expand('{ergoptia.linux}/tests/'),
	repoPaths.expand('{ergoptia.shared}/tests/'),
	repoPaths.expand('{ergoptia.shared}/tests/lua/')
];
const repeatedForeignUrl = `https://github.com/foreign-${owner}/${repo}-fork`;
const probeText = `${canonicalUrl}\n${canonicalUrl}\n${repeatedForeignUrl} ${repeatedForeignUrl}`;
for (const root of TEST_ROOT_CASES) {
	for (const suffix of ['repository_url_contract.lua', 'renamed/deep/url_probe.lua']) {
		const file = root + suffix;
		assert.deepEqual(violations(file, probeText), [], `${file} is test data`);
	}
}
for (const file of [
	repoPaths.expand('{ergoptia.shared}/repository_url_contract.lua'),
	repoPaths.expand('{ergoptia.shared}/test_support/url_probe.lua'),
	repoPaths.expand('{ergoptia.windows}/modules/tests/url_probe.lua'),
	repoPaths.expand('{ergoptia.linux}/platform/test/url_probe.lua'),
	repoPaths.expand('{github}/scripts/tests/url_probe.js')
]) {
	assert.deepEqual(
		violations(file, probeText),
		[
			`${file}:1: a typed repository URL — derive it from ${DEFAULTS}`,
			`${file}:2: a typed repository URL — derive it from ${DEFAULTS}`,
			`${file}:3: github.com/foreign-${owner}/${repo}-fork is not the repository ${owner}/${repo}`,
			`${file}:3: github.com/foreign-${owner}/${repo}-fork is not the repository ${owner}/${repo}`
		],
		`${file} must retain both production rules and every occurrence`
	);
}
const extension = repoPaths.expand('{ergoptia.extensions}/example.lua');
assert.deepEqual(violations(extension, canonicalUrl), []);
assert.equal(
	violations(extension, repeatedForeignUrl).length,
	1,
	'standalone examples may copy the canonical URL but still reject a foreign repository'
);

for (const [name, file, text, count] of [
	[
		'shared contract fixture',
		`${SP}/common/tests/lua/repository_url_contract.lua`,
		canonicalUrl + '\n' + foreignUrl,
		0
	],
	[
		'driver fixture',
		`${SP}/macos/tests/unit/test_repository.lua`,
		canonicalUrl + '\n' + foreignUrl,
		0
	],
	[
		'adjacent shared owner literal',
		`${SP}/common/updater/engine/repository_url.lua`,
		canonicalUrl,
		1
	],
	[
		'adjacent shared owner foreign URL',
		`${SP}/common/updater/engine/repository_url.lua`,
		foreignUrl,
		1
	],
	['test-like directory', `${SP}/common/test_owner/repository_url.lua`, canonicalUrl, 1],
	['test-like filename', `${SP}/common/test.lua`, foreignUrl, 1],
	['other Lua test directory', `${SP}/macos/test/repository_url.lua`, canonicalUrl, 1],
	['standalone example', `${SP}/extensions/example.lua`, canonicalUrl, 0],
	['standalone example foreign URL', `${SP}/extensions/example.lua`, foreignUrl, 1]
]) {
	assert.equal(violations(file, text).length, count, `repository source role: ${name}`);
}

// Exercise classification through the same policy used by the tracked scan.
// A nearby product directory must keep both canonical and foreign checks.
const controlSource = `local canonical = "https://github.com/${owner}/${repo}"
local foreign = "https://github.com/foreign-owner/${repo}"`;
for (const fixture of [
	repoPaths.expand('{ergoptia.linux}/tests/unit/repository_contract.lua'),
	repoPaths.expand('{ergoptia.shared}/tests/repository_contract.lua')
]) {
	assert.deepEqual(violations(fixture, controlSource), [], fixture);
}
for (const product of [
	repoPaths.rel('updater', 'engine/repository_url.lua'),
	repoPaths.expand('{ergoptia.shared}/test_support/repository_url.lua')
]) {
	const found = violations(product, controlSource);
	assert.equal(found.length, 2, product);
	assert.match(found[0], /a typed repository URL/);
	assert.match(found[1], /is not the repository/);
}

const files = trackedUnder([SP, '.github']);

/**
 * Applies both URL policies to every tracked text source. A read error is
 * thrown, never skipped: a refused source must not vanish from the coverage.
 * @param {string[]} list Git-listed repository-relative paths.
 * @param {(file: string) => string} read Reads one source as UTF-8.
 * @returns {{failures: string[], scanned: number}} Policy results and scan count.
 */
function scanTrackedFiles(list, read) {
	const found = [];
	let count = 0;
	for (const file of list) {
		if (
			/\.(png|jpe?g|gif|ico|icns|woff2?|ttf|otf|dll|exe|zip|gz|sqlite|db|bin|dylib|so)$/i.test(file)
		)
			continue;
		const text = read(file);
		count++;
		// Contract fixtures intentionally spell foreign links a parser must refuse.
		// Production owners still retain both the repository and literal checks.
		found.push(...violations(file, text));
	}
	return { failures: found, scanned: count };
}

// Self-test: a refused read propagates instead of shrinking the coverage.
assert.throws(
	() =>
		scanTrackedFiles([repoPaths.expand('{ergoptia.linux}/modules/x.lua')], () => {
			throw Object.assign(new Error('controlled read refusal'), { code: 'EACCES' });
		}),
	/controlled read refusal/
);

/** Reads an indexed text source without hiding filesystem failures. */
function readTrackedSource(file) {
	return fs.readFileSync(path.join(ROOT, file), 'utf8');
}

const { failures, scanned } = scanTrackedFiles(files, readTrackedSource);

// ==================================================
// ======= 1/ Hosts, Bundle Ids and App Names =======
// ==================================================

const IDENTIFIERS_REL = repoPaths.expand('{ergoptia.shared}/core/text/data/identifiers.json');
const BASELINE_REL = repoPaths.expand('{tools.lint}/baselines/identifier-literal-baseline.json');
const identifiers = JSON.parse(fs.readFileSync(path.join(ROOT, IDENTIFIERS_REL), 'utf8'));
const IDENTIFIER_SOURCE = /\.(lua|js|cjs|mjs|ahk|swift|sh|py|ps1|go|mm|hpp|cpp)$/;
// Tests, vendored code, generated copies and the maintainer's diagnostics may
// spell identifiers; so may the example extension users copy as one file.
const IDENTIFIER_EXEMPT = new RegExp(
	String.raw`(^|/)(tests?|vendor|node_modules|_generated|diagnostics)/|^${repoPaths.expand('{ergoptia}')}/src/(extensions|common/core/text/engine/identifiers\.lua|common/core/text/data/identifiers\.(py|sh))|^${repoPaths.expand('{tools.test}')}/|_test\.(py|go)$|\.generated\.swift$`
);
const COMMENT_LINE = /^\s*(--|;|\/\/|#|\*|\/\*)/;

const KIND_PATTERNS = {
	host: new RegExp(
		Object.values(identifiers.hosts)
			.map((host) => `(?<![A-Za-z0-9.-])${escapeRegex(host)}(?![A-Za-z0-9-])`)
			.join('|'),
		'g'
	),
	bundle_id_or_label: new RegExp(
		[...Object.values(identifiers.bundle_ids), ...Object.values(identifiers.service_labels)]
			.map((id) => `(?<![A-Za-z0-9.-])${escapeRegex(id)}(?![A-Za-z0-9-])`)
			.join('|'),
		'g'
	),
	app_file_name: new RegExp(
		[identifiers.app.ahk, identifiers.app.exe, identifiers.app.bundle]
			.map((name) => `(?<![A-Za-z0-9_-])${escapeRegex(name)}(?![A-Za-z0-9])`)
			.join('|'),
		'g'
	),
	// The folder of the macOS engine embedded in Contents/Frameworks: renaming
	// it is one identifiers.json value, so every typed copy left is counted.
	engine_bundle: new RegExp(
		`(?<![A-Za-z0-9_-])${escapeRegex(identifiers.app.engine_bundle)}(?![A-Za-z0-9])`,
		'g'
	)
};

/**
 * Returns the module path of the go.mod nearest above a Go source file.
 * @param {string} file Repository-relative .go path.
 * @returns {string|null} The declared module path, or null without a go.mod.
 */
function goModulePath(file) {
	for (let dir = path.dirname(file); dir && dir !== '.'; dir = path.dirname(dir)) {
		const mod = path.join(ROOT, dir, 'go.mod');
		if (fs.existsSync(mod)) {
			const declared = fs.readFileSync(mod, 'utf8').match(/^module\s+(\S+)\s*$/m);
			return declared ? declared[1] : null;
		}
	}
	return null;
}

/**
 * Tells whether a Go line imports a package of the file's own module.
 * @param {string} line Source line.
 * @param {string} module Module path from go.mod.
 * @returns {boolean}
 */
function isOwnModuleImport(line, module) {
	const spec = line.match(/^\s*(?:import\s+)?(?:[A-Za-z_][A-Za-z0-9_]*\s+)?"([^"]+)"\s*$/);
	return spec !== null && (spec[1] === module || spec[1].startsWith(module + '/'));
}

// The exemption admits only an import of the file's own module, never a host typed elsewhere.
for (const [line, admitted] of [
	['\t"example.org/m/pkg"', true],
	['import "example.org/m"', true],
	['\talias "example.org/m/pkg"', true],
	['\t"example.org/other/pkg"', false],
	['\turl := "https://example.org/m/pkg"', false]
])
	if (isOwnModuleImport(line, 'example.org/m') !== admitted)
		failures.push(`Go own-module import probe misread: ${line}`);

/** Counts the typed identifier copies on code lines, per file and kind. */
function countIdentifierLiterals() {
	const counts = {};
	const listed = trackedUnder([SP, 'tools']).filter(
		(file) =>
			IDENTIFIER_SOURCE.test(file) && !IDENTIFIER_EXEMPT.test(file) && file !== PASTED_INSTALLER
	);
	for (const file of listed) {
		const lines = fs.readFileSync(path.join(ROOT, file), 'utf8').split('\n');
		const ownModule = file.endsWith('.go') ? goModulePath(file) : null;
		for (const line of lines) {
			if (COMMENT_LINE.test(line)) continue;
			// Go imports a package of its own module by the module path go.mod
			// declares; the language fixes that spelling, so it is no typed host.
			if (ownModule && isOwnModuleImport(line, ownModule)) continue;
			for (const [kind, pattern] of Object.entries(KIND_PATTERNS)) {
				const hits = line.match(pattern);
				if (!hits) continue;
				counts[file] = counts[file] || {};
				counts[file][kind] = (counts[file][kind] || 0) + hits.length;
			}
		}
	}
	return { counts, listed: listed.length };
}

const identifierScan = countIdentifierLiterals();
if (identifierScan.listed < 500)
	failures.push(`only ${identifierScan.listed} identifier source file(s) scanned — listing broken`);
const baselinePath = path.join(ROOT, BASELINE_REL);
const baseline = JSON.parse(fs.readFileSync(baselinePath, 'utf8'));
let baselineTotal = 0;
for (const [file, kinds] of Object.entries(identifierScan.counts)) {
	for (const [kind, count] of Object.entries(kinds)) {
		const allowed = (baseline.files[file] || {})[kind] || 0;
		baselineTotal += allowed;
		if (count > allowed)
			failures.push(
				`${file}: ${count} typed ${kind} literal(s), baseline ${allowed} — derive them from ` +
					`${IDENTIFIERS_REL} (Lua: require("core.text.engine.identifiers"))`
			);
	}
}
const lowered = {};
for (const [file, kinds] of Object.entries(baseline.files)) {
	for (const [kind, allowed] of Object.entries(kinds)) {
		const count = (identifierScan.counts[file] || {})[kind] || 0;
		if (count < allowed) {
			lowered[file] = lowered[file] || {};
			lowered[file][kind] = count;
		}
	}
}
if (process.argv.includes('--shrink')) {
	// Only ever lower a count: a file that grew keeps its old allowance and fails above.
	const next = {};
	for (const [file, kinds] of Object.entries(baseline.files))
		for (const [kind, allowed] of Object.entries(kinds)) {
			const count = Math.min(allowed, (identifierScan.counts[file] || {})[kind] || 0);
			if (count > 0) (next[file] = next[file] || {})[kind] = count;
		}
	baseline.files = next;
	fs.writeFileSync(baselinePath, JSON.stringify(baseline, null, '\t') + '\n');
	console.log(`[OK] ${BASELINE_REL} rewritten from the current counts.`);
} else if (Object.keys(lowered).length > 0) {
	for (const [file, kinds] of Object.entries(lowered))
		failures.push(
			`${file}: baseline is above the ${JSON.stringify(kinds)} found — lower it with ` +
				repoPaths.expand('node {tools.test}/test-repo-url-single-source.cjs --shrink')
		);
}

// Execute the genuine scanner body with real filesystem reads, then replace
// only that native read boundary with an exact refusal. A skipped source can
// never count as a completed repository check.
const readProbe = files.find(
	(file) =>
		CODE_EXTENSIONS.has(path.extname(file)) &&
		!FIXTURE_PATH.test(file) &&
		!EXAMPLE_EXTENSION.test(file)
);
assert.ok(readProbe, 'the tracked census must contain production code for the read regression');
const readProbePath = path.join(ROOT, readProbe);
const scanSource = `${readTrackedSource.toString()}; (${scanTrackedFiles.toString()})(probeFiles, readTrackedSource)`;
const scanWorld = { ROOT, path, violations, probeFiles: [readProbe] };
const normalRead = vm.runInNewContext(scanSource, { ...scanWorld, fs });
assert.equal(normalRead.scanned, 1, 'a real readable tracked source must be counted');
assert.equal(normalRead.failures.length, 0, 'the actual production control must be valid');
const readDenied = Object.assign(new Error('Controlled tracked production read refusal.'), {
	code: 'EACCES',
	path: readProbePath
});
let refusedReads = 0;
assert.throws(
	() =>
		vm.runInNewContext(scanSource, {
			...scanWorld,
			fs: {
				...fs,
				readFileSync(file, encoding) {
					assert.equal(
						file,
						readProbePath,
						'the refusal targets the exact tracked production source'
					);
					assert.equal(encoding, 'utf8', 'the read retains its original text decoding');
					refusedReads++;
					throw readDenied;
				}
			}
		}),
	(error) => error === readDenied,
	'a tracked read refusal must escape instead of certifying partial coverage'
);
assert.equal(refusedReads, 1, 'the scanner must actually reach the refused filesystem boundary');

if (scanned < 500)
	failures.push(`only ${scanned} file(s) scanned — the tracked-file listing is broken`);

if (failures.length > 0) {
	console.error(`[FAIL] repository URL single source: ${failures.length} violation(s)`);
	for (const failure of failures) console.error(`  - ${failure}`);
	process.exit(1);
}
console.log(
	`[OK] repository URL single source: ${scanned} tracked file(s), every link derives from ${DEFAULTS}; ` +
		`${baselineTotal} typed host/id/name literal(s) held to ${BASELINE_REL}.`
);
