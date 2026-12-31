// tools/test/test-ci-change-impact-outputs.cjs

/**
 * ==============================================================================
 * MODULE: Change Impact Rule Edges and Run Messages Tests
 * DESCRIPTION:
 * Paths that only look like a ruled folder, quoted strings at their edges, and
 * the site, red job and missing history messages of a narrowed run.
 *
 * ROOT CAUSE ENCODED:
 * The site chain's reason, a carried red and a proof HEAD left behind were never
 * read from a run, and a sibling of a folder was never classified.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { rel, expand } = require('#paths');
const { APP_ROOT: APP } = require('./lib/change-features.cjs');
const Impact = require('../ci/scope/change-impact.cjs');
const { carriedNames } = require('../ci/scope/plan-summary.cjs');
const PartPlan = require('../ci/scope/part-plan.cjs');
const { lotsOf } = require('../ci/scope/common-lots.cjs');

const BASE = 'b'.repeat(40);
const SHORT = 'b'.repeat(12);
const none = () => new Set();
const ports = (more = {}) => ({
	domains: ['hotstrings'],
	closure: { windows: none(), macos: none(), linux: none() },
	named: () => false,
	siteClosure: none(),
	siteRead: () => false,
	...more
});

function siblingsAreNotTheFolder() {
	const classify = (file, given = ports()) => Impact.classifyFile(file, given);
	assert.notEqual(classify(`${expand('{ergoptia.docs}')}x/a.lua`).kind, 'docs');
	assert.deepEqual(Impact.lanesOfAppFile(`${APP}/linuxx/a.lua`), Impact.LANES);
	assert.equal(
		Impact.classifySiteFile(`${APP}/linuxx/a.json`, ports()).reason,
		'shared UI, data or locales'
	);
	assert.equal(
		Impact.classifySiteFile(`${APP}x/a.json`, ports()).reason,
		'unclassified path',
		'a folder merely named like the application is not its shared data'
	);
	assert.equal(
		Impact.classifySiteFile(`${expand('{ergoptia.docs}')}x/a.json`, ports()).reason,
		'unclassified path',
		'a folder merely named like the documentation is not documentation'
	);
	assert.equal(Impact.classifySiteFile(`${rel('packages')}/a/index.js`, ports()).site, true);
	// The hotstring packs are data of the drivers, but a page that shows them needs them.
	const pack = `${rel('ergoptia.shared')}/hotstrings/data/a.toml`;
	for (const siteRead of [() => true, () => false])
		assert.deepEqual(Impact.classifySiteFile(pack, ports({ siteRead })), {
			site: siteRead(),
			reason: siteRead() ? 'read by a site source' : 'shared data no site page reads'
		});
	// A source every lane runs reads the file as much as a lane's own source.
	const shared = ports({ named: (name, lane, ofShared) => ofShared === true });
	assert.deepEqual(classify(`${rel('docs')}/a/b.json`, shared).lanes, Impact.LANES);
}

function quotedStringsAtTheirEdges() {
	const reads = (text, name) => Impact.quotedReadsOf(text, new Set([name]));
	assert.deepEqual(reads(`'a/b/c'`, 'a'), ['a/b/c']);
	assert.deepEqual(reads(`'a//b'`, 'a'), ['a//b']);
	assert.deepEqual(reads(`'notes/guide'`, 'notes/gui'), []);
	assert.deepEqual(reads(`'notes/guide'`, 'note'), [], 'part of a folder name is no folder');
	assert.deepEqual(reads('x\nnotes\ny', 'notes'), [], 'a whole line is not a quoted string');
}

/** A workflow job with no body keeps the next job's text out of the chain. */
function siteJobsStopAtTheNextJob() {
	const [first, ...others] = Impact.SITE_CHAIN_JOBS;
	const text = [
		'jobs:',
		`  ${first}:`,
		'  stranger:',
		'    run: stranger',
		...others.flatMap((job) => [`  ${job}:`, '    run: echo'])
	].join('\n');
	assert.equal(Impact.siteJobsText(text).includes('stranger'), false);
}

function redsPastTheBoundByOne() {
	const first = 'x'.repeat(3000);
	assert.equal(carriedNames([first, 'y'.repeat(600)]), first + ' and 1 more');
}

const LANES_ON = {
	CI_LANE_WINDOWS: 'true',
	CI_LANE_MACOS: 'true',
	CI_LANE_LINUX: 'true',
	GITHUB_REPOSITORY: 'owner/name',
	CI_RELEASE: 'false'
};
const PULL = {
	...LANES_ON,
	CI_EVENT: 'pull_request',
	CI_REF: 'refs/pull/1/merge',
	CI_PR_BASE: BASE
};

/** One run over modeled changes; returns its outputs, annotations and summary. */
function run(env, files, readApi = () => assert.fail('the API must not be read')) {
	const written = { output: '', summary: '', log: [] };
	Impact.main(env, {
		output: (text) => (written.output += text),
		summary: (text) => (written.summary += text),
		log: (line) => written.log.push(line),
		readApi,
		repo: {
			changedSince: () => files,
			repositoryPorts: () => ports(),
			unitScope: () => assert.fail('no driver file changed'),
			commonChecks: none
		}
	});
	return written;
}

function siteChainMessages() {
	const page = `${rel('site')}/a.ts`;
	assert.equal(
		run(PULL, [page]).log.at(-1),
		`Common site chain runs: ${page} (site source) — 1 file(s) since ${SHORT}.`
	);
	assert.equal(
		run(PULL, [`${rel('docs')}/a.md`]).log.at(-1),
		'Common site chain skipped: no changed file reaches a site page or a shared UI window, ' +
			`1 file(s) since ${SHORT}; the deployment reuses the site that run tested.`
	);
}

/** A proof HEAD does not descend from proves nothing: every part runs whole. */
function proofLeftBehind() {
	const written = run(PULL, null);
	assert.match(written.output, /^lane_windows=true\nlane_macos=true\nlane_linux=true\n/);
	assert.equal(written.log.at(-1), `Common site chain runs: HEAD does not descend from ${SHORT}.`);
}

/** An older dev run that failed a part is named as red in the run's log. */
function olderRedIsAnnounced() {
	const parts = PartPlan.runParts(lotsOf('refs/heads/dev'));
	const { proof } = parts.site;
	const answers = (endpoint) =>
		endpoint.includes('/workflows/')
			? { workflow_runs: [{ id: 7, head_sha: BASE, conclusion: 'failure', event: 'push' }] }
			: { total_count: 1, jobs: [{ name: proof, conclusion: 'failure' }] };
	const push = { ...LANES_ON, CI_EVENT: 'push', CI_REF: 'refs/heads/dev' };
	const written = run(push, [], answers);
	assert.ok(
		written.log.includes(`Still red from an older run, run again whole: ${proof}.`),
		written.log.join('\n')
	);
}

siblingsAreNotTheFolder();
quotedStringsAtTheirEdges();
siteJobsStopAtTheNextJob();
redsPastTheBoundByOne();
siteChainMessages();
proofLeftBehind();
olderRedIsAnnounced();
console.log('PASS change impact rule edges and run messages');
