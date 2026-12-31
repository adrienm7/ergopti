// tools/test/tools-codegen/helpers/audit-skills-fixture.cjs

/**
 * ==============================================================================
 * MODULE: Agent Skills Audit Behaviour
 * DESCRIPTION:
 * Runs {tools}/agents/audit-skills.cjs on a throwaway repository and states, one
 * reference shape at a time, which skill text it reports as stale and which it
 * accepts.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { spawnSync } = require('node:child_process');
const repoPaths = require('../../../lib/repo-paths.cjs');
const { isolatedGitEnv } = require('../../lib/isolated-git-env.cjs');
const {
	auditSkills,
	DESCRIPTION_MAX_CHARS,
	BODY_MAX_LINES
} = require('../../../agents/audit-skills.cjs');

const SCRIPT = path.resolve(__dirname, '..', '..', '..', 'agents', 'audit-skills.cjs');

// ==========================================
// ==========================================
// ======= 1/ Fixture repository ============
// ==========================================
// ==========================================

const SKILLS = repoPaths.rel('agents', 'skills');

const MEMORY = repoPaths.rel('docs.memory');

const APP_MEMORY = repoPaths.rel('ergoptia.docs', 'memory');

const SKILL = `${SKILLS}/good/SKILL.md`;

const SKILL_WHERE = SKILL;

const front = (fields) => `---\n${fields}\n---\n`;

const skillText = (body, { name = 'good', description = 'Does one thing.' } = {}) =>
	front(`name: ${name}\ndescription: ${description}`) + body;

/** One fixture repository holding one valid skill, removed after the test. */
function repo(t, files = {}) {
	const root = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-g3-skills-'));
	t.after(() => fs.rmSync(root, { recursive: true, force: true }));
	const write = (relative, content) => {
		const absolute = path.join(root, relative);
		fs.mkdirSync(path.dirname(absolute), { recursive: true });
		fs.writeFileSync(absolute, content, 'utf8');
	};
	const git = (...args) => {
		const result = spawnSync('git', args, { cwd: root, env: isolatedGitEnv(), encoding: 'utf8' });
		assert.equal(result.status, 0, result.stderr);
	};
	git('init', '-q');
	const defaults = {
		'package.json': JSON.stringify({ scripts: { 'test:real': 'x', real: 'x' } }),
		'AGENTS.md': 'Rules.\n',
		[`${MEMORY}/README.md`]: '# Memory\n',
		[`${MEMORY}/sub/deep.md`]: '### project-real\n',
		[`${APP_MEMORY}/topic.md`]: '###   decision-app   \n### feedback-app\n',
		[SKILL]: skillText('Body.\n')
	};
	for (const [relative, content] of Object.entries({ ...defaults, ...files }))
		if (content !== null) write(relative, content);
	return { root, write, git, audit: () => auditSkills(root) };
}

/** The problems a skill body produces, without the file prefix. */
function bodyProblems(t, body, files = {}) {
	const fixture = repo(t, { ...files, [SKILL]: skillText(`${body}\n`) });
	return fixture.audit().map((problem) => {
		assert.ok(problem.startsWith(`${SKILL_WHERE}: `), problem);
		return problem.slice(SKILL_WHERE.length + 2);
	});
}

/** The problems of one SKILL.md of the folder `good`. */
function skillProblems(t, text) {
	return repo(t, { [SKILL]: text })
		.audit()
		.map((problem) => problem.replace(`${SKILL_WHERE}: `, ''));
}

const NOT_PLAIN =
	'description is not a plain YAML scalar (": ", " #", "\\" or a leading indicator)';

// ==========================================
// ==========================================
// ======= 2/ Paths =========================
// ==========================================
// ==========================================

const ROOT_PREFIXES = [
	'apps/',
	repoPaths.expand('{packages}/'),
	repoPaths.expand('{tools}/'),
	repoPaths.expand('{docs}/'),
	'manifest/',
	repoPaths.expand('{github}/'),
	'.husky/',
	repoPaths.expand('{agents}/')
];

// ==========================================
// ==========================================
// ======= 3/ Command line ==================
// ==========================================
// ==========================================

const cli = (args, cwd) =>
	spawnSync(process.execPath, [SCRIPT, ...args], { cwd, env: isolatedGitEnv(), encoding: 'utf8' });

module.exports = {
	SKILLS,
	MEMORY,
	APP_MEMORY,
	SKILL,
	front,
	skillText,
	repo,
	bodyProblems,
	skillProblems,
	NOT_PLAIN,
	ROOT_PREFIXES,
	cli
};
