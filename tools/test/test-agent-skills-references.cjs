// tools/test/test-agent-skills-references.cjs

/**
 * ==============================================================================
 * MODULE: Agent Skills Reference Tests
 * DESCRIPTION:
 * Proves that every skill keeps a valid front matter within the description
 * budget and that every path, npm script, link, skill and memory entry named
 * by AGENTS.md, the skills and the memory index still exists.
 *
 * ROOT CAUSE ENCODED (skills audit 2026-12-21):
 * The 2026-12 restructure moved the drivers into feature folders, and the
 * skills kept naming `lib/logger.lua`, `adapters/shell_runner.lua`,
 * `platform/remap/` and AHK tests that no longer exist. A skill is read as
 * current, so each stale name sent an agent to repair code that was not there.
 * The fixture below fails for each of those shapes before the audit of the
 * real catalogue runs.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { spawnSync } = require('node:child_process');
const repoPaths = require('../lib/repo-paths.cjs');
const { isolatedGitEnv } = require('./lib/isolated-git-env.cjs');
const {
	auditSkills,
	DESCRIPTION_MAX_CHARS,
	BODY_MAX_LINES
} = require('../agents/audit-skills.cjs');

const ROOT = repoPaths.REPO_ROOT;
const MEMORY = repoPaths.rel('docs.memory');
const APP_MEMORY = repoPaths.rel('ergoptia.docs', 'memory');
const SKILLS = repoPaths.rel('agents', 'skills');
// The fixture's one tool, and a path no fixture file has.
const REAL_TOOL = repoPaths.rel('tools', 'real.cjs');
const MOVED_TOOL = repoPaths.rel('tools', 'moved.cjs');
const fixture = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-skill-refs-'));

function write(relative, content) {
	const absolute = path.join(fixture, relative);
	fs.mkdirSync(path.dirname(absolute), { recursive: true });
	fs.writeFileSync(absolute, content, 'utf8');
}

function skill(name, description, body) {
	return `---\nname: ${name}\ndescription: ${description}\n---\n\n${body}\n`;
}

try {
	write('package.json', JSON.stringify({ scripts: { 'test:real': 'node real.cjs' } }));
	write('AGENTS.md', 'Run `npm run test:real`.\n');
	write(`${MEMORY}/README.md`, '# Memory\n\n- [Topic](topic.md)\n');
	write(`${MEMORY}/topic.md`, '### project-real-entry\n\nText.\n');
	write(`${APP_MEMORY}/topic.md`, '### project-app-entry\n\nText.\n');
	write(REAL_TOOL, '');
	write(repoPaths.rel('ergoptia.macos', 'tests', 'run.lua'), '');
	write(
		`${SKILLS}/good/SKILL.md`,
		skill(
			'good',
			'A valid skill. Use for "un exemple" or an example.',
			`See \`${REAL_TOOL}\`, \`tests/run.lua\`, \`test:real\`, \`project-real-entry\`, \`project-app-entry\`,\n` +
				'skill `good` and [the detail](references/detail.md).'
		)
	);
	write(`${SKILLS}/good/references/detail.md`, '# Detail\n');
	write(
		`${SKILLS}/stale/SKILL.md`,
		skill(
			'renamed',
			'A stale skill: it breaks YAML.',
			[
				`\`${MOVED_TOOL}\` \`adapters/shell_runner.lua\` \`tests/gone.ahk\` \`tap_hold_engine.lua\``,
				'`npm run test:gone` `lint:gone` `project-gone-entry` skill `missing`',
				'[a link](references/absent.md)',
				...Array.from({ length: BODY_MAX_LINES }, () => 'filler')
			].join('\n')
		)
	);
	write(`${SKILLS}/long/SKILL.md`, skill('long', 'x'.repeat(DESCRIPTION_MAX_CHARS + 1), 'Body.'));
	const git = spawnSync('git', ['init', '-q'], {
		cwd: fixture,
		encoding: 'utf8',
		env: isolatedGitEnv()
	});
	assert.equal(git.status, 0, git.stderr);

	const problems = auditSkills(fixture);
	const expected = [
		'stale/SKILL.md: name "renamed" differs from its folder',
		'stale/SKILL.md: description is not a plain YAML scalar',
		`stale/SKILL.md: body is`,
		'long/SKILL.md: description is',
		`path does not exist: ${MOVED_TOOL}`,
		'path does not exist: adapters/shell_runner.lua',
		'path does not exist: tests/gone.ahk',
		'no tracked file is named tap_hold_engine.lua',
		'unknown npm script "test:gone"',
		'unknown npm script "lint:gone"',
		'memory entry not found: project-gone-entry',
		'unknown skill "missing"',
		'broken link references/absent.md'
	];
	for (const fragment of expected)
		assert.ok(
			problems.some((problem) => problem.includes(fragment)),
			`the audit must report "${fragment}"; it reported:\n${problems.join('\n')}`
		);
	assert.deepEqual(
		problems.filter((problem) => problem.includes('/good/') || problem.startsWith('AGENTS.md')),
		[],
		'a valid skill and a valid AGENTS.md must not be reported'
	);

	assert.deepEqual(auditSkills(ROOT), [], 'every reference of the real skill catalogue resolves');
	console.log('ok agent skills references');
} finally {
	fs.rmSync(fixture, { recursive: true, force: true });
}
