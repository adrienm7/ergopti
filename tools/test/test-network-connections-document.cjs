// tools/test/test-network-connections-document.cjs

/**
 * ==============================================================================
 * MODULE: Network Connections Document Guard
 * DESCRIPTION:
 * Holds the network-connections document, the page the Configuration menu opens, to
 * the hosts the code declares: a host added to the data without a word to the
 * user is a promise broken in silence.
 *
 * FEATURES & RATIONALE:
 * 1. Data, not a scan of the sources: the shared host list, the AI providers
 *    and their sign-in addresses, the update and layout addresses, the planned
 *    download origins and the reachability name are each read from their owner.
 * 2. The storage account in the Ollama address is not spelled in the document,
 *    which says it may change; its domain must be named.
 * 3. The French page of the site names exactly what the document names.
 * 4. Self-tests on a missing host before it may pass a tree.
 *
 * USAGE:  node {tools.test}/test-network-connections-document.cjs
 * ==============================================================================
 */

'use strict';

const fs = require('fs');
const path = require('path');
const repoPaths = require('../lib/repo-paths.cjs');

const SHARED = repoPaths.abs('ergoptia.shared');
const DOCUMENT = repoPaths.rel('docs', 'network-connections.md');
/** The French of the same page, which the site shows. */
const FRENCH = repoPaths.rel('site', 'content/legal/fr/connections-list.md');
const readJson = (relative) => JSON.parse(fs.readFileSync(path.join(SHARED, relative), 'utf8'));
const hostOf = (url) => url.replace(/^https:\/\//, '').split('/')[0];

/**
 * The hosts a document does not name.
 * @param {string} text The document.
 * @param {string[]} hosts The declared hosts.
 * @returns {string[]}
 */
function missing(text, hosts) {
	return hosts.filter((host) => !text.includes(`\`${host}\``));
}

/**
 * How a translation of the document differs from it: a name one of them alone gives, or another
 * number of table rows.
 * @param {string} text The document.
 * @param {string} translation Its translation.
 * @returns {string[]}
 */
function strayed(text, translation) {
	const names = (page) => new Set(page.match(/`[^`\s]+`/g));
	const rows = (page) => page.split('\n').filter((line) => line.startsWith('|')).length;
	const [ours, theirs] = [names(text), names(translation)];
	return [
		...[...ours].filter((name) => !theirs.has(name)).map((name) => `${name} is missing`),
		...[...theirs].filter((name) => !ours.has(name)).map((name) => `${name} is not in ${DOCUMENT}`),
		...(rows(text) === rows(translation) ? [] : ['a table has another number of rows'])
	];
}

/**
 * Every external host the shared data declares.
 * @returns {string[]}
 */
function declaredHosts() {
	const { providers } = readJson('ai/data/api_providers.json');
	const rates = readJson('hotstrings/data/quick_answers/rates_refresh.json');
	const addresses = Object.values(providers).flatMap((provider) => [
		provider.base_url,
		provider.auth?.token_url
	]);
	const origins = Object.values(readJson('core/network/data/route_origins.json').clients).flat();
	const layouts = readJson('layouts/data/defaults.json');
	const templates = JSON.stringify(layouts).match(/https:\/\/[^"]+/g) ?? [];
	const updates =
		JSON.stringify(readJson('updater/data/defaults.json')).match(/https:\/\/[^"\s]+/g) ?? [];
	const transitions = fs.readFileSync(
		path.join(SHARED, 'metrics', 'engine', 'system', 'network_transitions.lua'),
		'utf8'
	);
	const probe = transitions.match(/NCSI_HOST\s*=\s*"([^"]+)"/);
	if (!probe) throw new Error('the reachability name is no longer declared where it was');
	const hosts = [
		...Object.values(readJson('core/text/data/identifiers.json').hosts),
		...[...addresses, ...origins, ...templates, ...updates, rates.url].filter(Boolean).map(hostOf),
		probe[1]
	].map((host) => host.replace(/^[0-9a-f]{32}\./, ''));
	return [...new Set(hosts)].filter((host) => host !== '');
}

if (missing('only `a.example`', ['a.example', 'b.example']).join() !== 'b.example')
	throw new Error('self-test: a missing host is not reported');
if (missing('see xa.example', ['a.example']).length !== 1)
	throw new Error('self-test: a longer name passes for the host');

if (strayed('| `a.example`', '`b.example`').length !== 3)
	throw new Error('self-test: a translation that strays is not reported');

const hosts = declaredHosts();
if (hosts.length < 50) throw new Error(`only ${hosts.length} declared hosts found`);
const text = fs.readFileSync(repoPaths.abs('docs', 'network-connections.md'), 'utf8');
const absent = missing(text, hosts);
for (const host of absent)
	console.error(`[ERROR] ${DOCUMENT} does not name ${host}, which the shared data declares`);
for (const drift of strayed(text, fs.readFileSync(path.join(repoPaths.REPO_ROOT, FRENCH), 'utf8')))
	absent.push(drift) && console.error(`[ERROR] ${FRENCH}: ${drift}`);
if (absent.length > 0) process.exit(1);
console.log(`[OK] ${DOCUMENT} names the ${hosts.length} external hosts the shared data declares`);
