// tools/ci/runner/repository-labels.cjs

/**
 * ==============================================================================
 * MODULE: Repository Labels
 * DESCRIPTION:
 * Keeps the GitHub labels as the repository describes them (labels.json beside
 * the workflows, and one label per module.json) and puts the module labels on
 * pull requests, from the files they change, and on issues, from the module
 * their form names.
 *
 * FEATURES & RATIONALE:
 * 1. No module list by hand: a new module.json gives its label.
 * 2. Labels are created and corrected, never deleted: another tool's labels
 *    (Dependabot) and the maintainer's own stay.
 * 3. Untrusted text decides nothing: a file name only selects a known module by
 *    its folder, an issue only by the exact name of one.
 * 4. Pure core: the plans take plain data, so the gate proves them without
 *    GitHub.
 *
 * USAGE:  node repository-labels.cjs sync | pull-request <number> | issue <number>
 *         (needs GH_TOKEN and GITHUB_REPOSITORY)
 * ==============================================================================
 */

'use strict';

const { spawnSync } = require('node:child_process');
const fs = require('node:fs');
const repoPaths = require('../../lib/repo-paths.cjs');
const { loadModules } = require('../../lib/modules/modules.cjs');

const LABELS_FILE = repoPaths.abs('github', 'labels.json');
/** The heading GitHub writes above the answer of a form's Module dropdown. */
const MODULE_HEADING = 'Module';
/** The area no module.json covers yet: the desktop app's sources, the manifest's one legacy folder. */
const OUTSIDE_MODULES = Object.freeze(
	repoPaths.manifest.legacy.map((id) => Object.freeze({ name: 'app', dir: repoPaths.rel(id) }))
);
const PAGE_SIZE = 100;
/** GitHub's limit for a label's description. */
const DESCRIPTION_MAX = 100;

/**
 * The areas a label names: every module, then what no module covers yet.
 * @param {{name: string, dir: string}[]} modules The module registry.
 * @param {{name: string, dir: string}[]} [outside] The areas outside the modules.
 * @returns {{name: string, dir: string}[]} The areas.
 * @throws {Error} When an area outside the modules has become one.
 */
function areas(modules, outside = OUTSIDE_MODULES) {
	for (const { name, dir } of outside)
		if (modules.some((module) => module.name === name || module.dir === dir))
			throw new Error(`${dir} is a module now; drop it from the manifest's legacy list`);
	return [...modules.map(({ name, dir }) => ({ name, dir })), ...outside];
}

/**
 * Every label the repository must have.
 * @param {object} config The parsed labels.json.
 * @param {{name: string, dir: string}[]} known From areas().
 * @returns {{name: string, color: string, description: string}[]} The labels.
 */
function wantedLabels(config, known) {
	const { prefix, color, description } = config.module;
	return [
		...config.general,
		...known.map(({ name, dir }) => ({
			name: prefix + name,
			color,
			description: description.replace('{dir}', dir).slice(0, DESCRIPTION_MAX)
		}))
	];
}

/**
 * What to create and what to correct.
 * @param {{name: string, color: string, description: string|null}[]} existing The repository's labels.
 * @param {{name: string, color: string, description: string}[]} wanted From wantedLabels().
 * @returns {{create: object[], update: object[]}} The plan.
 */
function planSync(existing, wanted) {
	const byName = new Map(existing.map((label) => [label.name.toLowerCase(), label]));
	const create = wanted.filter(({ name }) => !byName.has(name.toLowerCase()));
	const update = wanted.filter((label) => {
		const now = byName.get(label.name.toLowerCase());
		return now && (now.color !== label.color || (now.description ?? '') !== label.description);
	});
	return { create, update };
}

/**
 * The areas a list of files touches, each file counted for the deepest one.
 * @param {string[]} files Repository paths.
 * @param {{name: string, dir: string}[]} known From areas().
 * @returns {string[]} The area names, sorted.
 */
function areasOfFiles(files, known) {
	const deepestFirst = [...known].sort((a, b) => b.dir.length - a.dir.length);
	const found = new Set();
	for (const file of files) {
		const area = deepestFirst.find(({ dir }) => file.startsWith(`${dir}/`));
		if (area) found.add(area.name);
	}
	return [...found].sort();
}

/**
 * The labels a pull request ends with: its module labels are replaced, the others kept.
 * @param {string[]} current The labels it has.
 * @param {string[]} names The areas it touches.
 * @param {string} prefix The module labels' prefix.
 * @returns {string[]} The labels.
 */
function pullRequestLabels(current, names, prefix) {
	return [...current.filter((label) => !label.startsWith(prefix)), ...names.map((n) => prefix + n)];
}

/**
 * The area an issue form names.
 * @param {string|null} body The issue's text.
 * @param {{name: string}[]} known From areas().
 * @returns {string|null} A known area, null when the form names none.
 */
function areaOfIssue(body, known) {
	const lines = (body ?? '').split(/\r?\n/).map((line) => line.trim());
	const at = lines.indexOf(`### ${MODULE_HEADING}`);
	const answer = at === -1 ? undefined : lines.slice(at + 1).find((line) => line !== '');
	return known.some(({ name }) => name === answer) ? answer : null;
}

// ============================
// ======= GitHub =============
// ============================

/** Calls the GitHub API with the gh client, refusing any failure. */
function api(path, { method = 'GET', body } = {}) {
	const args = ['api', '--method', method, path, ...(body ? ['--input', '-'] : [])];
	const run = spawnSync('gh', args, {
		encoding: 'utf8',
		input: body ? JSON.stringify(body) : undefined
	});
	if (run.error) throw run.error;
	if (run.status !== 0) throw new Error(`gh api ${method} ${path}: ${run.stderr.trim()}`);
	return run.stdout.trim() === '' ? null : JSON.parse(run.stdout);
}

/** Every item of a paged list. */
function all(path) {
	const items = [];
	for (let page = 1; ; page++) {
		const part = api(`${path}?per_page=${PAGE_SIZE}&page=${page}`);
		items.push(...part);
		if (part.length < PAGE_SIZE) return items;
	}
}

function main([command, number]) {
	const repository = process.env.GITHUB_REPOSITORY;
	if (!/^[\w.-]+\/[\w.-]+$/.test(repository ?? '')) throw new Error('GITHUB_REPOSITORY is not set');
	const root = `repos/${repository}`;
	const config = JSON.parse(fs.readFileSync(LABELS_FILE, 'utf8'));
	const known = areas(loadModules());
	const { prefix } = config.module;
	if (command === 'sync') {
		const { create, update } = planSync(all(`${root}/labels`), wantedLabels(config, known));
		for (const label of create) api(`${root}/labels`, { method: 'POST', body: label });
		for (const { name, color, description } of update)
			api(`${root}/labels/${encodeURIComponent(name)}`, {
				method: 'PATCH',
				body: { color, description }
			});
		console.log(`labels: ${create.length} created, ${update.length} corrected`);
		return;
	}
	if (!/^[1-9]\d*$/.test(number ?? ''))
		throw new Error('usage: sync | pull-request <number> | issue <number>');
	const labelsPath = `${root}/issues/${number}/labels`;
	if (command === 'pull-request') {
		const files = all(`${root}/pulls/${number}/files`).map((file) => file.filename);
		const labels = pullRequestLabels(
			all(labelsPath).map((label) => label.name),
			areasOfFiles(files, known),
			prefix
		);
		api(labelsPath, { method: 'PUT', body: { labels } });
		console.log(`pull request ${number}: ${labels.join(', ') || 'no label'}`);
	} else if (command === 'issue') {
		const area = areaOfIssue(api(`${root}/issues/${number}`).body, known);
		if (area) api(labelsPath, { method: 'POST', body: { labels: [prefix + area] } });
		console.log(`issue ${number}: ${area ? prefix + area : 'names no module'}`);
	} else throw new Error(`unknown command ${command}`);
}

if (require.main === module) main(process.argv.slice(2));

module.exports = {
	LABELS_FILE,
	MODULE_HEADING,
	DESCRIPTION_MAX,
	areas,
	wantedLabels,
	planSync,
	areasOfFiles,
	pullRequestLabels,
	areaOfIssue
};
