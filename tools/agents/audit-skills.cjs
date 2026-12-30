// tools/agents/audit-skills.cjs

/**
 * ==============================================================================
 * MODULE: Agent Skills Reference Audit
 * DESCRIPTION:
 * Skills are loaded automatically and read as current, so a skill that names a
 * moved file, a renamed npm script or a deleted memory entry sends the next
 * agent to repair code that does not exist. This audit reads AGENTS.md, every
 * canonical skill under {agents}/skills (SKILL.md and references) and the
 * memory routing index, and reports every reference that no longer resolves.
 *
 * FEATURES & RATIONALE:
 * 1. Front matter: every SKILL.md opens with a YAML block whose `name` equals
 *    its folder and whose `description` stays within the Agent Skills budget,
 *    since the description alone decides when a skill is loaded.
 * 2. Body budget: a SKILL.md body stays short; detail belongs in references/.
 * 3. Paths: every repository path quoted in a code span exists, from the root
 *    or, for driver-relative `tests/...` paths, from one driver root.
 * 4. npm scripts: every `npm run <name>` and every bare script-shaped code span
 *    names a script of package.json.
 * 5. Links, skills and memory: every relative Markdown link resolves, every
 *    `skill <name>` names a canonical skill, and every memory slug cited in a
 *    code span is a heading under {docs.memory}/ or {ergoptia.docs}/memory/.
 *
 * USAGE:
 *   node {tools}/agents/audit-skills.cjs [--root <repo>]
 *   Exits non-zero and lists each problem when one reference is stale.
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const path = require('node:path');
const { spawnSync } = require('node:child_process');
const repoPaths = require('../lib/repo-paths.cjs');
const { isolatedGitEnv } = require('../test/lib/isolated-git-env.cjs');
const { TREES_REL } = require('../lib/paths.cjs');

const DEFAULT_ROOT = repoPaths.REPO_ROOT;
const SKILLS_DIR = repoPaths.rel('agents', 'skills');
// The repository's own memory, and the application's.
const MEMORY_DIRS = [repoPaths.rel('docs.memory'), repoPaths.rel('ergoptia.docs', 'memory')];
// The Agent Skills specification caps a description at 1024 characters.
const DESCRIPTION_MAX_CHARS = 1024;
// A SKILL.md body past this many lines moves its detail to references/.
const BODY_MAX_LINES = 220;
const NAME_PATTERN = /^[a-z0-9]+(?:-[a-z0-9]+)*$/;
const NAME_MAX_CHARS = 64;
const ALLOWED_FRONT_MATTER_KEYS = new Set([
	'name',
	'description',
	'license',
	'compatibility',
	'metadata',
	'allowed-tools'
]);
// Top-level folders whose quoted paths are checked from the repository root.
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
// Driver-relative paths (`tests/run.lua`) resolve against one driver root.
const OS_ROOTS = ['ergoptia.windows', 'ergoptia.macos', 'ergoptia.linux'].map((id) =>
	repoPaths.rel(id)
);
const DRIVER_ROOTS = [
	TREES_REL,
	...OS_ROOTS,
	repoPaths.rel('ergoptia.shared'),
	...OS_ROOTS.map((driver) => `${driver}/tests`)
];
const SCRIPT_PREFIXES = [
	'test',
	'lint',
	'build',
	'codegen',
	'gen',
	'fix',
	'check',
	'sync',
	'format'
];
const SCRIPT_TOKEN = new RegExp(`^(?:${SCRIPT_PREFIXES.join('|')})(?::[\\w.-]+)+$`);
const MEMORY_SLUG = /^(?:project|decision|feedback)-[a-z0-9-]+$/;
const SOURCE_FILE =
	/\.(?:lua|ahk|cjs|mjs|js|ts|py|sh|ps1|json|md|toml|ya?ml|swift|c|cpp|hpp|html|css|tsv)$/;
// A bare file name is checked only for source code; user files (paths.toml,
// tap_hold.toml) are runtime names, not repository files.
const BARE_SOURCE_FILE = /^[\w-][\w.-]*\.(?:lua|ahk|cjs|mjs|js|py|sh|ps1|swift)$/;
// The npm commands a code span may name beside the scripts of package.json.
const NPM_COMMANDS = ['ci', 'install', 'run', 'test', 'exec'];
// A placeholder or a glob names a family of paths, not one file.
const PLACEHOLDER = /[*<>{}$|]/;

function listMarkdown(directory) {
	const files = [];
	const visit = (current) => {
		for (const entry of fs.readdirSync(current, { withFileTypes: true })) {
			const absolute = path.join(current, entry.name);
			if (entry.isDirectory()) visit(absolute);
			else if (entry.isFile() && entry.name.endsWith('.md')) files.push(absolute);
		}
	};
	visit(directory);
	return files.sort();
}

function parseFrontMatter(text) {
	const match = /^---\n([\s\S]*?)\n---\n/.exec(text);
	if (!match) return null;
	const fields = new Map();
	for (const line of match[1].split('\n')) {
		const field = /^([a-z-]+):\s*(.*)$/.exec(line);
		if (field) fields.set(field[1], field[2].trim());
		else if (line.trim() && !/^\s/.test(line)) fields.set(`invalid:${line}`, '');
	}
	return { fields, bodyLines: text.slice(match[0].length).split('\n').length };
}

function codeSpans(text) {
	// Fenced blocks hold examples and templates, not references to resolve.
	const prose = text.replace(/^```[\s\S]*?^```/gm, '');
	return [...prose.matchAll(/`([^`\n]+)`/g)].map((match) => match[1].trim());
}

function cleanToken(token) {
	return token
		.replace(/^["'(]+|["'),;.]+$/g, '')
		.replace(/:\d+(?:-\d+)?$/, '')
		.replace(/^\.\//, '');
}

function pathExists(root, file, relative) {
	const target = relative.replace(/\/$/, '');
	if (ROOT_PREFIXES.some((prefix) => relative.startsWith(prefix)))
		return fs.existsSync(path.join(root, target));
	if (fs.existsSync(path.join(path.dirname(file), target))) return true;
	return DRIVER_ROOTS.some((driver) => fs.existsSync(path.join(root, driver, target)));
}

function trackedFiles(root) {
	// A hook's GIT_DIR would list the hook's repository instead of `root`.
	const listed = spawnSync('git', ['ls-files', '-co', '--exclude-standard'], {
		cwd: root,
		env: isolatedGitEnv(),
		encoding: 'utf8',
		maxBuffer: 64 * 1024 * 1024
	});
	// An overflowed listing can still report status 0: only `error` tells.
	if (listed.error || listed.status !== 0)
		throw new Error(`git ls-files failed in ${root}: ${listed.error?.message || listed.stderr}`);
	const files = listed.stdout.split('\n').filter(Boolean);
	return { basenames: new Set(files.map((file) => path.posix.basename(file))) };
}

function memorySlugs(root) {
	const slugs = new Set();
	const files = MEMORY_DIRS.flatMap((folder) => listMarkdown(path.join(root, folder)));
	for (const file of files)
		for (const match of fs.readFileSync(file, 'utf8').matchAll(/^###\s+([a-z0-9-]+)\s*$/gm))
			slugs.add(match[1]);
	return slugs;
}

/** The problems of one front-matter description. */
function descriptionProblems(description) {
	const problems = [];
	if (!description) problems.push('empty description');
	// Without a YAML parser the front matter stays a plain scalar subset
	// that every client reads the same way.
	if (/: | #|\\/.test(description) || /^[[\]{}>|*&!%@`'"]/.test(description))
		problems.push(
			'description is not a plain YAML scalar (": ", " #", "\\" or a leading indicator)'
		);
	if (description.length > DESCRIPTION_MAX_CHARS)
		problems.push(`description is ${description.length} characters (max ${DESCRIPTION_MAX_CHARS})`);
	return problems;
}

/** The problems of one skill's SKILL.md: its front matter and its length. */
function skillFileProblems(skillFile, name) {
	if (!fs.existsSync(skillFile)) return ['missing'];
	const front = parseFrontMatter(fs.readFileSync(skillFile, 'utf8'));
	if (!front) return ['no front matter'];
	const problems = [];
	for (const key of front.fields.keys())
		if (!ALLOWED_FRONT_MATTER_KEYS.has(key)) problems.push(`front-matter key not allowed: ${key}`);
	const skillName = front.fields.get('name');
	if (skillName !== name) problems.push(`name "${skillName}" differs from its folder`);
	if (!NAME_PATTERN.test(name) || name.length > NAME_MAX_CHARS)
		problems.push(`invalid skill name "${name}"`);
	problems.push(...descriptionProblems(front.fields.get('description') || ''));
	if (front.bodyLines > BODY_MAX_LINES)
		problems.push(
			`body is ${front.bodyLines} lines (max ${BODY_MAX_LINES}); move detail to references/`
		);
	return problems;
}

/** The problem of the path or source file name a token quotes, null when it resolves. */
function pathProblem(token, file, known) {
	const plain = /^[\w./-]+$/.test(token);
	const rooted = ROOT_PREFIXES.some((prefix) => token.startsWith(prefix));
	const nested = token.includes('/') && (rooted || SOURCE_FILE.test(token));
	if (plain && (nested || token.startsWith('tests/')) && !pathExists(known.root, file, token))
		return `path does not exist: ${token}`;
	if (BARE_SOURCE_FILE.test(token) && !known.tracked.basenames.has(token))
		return `no tracked file is named ${token}`;
	return null;
}

/** The problems of the npm scripts, paths and memory entries one code span names. */
function spanProblems(span, file, known) {
	const problems = [];
	for (const match of span.matchAll(/npm (?:run )?(?:-s )?([\w:.-]+)/g))
		if (!NPM_COMMANDS.includes(match[1]) && !known.scripts[match[1]])
			problems.push(`unknown npm script "${match[1]}"`);
	for (const raw of span.split(/\s+/)) {
		const token = cleanToken(raw);
		if (!token || PLACEHOLDER.test(token)) continue;
		if (SCRIPT_TOKEN.test(token) && !known.scripts[token])
			problems.push(`unknown npm script "${token}"`);
		const stalePath = pathProblem(token, file, known);
		if (stalePath) problems.push(stalePath);
		if (MEMORY_SLUG.test(token) && !known.slugs.has(token) && !known.skillNames.has(token))
			problems.push(`memory entry not found: ${token}`);
	}
	return problems;
}

/** The problems of every reference one Markdown file makes. */
function referenceProblems(file, known) {
	const text = fs.readFileSync(file, 'utf8');
	const problems = codeSpans(text).flatMap((span) => spanProblems(span, file, known));
	for (const [, link] of text.matchAll(/\]\(([^)#\s]+)(?:#[^)]*)?\)/g)) {
		if (/^[a-z]+:/.test(link)) continue;
		if (!fs.existsSync(path.resolve(path.dirname(file), link)))
			problems.push(`broken link ${link}`);
	}
	for (const match of text.matchAll(/\bskills? `([a-z0-9-]+)`|\bthe `([a-z0-9-]+)` skill/g)) {
		const name = match[1] || match[2];
		if (!known.skillNames.has(name)) problems.push(`unknown skill "${name}"`);
	}
	return problems;
}

/**
 * Audit the skill catalogue of one repository.
 * @param {string} root Repository root.
 * @returns {string[]} One message per stale or invalid reference.
 */
function auditSkills(root = DEFAULT_ROOT) {
	const skillsRoot = path.join(root, SKILLS_DIR);
	const skillNames = new Set(
		fs
			.readdirSync(skillsRoot, { withFileTypes: true })
			.filter((entry) => entry.isDirectory())
			.map((entry) => entry.name)
	);
	const known = {
		root,
		skillNames,
		scripts: JSON.parse(fs.readFileSync(path.join(root, 'package.json'), 'utf8')).scripts,
		slugs: memorySlugs(root),
		tracked: trackedFiles(root)
	};
	const problems = [];
	const report = (file, found) => {
		const where = path.relative(root, file);
		for (const problem of found) problems.push(`${where}: ${problem}`);
	};
	for (const name of skillNames) {
		const skillFile = path.join(skillsRoot, name, 'SKILL.md');
		report(skillFile, skillFileProblems(skillFile, name));
	}
	for (const file of [
		path.join(root, 'AGENTS.md'),
		path.join(root, MEMORY_DIRS[0], 'README.md'),
		...listMarkdown(skillsRoot)
	])
		report(file, referenceProblems(file, known));
	return [...new Set(problems)];
}

function main(argv) {
	let root = DEFAULT_ROOT;
	if (argv[0] === '--root' && argv[1]) root = path.resolve(argv[1]);
	else if (argv.length)
		throw new Error(
			`usage: node ${repoPaths.rel('tools', 'agents', path.basename(__filename))} [--root <repo>]`
		);
	const problems = auditSkills(root);
	for (const problem of problems) console.error(problem);
	if (problems.length) {
		console.error(`${problems.length} stale or invalid skill reference(s)`);
		process.exit(1);
	}
	console.log('agent skills: every reference resolves');
}

if (require.main === module) main(process.argv.slice(2));

module.exports = { auditSkills, DESCRIPTION_MAX_CHARS, BODY_MAX_LINES };
