// apps/ergoptia/src/android/tools/libraries.cjs

/**
 * ==============================================================================
 * MODULE: Android Libraries
 * DESCRIPTION:
 * Gives the build and the tests of the keyboard the libraries they need, each at
 * the version and the SHA-256 of libraries.json. None of them ships in the app.
 *
 * FEATURES & RATIONALE:
 * 1. One folder outside the checkout keeps them, so only a new version downloads:
 *    ANDROID_LIBRARIES, or a folder of the user's cache.
 * 2. A server that does not answer is no fault of the change: it ends with its own
 *    exit code, NETWORK_EXIT, so CI and the local gate say « not run » and never
 *    « failed ». A file with another digest is refused and never kept.
 *
 * USAGE:  node {ergoptia.android}/tools/libraries.cjs    downloads what is missing
 * ==============================================================================
 */

'use strict';

const crypto = require('node:crypto');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { spawnSync } = require('node:child_process');

const repoPaths = require('#paths');
const { NETWORK_EXIT } = require(repoPaths.abs('tools.lib', 'android-app.cjs'));
const LOCK = require('./libraries.json');

/**
 * A server that accepts the connection and then sends nothing would hold the gate for
 * ever: under this many bytes a second for this many seconds, the attempt is given up.
 */
const STALL = ['--connect-timeout', '20', '--speed-limit', '1000', '--speed-time', '30'];
/** A busy server may ask for a long wait before the next try, which curl grants without a limit of its own. */
const WHOLE = ['--max-time', '120', '--retry-max-time', '240'];

/** A download that failed for the network's reasons. */
class NetworkError extends Error {}

/** The folder that keeps the libraries. */
function folder() {
	return (
		process.env.ANDROID_LIBRARIES ||
		path.join(process.env.XDG_CACHE_HOME || path.join(os.homedir(), '.cache'), 'ergopti-android')
	);
}

const digest = (file) => crypto.createHash('sha256').update(fs.readFileSync(file)).digest('hex');

/** Where a library is kept: its own file name, which holds its version. */
const kept = ({ path: rel }) => path.join(folder(), path.posix.basename(rel));

/** The same library on each server that has it: the second serves when the first one has had enough of us. */
const addresses = ({ repository, path: rel }) =>
	[LOCK.repositories[repository], LOCK.mirrors[repository]]
		.filter(Boolean)
		.map((server) => `${server}/${rel}`);

/** Asks one server for a file; what went wrong, or null once it is there. */
function ask(url, partial) {
	// curl follows the proxy and the certificates of the host, which Node's fetch does not.
	const result = spawnSync(
		'curl',
		[
			...['-fsSL', '--retry', '2', '--retry-delay', '2', '--retry-all-errors'],
			...STALL,
			...WHOLE,
			...['-o', partial, url]
		],
		{ encoding: 'utf8' }
	);
	if (result.error) throw result.error;
	// A last try that was given up may leave no file, and say nothing of it.
	if (result.status === 0 && fs.existsSync(partial)) return null;
	fs.rmSync(partial, { force: true });
	return `${url}: ${result.stderr.trim() || 'no file came'}`;
}

/**
 * Downloads one library, then checks it before it takes its name.
 * @param {{repository: string, path: string, sha256: string}} library An entry of the lock.
 * @throws {NetworkError} When no server gave it.
 * @throws {Error} When the file is not the locked one.
 */
function download(library) {
	const partial = `${kept(library)}.${process.pid}.part`;
	const refused = [];
	const url = addresses(library).find((address) => {
		const wrong = ask(address, partial);
		if (wrong) refused.push(wrong);
		return !wrong;
	});
	if (!url) throw new NetworkError(refused.join('\n'));
	const found = digest(partial);
	if (found !== library.sha256) {
		fs.rmSync(partial);
		throw new Error(`${url}: its SHA-256 is ${found}, not the locked ${library.sha256}`);
	}
	fs.renameSync(partial, kept(library));
}

/** The libraries of some uses that are not kept yet. */
function missing(uses) {
	return LOCK.libraries.filter(
		(library) => uses.includes(library.use) && !fs.existsSync(kept(library))
	);
}

/**
 * The files of one use, downloaded when they are missing.
 * @param {string} use A `use` of the lock: api, sdk, test, coverage, bundle or aapt2.
 * @returns {string[]} Their absolute paths, in the order of the lock.
 */
function files(use) {
	const wanted = LOCK.libraries.filter((library) => library.use === use);
	if (wanted.length === 0) throw new Error(`libraries.json: no library is for « ${use} »`);
	fs.mkdirSync(folder(), { recursive: true });
	missing([use]).forEach(download);
	return wanted.map(kept);
}

/** Runs a tool; a library the network refused ends it with NETWORK_EXIT. */
async function runTool(main) {
	try {
		await main();
	} catch (error) {
		console.error(error instanceof NetworkError ? `Network: ${error.message}` : error);
		process.exitCode = error instanceof NetworkError ? NETWORK_EXIT : 1;
	}
}

if (require.main === module)
	runTool(() => {
		const uses = [...new Set(LOCK.libraries.map(({ use }) => use))];
		const count = missing(uses).length;
		uses.forEach(files);
		console.log(`Android libraries: ${LOCK.libraries.length} in ${folder()}, ${count} downloaded.`);
	});

module.exports = Object.freeze({ LOCK, NetworkError, files, folder, missing, runTool });
