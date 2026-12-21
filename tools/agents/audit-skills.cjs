// tools/agents/audit-skills.cjs

/**
 * ==============================================================================
 * MODULE: Agent Skills Reference Audit
 * DESCRIPTION:
 * Skills are loaded automatically and read as current, so a skill that names a
 * moved file, a renamed npm script or a deleted memory entry sends the next
 * agent to repair code that does not exist. This audit reads AGENTS.md, every
 * canonical skill under .agents/skills (SKILL.md and references) and the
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
 *    code span is a heading under docs/memory/.
 *
 * USAGE:
 *   node tools/agents/audit-skills.cjs [--root <repo>]
 *   Exits non-zero and lists each problem when one reference is stale.
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const path = require('node:path');
const { spawnSync } = require('node:child_process');
const { isolatedGitEnv } = require('../test/lib/isolated-git-env.cjs');

const DEFAULT_ROOT = path.resolve(__dirname, '..', '..');
const SKILLS_DIR = path.join('.agents', 'skills');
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
	'packages/',
	'tools/',
	'docs/',
	'manifest/',
	'.github/',
	'.husky/',
	'.agents/'
];
// Driver-relative paths (`tests/run.lua`) resolve against one driver root.
const DRIVER_ROOTS = [
	'apps/ergoptia',
	'apps/ergoptia/windows',
	'apps/ergoptia/macos',
	'apps/ergoptia/linux',
	'apps/ergoptia/_shared',
	'apps/ergoptia/windows/tests',
	'apps/ergoptia/macos/tests',
	'apps/ergoptia/linux/tests'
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
	if (listed.status !== 0) throw new Error(`git ls-files failed in ${root}: ${listed.stderr}`);
	const files = listed.stdout.split('\n').filter(Boolean);
	return { basenames: new Set(files.map((file) => path.posix.basename(file))) };
}

function memorySlugs(root) {
	const slugs = new Set();
	const memory = path.join(root, 'docs', 'memory');
	for (const file of listMarkdown(memory))
		for (const match of fs.readFileSync(file, 'utf8').matchAll(/^###\s+([a-z0-9-]+)\s*$/gm))
			slugs.add(match[1]);
	return slugs;
}

/**
 * Audit the skill catalogue of one repository.
 * @param {string} root Repository root.
 * @returns {string[]} One message per stale or invalid reference.
 */
function auditSkills(root = DEFAULT_ROOT) {
	const problems = [];
	const skillsRoot = path.join(root, SKILLS_DIR);
	const skillNames = new Set(
		fs
			.readdirSync(skillsRoot, { withFileTypes: true })
			.filter((entry) => entry.isDirectory())
			.map((entry) => entry.name)
	);
	const scripts = JSON.parse(fs.readFileSync(path.join(root, 'package.json'), 'utf8')).scripts;
	const slugs = memorySlugs(root);
	const tracked = trackedFiles(root);
	const files = [
		path.join(root, 'AGENTS.md'),
		path.join(root, 'docs', 'memory', 'README.md'),
		...listMarkdown(skillsRoot)
	];

	for (const name of skillNames) {
		const skillFile = path.join(skillsRoot, name, 'SKILL.md');
		const where = path.relative(root, skillFile);
		if (!fs.existsSync(skillFile)) {
			problems.push(`${where}: missing`);
			continue;
		}
		const front = parseFrontMatter(fs.readFileSync(skillFile, 'utf8'));
		if (!front) {
			problems.push(`${where}: no front matter`);
			continue;
		}
		for (const key of front.fields.keys())
			if (!ALLOWED_FRONT_MATTER_KEYS.has(key))
				problems.push(`${where}: front-matter key not allowed: ${key}`);
		const skillName = front.fields.get('name');
		if (skillName !== name) problems.push(`${where}: name "${skillName}" differs from its folder`);
		if (!NAME_PATTERN.test(name) || name.length > NAME_MAX_CHARS)
			problems.push(`${where}: invalid skill name "${name}"`);
		const description = front.fields.get('description') || '';
		if (!description) problems.push(`${where}: empty description`);
		// Without a YAML parser the front matter stays a plain scalar subset
		// that every client reads the same way.
		if (/: | #|\\/.test(description) || /^[[\]{}>|*&!%@`'"]/.test(description))
			problems.push(
				`${where}: description is not a plain YAML scalar (": ", " #", "\\" or a leading indicator)`
			);
		if (description.length > DESCRIPTION_MAX_CHARS)
			problems.push(
				`${where}: description is ${description.length} characters (max ${DESCRIPTION_MAX_CHARS})`
			);
		if (front.bodyLines > BODY_MAX_LINES)
			problems.push(
				`${where}: body is ${front.bodyLines} lines (max ${BODY_MAX_LINES}); move detail to references/`
			);
	}

	for (const file of files) {
		const where = path.relative(root, file);
		const text = fs.readFileSync(file, 'utf8');
		for (const span of codeSpans(text)) {
			for (const match of span.matchAll(/npm (?:run )?(?:-s )?([\w:.-]+)/g))
				if (!['ci', 'install', 'run', 'test', 'exec'].includes(match[1]) && !scripts[match[1]])
					problems.push(`${where}: unknown npm script "${match[1]}"`);
			for (const raw of span.split(/\s+/)) {
				const token = cleanToken(raw);
				if (!token || PLACEHOLDER.test(token)) continue;
				if (SCRIPT_TOKEN.test(token) && !scripts[token])
					problems.push(`${where}: unknown npm script "${token}"`);
				const plain = /^[\w./-]+$/.test(token);
				const rooted = ROOT_PREFIXES.some((prefix) => token.startsWith(prefix));
				const nested = token.includes('/') && (rooted || SOURCE_FILE.test(token));
				if (plain && (nested || token.startsWith('tests/')) && !pathExists(root, file, token))
					problems.push(`${where}: path does not exist: ${token}`);
				else if (BARE_SOURCE_FILE.test(token) && !tracked.basenames.has(token))
					problems.push(`${where}: no tracked file is named ${token}`);
				if (MEMORY_SLUG.test(token) && !slugs.has(token) && !skillNames.has(token))
					problems.push(`${where}: memory entry not found: ${token}`);
			}
		}
		for (const match of text.matchAll(/\]\(([^)#\s]+)(?:#[^)]*)?\)/g)) {
			const link = match[1];
			if (/^[a-z]+:/.test(link)) continue;
			if (!fs.existsSync(path.resolve(path.dirname(file), link)))
				problems.push(`${where}: broken link ${link}`);
		}
		for (const match of text.matchAll(/\bskills? `([a-z0-9-]+)`|\bthe `([a-z0-9-]+)` skill/g)) {
			const name = match[1] || match[2];
			if (!skillNames.has(name)) problems.push(`${where}: unknown skill "${name}"`);
		}
	}
	return [...new Set(problems)];
}

function main(argv) {
	let root = DEFAULT_ROOT;
	if (argv[0] === '--root' && argv[1]) root = path.resolve(argv[1]);
	else if (argv.length)
		throw new Error('usage: node tools/agents/audit-skills.cjs [--root <repo>]');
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
