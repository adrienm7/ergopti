// tools/test/test-contributor-templates.cjs

/**
 * ==============================================================================
 * MODULE: Contributor Templates Gate
 * DESCRIPTION:
 * Holds the two contributor files GitHub reads silently: CODEOWNERS
 * and pull_request_template.md. GitHub ignores a CODEOWNERS line it
 * cannot parse and a second CODEOWNERS file shadows the first, so a broken
 * rule only shows as pull requests that request no reviewer.
 *
 * FEATURES & RATIONALE:
 * 1. Exactly one CODEOWNERS (GitHub reads .github/, then the root, then docs/
 *    and stops at the first), whose first rule is the catch-all `*`, so no
 *    path is left without a reviewer; every owner is a valid handle and the
 *    catch-all names the repository owner from the updater defaults.
 * 2. The pull request template carries the sections the delivery contract
 *    needs (summary, modules, the three operating systems, tests, checklist)
 *    and the verify-change command spelled exactly as AGENTS.md runs it.
 * 3. Pure checkers, proven against planted bad inputs, so the gate cannot
 *    pass by reading nothing.
 * 4. The module labels (repository-labels.cjs): one per module.json, put on a
 *    pull request from the deepest module of each file and on an issue only
 *    from an exact module name; the contributor's form offers every module.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const repoPaths = require('../lib/repo-paths.cjs');
const { loadModules } = require('../lib/modules/modules.cjs');
const { parseIssueFormYaml } = require('./support/issue-form-yaml.cjs');
const labels = require('../ci/runner/repository-labels.cjs');

const ROOT = repoPaths.REPO_ROOT;
const CODEOWNERS_LOCATIONS = [
	repoPaths.rel('github', 'CODEOWNERS'),
	'CODEOWNERS',
	repoPaths.rel('docs', 'CODEOWNERS')
];
const CODEOWNERS_REL = CODEOWNERS_LOCATIONS[0];
const PR_TEMPLATE_REL = repoPaths.rel('github', 'pull_request_template.md');
const PR_SECTIONS = Object.freeze(['Summary', 'Modules', 'Platforms', 'Tests', 'Checklist']);
const PLATFORMS = Object.freeze(['Windows', 'macOS', 'Linux']);
const VERIFY_COMMAND = `node ./${repoPaths.rel('tools.test', 'verify-change.cjs')} --range=origin/dev..HEAD`;
// A user (`@name`) or a team (`@org/team`); GitHub refuses e-mail owners for
// public forks' reviews, so the gate keeps to handles.
const OWNER = /^@[A-Za-z0-9](?:[A-Za-z0-9-]*[A-Za-z0-9])?(?:\/[A-Za-z0-9._-]+)?$/;

/**
 * Parses CODEOWNERS rules, skipping comments and blank lines.
 * @param {string} text The file content.
 * @returns {{pattern: string, owners: string[], line: number}[]} The rules.
 */
function parseCodeowners(text) {
	return text
		.split('\n')
		.map((raw, index) => ({ raw: raw.replace(/#.*$/, '').trim(), line: index + 1 }))
		.filter((entry) => entry.raw !== '')
		.map(({ raw, line }) => {
			const [pattern, ...owners] = raw.split(/\s+/);
			return { pattern, owners, line };
		});
}

/**
 * Checks CODEOWNERS rules.
 * @param {string} text The file content.
 * @param {string} owner The repository owner's handle, without `@`.
 * @returns {string[]} The problems found.
 */
function checkCodeowners(text, owner) {
	const rules = parseCodeowners(text);
	const problems = [];
	if (rules.length === 0) return ['CODEOWNERS has no rule'];
	if (rules[0].pattern !== '*') problems.push('the first CODEOWNERS rule must be the catch-all *');
	else if (!rules[0].owners.includes(`@${owner}`))
		problems.push(`the catch-all rule must name @${owner}, the repository owner`);
	for (const rule of rules) {
		if (rule.owners.length === 0) problems.push(`line ${rule.line}: a rule without an owner`);
		for (const handle of rule.owners)
			if (!OWNER.test(handle)) problems.push(`line ${rule.line}: invalid owner « ${handle} »`);
	}
	return problems;
}

/**
 * Checks the pull request template.
 * @param {string} text The template content.
 * @returns {string[]} The problems found.
 */
function checkPullRequestTemplate(text) {
	const headings = [...text.matchAll(/^## (.+)$/gm)].map((match) => match[1].trim());
	const problems = [];
	if (JSON.stringify(headings) !== JSON.stringify(PR_SECTIONS))
		problems.push(
			`sections must be exactly ${PR_SECTIONS.join(', ')} (found ${headings.join(', ')})`
		);
	for (const platform of PLATFORMS)
		if (!new RegExp(`^- \\[ \\] ${platform}$`, 'm').test(text))
			problems.push(`the Platforms section must offer a ${platform} checkbox`);
	if (!text.includes(`\`${VERIFY_COMMAND}\``))
		problems.push(`the checklist must spell \`${VERIFY_COMMAND}\``);
	return problems;
}

// The checkers refuse planted bad inputs before they judge the real files.
assert.deepEqual(checkCodeowners('', 'x'), ['CODEOWNERS has no rule']);
assert.match(checkCodeowners('docs/ @x\n* @x\n', 'x').join(), /catch-all/);
assert.match(checkCodeowners('* @y\n', 'x').join(), /must name @x/);
assert.match(checkCodeowners('* @x\nsrc/\n', 'x').join(), /without an owner/);
assert.match(checkCodeowners('* @x mail@example.com\n', 'x').join(), /invalid owner/);
assert.deepEqual(checkCodeowners('# c\n* @x # trailing\n/docs/ @org/team\n', 'x'), []);
assert.match(checkPullRequestTemplate('## Summary\n').join(), /sections must be exactly/);
assert.match(
	checkPullRequestTemplate(PR_SECTIONS.map((s) => `## ${s}`).join('\n')).join(),
	/Windows checkbox/
);

const failures = [];
const present = CODEOWNERS_LOCATIONS.filter((rel) => fs.existsSync(path.join(ROOT, rel)));
if (JSON.stringify(present) !== JSON.stringify([CODEOWNERS_REL]))
	failures.push(
		`exactly one CODEOWNERS, at ${CODEOWNERS_REL} (found ${present.join(', ') || 'none'})`
	);
const defaults = JSON.parse(
	fs.readFileSync(repoPaths.abs('updater', 'data', 'defaults.json'), 'utf8')
);
const owner = defaults.github.owner;
if (typeof owner !== 'string' || owner === '')
	throw new Error('updater defaults: github.owner is missing');
if (present.includes(CODEOWNERS_REL))
	failures.push(
		...checkCodeowners(fs.readFileSync(path.join(ROOT, CODEOWNERS_REL), 'utf8'), owner).map(
			(problem) => `${CODEOWNERS_REL}: ${problem}`
		)
	);
failures.push(
	...checkPullRequestTemplate(fs.readFileSync(path.join(ROOT, PR_TEMPLATE_REL), 'utf8')).map(
		(problem) => `${PR_TEMPLATE_REL}: ${problem}`
	)
);

// ── Labels ────────────────────────────────────────────────────────────────
const PLANTED_DIR = repoPaths.rel('packages', 'g');
const planted = [
	{ name: 'one', dir: `${PLANTED_DIR}/one` },
	{ name: 'one-catalog', dir: `${PLANTED_DIR}/one/catalog` }
];
assert.deepEqual(
	labels.areasOfFiles(
		[`${PLANTED_DIR}/one/catalog/a.toml`, `${PLANTED_DIR}/one-more/b.js`],
		planted
	),
	['one-catalog'],
	'a file counts for its deepest module, never for a folder with a longer name'
);
assert.deepEqual(
	labels.pullRequestLabels(['bug', 'module: old'], ['one'], 'module: '),
	['bug', 'module: one'],
	'the module labels are replaced, the others kept'
);
assert.equal(labels.areaOfIssue('### Module\n\none\n\n### Goal\n\nx', planted), 'one');
assert.equal(labels.areaOfIssue('### Module\n\n$(id) one', planted), null, 'an exact name only');
assert.equal(labels.areaOfIssue(null, planted), null);
assert.deepEqual(
	labels.planSync(
		[
			{ name: 'Bug', color: '000000', description: 'x' },
			{ name: 'mine', color: '111111', description: null }
		],
		[
			{ name: 'bug', color: 'd73a4a', description: 'x' },
			{ name: 'new', color: '222222', description: '' }
		]
	),
	{
		create: [{ name: 'new', color: '222222', description: '' }],
		update: [{ name: 'bug', color: 'd73a4a', description: 'x' }]
	},
	'labels are created and corrected, never deleted'
);
const config = JSON.parse(fs.readFileSync(labels.LABELS_FILE, 'utf8'));
const modules = loadModules();
assert.throws(() => labels.areas(modules, [{ name: 'x', dir: modules[0].dir }]), /is a module now/);
const known = labels.areas(modules);
const wanted = labels.wantedLabels(config, known);
assert.equal(wanted.length, config.general.length + known.length);
for (const { name, color, description } of wanted)
	if (!/^[0-9a-f]{6}$/.test(color) || description.length > labels.DESCRIPTION_MAX || name === '')
		failures.push(`label « ${name} » is not one GitHub accepts`);
const TASK_FORM_REL = repoPaths.rel('github', 'ISSUE_TEMPLATE', 'contributor_task.yml');
const task = parseIssueFormYaml(fs.readFileSync(path.join(ROOT, TASK_FORM_REL), 'utf8'));
const choice = task.body.find((item) => item.attributes?.label === labels.MODULE_HEADING);
const options = [...known.map(({ name }) => name)].sort();
if (JSON.stringify(choice?.attributes.options) !== JSON.stringify(options))
	failures.push(`${TASK_FORM_REL}: the Module options must be ${options.join(', ')}`);
if (choice?.validations?.required !== true)
	failures.push(`${TASK_FORM_REL}: the module must be required`);
for (const label of task.labels)
	if (!wanted.some(({ name }) => name === label))
		failures.push(`${TASK_FORM_REL}: labels.json has no « ${label} »`);

if (failures.length > 0) {
	for (const failure of failures) console.error(`FAIL ${failure}`);
	process.exit(1);
}
console.log(
	`contributor templates: ok (CODEOWNERS owned by @${owner}, ${PR_SECTIONS.length} PR sections, ${wanted.length} labels)`
);
