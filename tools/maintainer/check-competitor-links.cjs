// tools/maintainer/check-competitor-links.cjs

/**
 * ==============================================================================
 * MODULE: Competitor Link Checker
 * DESCRIPTION:
 * Fetches every link of every competitors.json (product pages, references,
 * sources) and reports the ones that no longer answer, so a maintainer can
 * re-check the facts they support. It is opt-in and never part of CI, which
 * is network-independent; the gate test-competitors.cjs checks the form of
 * each link offline.
 *
 * FEATURES & RATIONALE:
 * 1. One request per distinct URL, a few at a time, with a timeout, so a slow
 *    site cannot hang the run.
 * 2. HEAD first, then GET when a server refuses HEAD (405, 403, 501), because
 *    many product sites answer HEAD wrongly.
 * 3. Exit 1 when any link fails, listing each with the files that cite it.
 *
 * USAGE:  node {tools.maintainer}/check-competitor-links.cjs [--timeout=<seconds>]
 * ==============================================================================
 */

'use strict';

const competitors = require('../lib/site/competitors/competitors.cjs');

/** How many requests run at once. */
const CONCURRENCY = 6;

/** The default per-request timeout, in seconds. */
const DEFAULT_TIMEOUT_S = 20;

/** Statuses after which a HEAD is retried as a GET. */
const RETRY_AS_GET = new Set([403, 405, 501]);

/**
 * Collects every URL of the competitors files with the files citing it.
 * @param {ReturnType<typeof competitors.loadCompetitors>} files The parsed files.
 * @returns {Map<string, Set<string>>} Each URL with its citing files.
 */
function collectLinks(files) {
	const links = new Map();
	const add = (url, where) => {
		if (!links.has(url)) links.set(url, new Set());
		links.get(url).add(where);
	};
	for (const { dir, file } of files) {
		const where = `${dir}/${competitors.COMPETITORS_FILE}`;
		for (const f of file.ergopti || []) if (f.source.startsWith('https://')) add(f.source, where);
		for (const entry of file.competitors) {
			if (entry.product) {
				add(entry.product.url, where);
				add(entry.product.source, where);
				for (const r of entry.product.references || []) add(r.url, where);
			}
			for (const f of entry.features) add(f.source, where);
		}
	}
	return links;
}

/**
 * Requests one URL with one method.
 * @param {string} url The URL.
 * @param {string} method HEAD or GET.
 * @param {number} timeoutMs The timeout.
 * @returns {Promise<{failure: string | null, status?: number}>} The failure, null when the
 *   link answers, and the status when a server gave one.
 */
async function ask(url, method, timeoutMs) {
	try {
		const { ok, status } = await fetch(url, {
			method,
			redirect: 'follow',
			signal: AbortSignal.timeout(timeoutMs)
		});
		return { failure: ok ? null : `HTTP ${status}`, status };
	} catch (error) {
		return { failure: error.name === 'TimeoutError' ? 'timed out' : error.message };
	}
}

/**
 * Requests one URL, again as a GET when its server gives no use of HEAD.
 * @param {string} url The URL.
 * @param {number} timeoutMs The timeout.
 * @returns {Promise<string | null>} The failure, or null when the link answers.
 */
async function probe(url, timeoutMs) {
	const head = await ask(url, 'HEAD', timeoutMs);
	const again = head.status === undefined || RETRY_AS_GET.has(head.status);
	return again ? (await ask(url, 'GET', timeoutMs)).failure : head.failure;
}

/**
 * Checks every link and reports the failures.
 * @returns {Promise<void>}
 */
async function main() {
	const flag = process.argv.find((a) => a.startsWith('--timeout='));
	const timeoutS = flag ? Number(flag.slice('--timeout='.length)) : DEFAULT_TIMEOUT_S;
	if (!Number.isFinite(timeoutS) || timeoutS <= 0)
		throw new Error(`--timeout must be a positive number of seconds, got « ${flag} »`);
	const links = collectLinks(competitors.loadCompetitors());
	const queue = [...links.keys()];
	const failures = new Map();
	await Promise.all(
		Array.from({ length: CONCURRENCY }, async () => {
			for (let url = queue.shift(); url !== undefined; url = queue.shift()) {
				const failure = await probe(url, timeoutS * 1000);
				if (failure) failures.set(url, failure);
			}
		})
	);
	for (const url of [...failures.keys()].sort())
		console.error(`${failures.get(url)}  ${url}\n    cited by ${[...links.get(url)].join(', ')}`);
	console.log(`${links.size - failures.size} of ${links.size} competitor links answer`);
	if (failures.size) process.exit(1);
}

main().catch((error) => {
	console.error(error.message);
	process.exit(1);
});
