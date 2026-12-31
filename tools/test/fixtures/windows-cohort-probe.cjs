// tools/test/fixtures/windows-cohort-probe.cjs

/**
 * ==============================================================================
 * MODULE: Planted Key Combination Probe
 * DESCRIPTION:
 * What the controls of run-windows-key-combination-cohorts.cjs share: a copy of the
 * script in a planted checkout, its receivers, and what the publisher of the PAC
 * helper leaves there. No AutoHotkey, compiler or hosted run is involved.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const crypto = require('node:crypto');
const fs = require('node:fs');
const { registerHooks } = require('node:module');
const os = require('node:os');
const path = require('node:path');
const { pathToFileURL } = require('node:url');
const repoPaths = require('../../lib/repo-paths.cjs');
const { MANIFEST_DEPENDENCIES } = require('../lib/manifest-fixture.cjs');

const NAME = 'run-windows-key-combination-cohorts.cjs';
const SCRIPT = `${repoPaths.rel('tools.ci')}/windows/${NAME}`;
const MANIFEST = `${repoPaths.rel('tools.test')}/validate-ahk-suite-manifest.cjs`;
const INPUTS = `${repoPaths.rel('tools.ci')}/windows/windows-key-combination-cohort-inputs.json`;
const LAUNCH = 'main().catch((error) => {\n\tconsole.error(error);\n\tprocess.exit(1);\n});\n';
const RECEIVERS = [
	'receiveCanonical',
	'receiveDrySelection',
	'receiveExecution',
	'receiveRetirement',
	'receiveSourcePins',
	'receiveHead',
	'receivePublishedPac'
];
const VENDOR = `${repoPaths.rel('ergoptia.windows')}/vendor/ergopti_network_pac`;
const BUILD = `${repoPaths.rel('ergoptia.windows')}/build/native/network_pac/`;
const NETWORK = `${repoPaths.rel('ergoptia.shared')}/core/network`;
const NATIVE = `${repoPaths.rel('ergoptia.windows')}/platform/script_native/ergopti_network_pac`;
// The sources the publisher declares, in its order.
const PAC_SOURCES = [
	`${NETWORK}/data/linux_native_runtime.json`,
	`${NETWORK}/data/proxy_policy.json`,
	`${repoPaths.rel('updater')}/data/defaults.json`,
	`${NETWORK}/data/pac_helpers.js`,
	`${NETWORK}/native/pac_runtime.c`,
	`${NETWORK}/native/pac_runtime.h`,
	`${NATIVE}_platform.c`,
	`${NATIVE}_platform.h`,
	`${NATIVE}.c`,
	`${repoPaths.rel('tools.build')}/windows/build_windows_nav_owner.ps1`,
	`${repoPaths.rel('tools.build')}/windows/build_windows_network_pac.ps1`,
	`${repoPaths.rel('tools.build')}/release/prepare_network_pac_sources.py`
];

const digest = (bytes) => crypto.createHash('sha256').update(bytes).digest('hex');
const scratch = (name) => fs.mkdtempSync(path.join(fs.realpathSync(os.tmpdir()), name));

/** Writes a file of a planted checkout, its folders included. */
function writeIn(directory, relative, bytes) {
	const destination = path.join(directory, relative);
	fs.mkdirSync(path.dirname(destination), { recursive: true });
	fs.writeFileSync(destination, bytes);
	return destination;
}

/** Copies the script and the reader of its receipts into a planted checkout. */
function plantScript(directory, inputs) {
	for (const relative of [SCRIPT, MANIFEST, ...MANIFEST_DEPENDENCIES])
		writeIn(directory, relative, fs.readFileSync(path.join(repoPaths.REPO_ROOT, relative)));
	writeIn(directory, INPUTS, JSON.stringify(inputs));
	return path.join(directory, SCRIPT);
}

/** The receivers of the script: once loaded, it gives them where it would start. */
function loadReceivers() {
	const directory = scratch('windows91-receivers-');
	const script = plantScript(directory, { source_sha256: {} });
	const give = `module.exports = { ${RECEIVERS.join(', ')} };\n`;
	// The text on disk stays the script's own, so that whoever serves another is obeyed.
	const hook = registerHooks({
		load(url, context, next) {
			const loaded = next(url, context);
			if (url !== pathToFileURL(script).href) return loaded;
			const text = String(loaded.source);
			assert.equal(text.split(LAUNCH).length, 2, 'the script starts itself once');
			return { ...loaded, source: text.replace(LAUNCH, give) };
		}
	});
	try {
		const { validateAhkSuiteManifest } = require(path.join(directory, MANIFEST));
		return { R: require(script), validateAhkSuiteManifest };
	} finally {
		hook.deregister();
		fs.rmSync(directory, { recursive: true, force: true });
	}
}

/** What a successful publisher of the PAC helper leaves in a checkout. */
function plantPac(directory) {
	const archive = '2'.repeat(64);
	const write = (relative, bytes) => writeIn(directory, relative, bytes);
	const catalog = {
		network_runtime: { portable: { flatpak_sources: { duktape: { sha256: archive } } } }
	};
	const sourcePins = {};
	for (const relative of PAC_SOURCES) {
		const bytes =
			relative === PAC_SOURCES[0] ? JSON.stringify(catalog) : `independent-source:${relative}\n`;
		write(relative, bytes);
		sourcePins[relative] = digest(Buffer.from(bytes));
	}
	const exe = Buffer.from('modeled executable bytes; never launched');
	const license = Buffer.from('independent modeled license');
	const receipt = {
		schema_version: 1,
		source_fingerprint: '1'.repeat(64),
		duktape_archive_sha256: archive
	};
	const artifact = { ...receipt, exe_sha256: digest(exe), license_sha256: digest(license) };
	const prepared = { ...receipt, inputs: PAC_SOURCES };
	write(`${VENDOR}.exe`, exe);
	write(`${VENDOR}.LICENSE.txt`, license);
	write(`${VENDOR}.json`, JSON.stringify(artifact));
	write(`${BUILD}artifact_receipt.json`, JSON.stringify(artifact));
	write(`${BUILD}prepared/source_receipt.json`, JSON.stringify(prepared));
	const names = { vendor: VENDOR, build: BUILD, sourceNames: PAC_SOURCES };
	return { directory, ...names, sourcePins, artifact, prepared, write };
}

/** Runs an action on the leavings of a publisher, in a checkout of its own. */
function withPac(action) {
	const directory = scratch('windows91-pac-receiving-');
	try {
		return action(plantPac(directory));
	} finally {
		fs.rmSync(directory, { recursive: true, force: true });
	}
}

/** Counts the controls of one file and names the one that fails. */
function controls() {
	let passed = 0;
	const test = (name, callback) => {
		try {
			callback();
		} catch (error) {
			console.error(`not ok - ${name}`);
			throw error;
		}
		console.log(`ok ${++passed} - ${name}`);
	};
	const refused = (callback, reason) => assert.throws(callback, new RegExp(reason));
	return { test, refused, count: () => passed };
}

module.exports = {
	controls,
	digest,
	loadReceivers,
	plantPac,
	plantScript,
	scratch,
	withPac,
	writeIn
};
