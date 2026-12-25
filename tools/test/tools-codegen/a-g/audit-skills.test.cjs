// tools/test/tools-codegen/a-g/audit-skills.test.cjs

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

const { expand: repoPath } = require('#paths');
const { name: productName } = require('../../../lib/product/products.cjs');
const test = require('node:test');
const assert = require('node:assert/strict');
const os = require('node:os');
const path = require('node:path');
const repoPaths = require('../../../lib/repo-paths.cjs');
const {
	auditSkills,
	DESCRIPTION_MAX_CHARS,
	BODY_MAX_LINES
} = require('../../../agents/audit-skills.cjs');
const {
	SKILLS,
	MEMORY,
	front,
	skillText,
	repo,
	bodyProblems,
	skillProblems,
	NOT_PLAIN,
	ROOT_PREFIXES
} = require('../helpers/audit-skills-fixture.cjs');

// ==========================================
// ==========================================
// ======= 1/ Front matter and size =========
// ==========================================
// ==========================================

test('a repository whose references resolve has no problem', (t) => {
	assert.deepEqual(repo(t).audit(), []);
});

test('a SKILL.md opens with a closed front-matter block', (t) => {
	for (const text of ['Body.\n', '\n---\nname: good\n---\n', '---\nname: good\n'])
		assert.deepEqual(skillProblems(t, text), ['no front matter'], JSON.stringify(text));
});

test('a skill folder without a SKILL.md is reported', (t) => {
	const fixture = repo(t, { [`${SKILLS}/empty/notes.md`]: 'x\n' });
	assert.deepEqual(fixture.audit(), [`${SKILLS}/empty/SKILL.md: missing`]);
});

test('a plain file in the skills folder is no skill', (t) => {
	assert.deepEqual(repo(t, { [`${SKILLS}/README.md`]: 'x\n' }).audit(), []);
});

test('every specified front-matter key is allowed, others are not', (t) => {
	const allowed = [
		'license: MIT',
		'compatibility: any',
		'metadata:',
		'  indented: x',
		'',
		'\ttab: y'
	];
	const text = front(
		['name: good', 'description: d', ...allowed, 'allowed-tools: Read'].join('\n')
	);
	assert.deepEqual(skillProblems(t, text), []);
	assert.deepEqual(skillProblems(t, front('name: good\ndescription: d\nauthor: me')), [
		'front-matter key not allowed: author'
	]);
	assert.deepEqual(skillProblems(t, front('name: good\ndescription: d\nNot A Field')), [
		'front-matter key not allowed: invalid:Not A Field'
	]);
	// A field must start its line: a prefix does not make it one.
	assert.deepEqual(skillProblems(t, front('name: good\ndescription: d\nA-name: x')), [
		'front-matter key not allowed: invalid:A-name: x'
	]);
});

test('a field needs no space after its colon', (t) => {
	assert.deepEqual(skillProblems(t, front('name:good\ndescription:d')), []);
});

test('the name equals the folder', (t) => {
	assert.deepEqual(skillProblems(t, skillText('', { name: 'other' })), [
		'name "other" differs from its folder'
	]);
	assert.deepEqual(skillProblems(t, front('description: d')), [
		'name "undefined" differs from its folder'
	]);
	assert.deepEqual(skillProblems(t, front('name:   good   \ndescription: d')), []);
});

test('a folder name outside lowercase words and hyphens is invalid', (t) => {
	for (const name of ['Bad', 'bad_name', '-bad', 'bad-', 'bad--name', 'a'.repeat(65)]) {
		const file = `${SKILLS}/${name}/SKILL.md`;
		const fixture = repo(t, { [file]: skillText('', { name }) });
		assert.deepEqual(fixture.audit(), [`${file}: invalid skill name "${name}"`], name);
	}
	for (const name of ['a1-b2', 'a'.repeat(64)]) {
		const fixture = repo(t, { [`${SKILLS}/${name}/SKILL.md`]: skillText('', { name }) });
		assert.deepEqual(fixture.audit(), [], name);
	}
});

test('a description is a plain YAML scalar', (t) => {
	const bad = ['a: b', 'a #b', 'a\\b', ...'[]{}>|*&!%@`\'"'.split('').map((c) => `${c}x`)];
	for (const description of bad)
		assert.deepEqual(skillProblems(t, skillText('', { description })), [NOT_PLAIN], description);
	for (const description of ['a:b', 'a#b', 'uses [x] and "y" & z'])
		assert.deepEqual(skillProblems(t, skillText('', { description })), [], description);
});

test('an empty or absent description is reported', (t) => {
	assert.deepEqual(skillProblems(t, skillText('', { description: '' })), ['empty description']);
	assert.deepEqual(skillProblems(t, front('name: good')), ['empty description']);
});

test('the description budget is inclusive', (t) => {
	assert.equal(DESCRIPTION_MAX_CHARS, 1024);
	const at = 'd'.repeat(DESCRIPTION_MAX_CHARS);
	assert.deepEqual(skillProblems(t, skillText('', { description: at })), []);
	assert.deepEqual(skillProblems(t, skillText('', { description: `${at}d` })), [
		'description is 1025 characters (max 1024)'
	]);
});

test('the body budget is inclusive', (t) => {
	assert.equal(BODY_MAX_LINES, 220);
	// The final newline counts as the last, empty line.
	const lines = (count) => skillText('x\n'.repeat(count - 1));
	assert.deepEqual(skillProblems(t, lines(BODY_MAX_LINES)), []);
	assert.deepEqual(skillProblems(t, lines(BODY_MAX_LINES + 1)), [
		'body is 221 lines (max 220); move detail to references/'
	]);
});

test('a missing path under every checked top folder is reported', (t) => {
	const tokens = ROOT_PREFIXES.map((prefix) => `${prefix}gone/thing`);
	assert.deepEqual(
		bodyProblems(t, tokens.map((token) => `\`${token}\``).join(' ')),
		tokens.map((token) => `path does not exist: ${token}`)
	);
});

test('an existing path resolves from the root, for files and folders', (t) => {
	const files = Object.fromEntries(ROOT_PREFIXES.map((prefix) => [`${prefix}here/file.txt`, 'x']));
	const spans = ROOT_PREFIXES.map((prefix) => `\`${prefix}here/file.txt\` \`${prefix}here/\``);
	assert.deepEqual(bodyProblems(t, spans.join(' '), files), []);
});

test('a rooted path never resolves beside the file or under a driver', (t) => {
	const files = {
		[`${SKILLS}/good/tools/near.txt`]: 'x',
		[`${repoPaths.rel('ergoptia.macos')}/tools/far.txt`]: 'x'
	};
	assert.deepEqual(
		bodyProblems(
			t,
			`\`${repoPath('{tools}')}/near.txt\` \`${repoPath('{tools}')}/far.txt\``,
			files
		),
		[
			`path does not exist: ${repoPath('{tools}')}/near.txt`,
			`path does not exist: ${repoPath('{tools}')}/far.txt`
		]
	);
});

test('a relative source path resolves beside the file or under a driver root', (t) => {
	const shared = repoPaths.rel('ergoptia.shared');
	const roots = ['windows', 'macos', 'linux'].map((os) =>
		repoPaths.rel(`${productName('app', 'slug')}.${os}`)
	);
	const places = [
		`${SKILLS}/good/beside`,
		`${path.posix.dirname(shared)}/trees`,
		`${shared}/inshared`,
		...roots.map((root, i) => `${root}/indriver${i}`),
		...roots.map((root, i) => `${root}/tests/intests${i}`)
	];
	const files = Object.fromEntries(places.map((place) => [`${place}/a.lua`, 'x']));
	const spans = places.map((place) => `\`${place.split('/').pop()}/a.lua\``).join(' ');
	assert.deepEqual(bodyProblems(t, spans, files), []);
});

test('a relative path is checked when it names a source file or sits in tests/', (t) => {
	const extensions = [
		'lua',
		'ahk',
		'cjs',
		'mjs',
		'js',
		'ts',
		'py',
		'sh',
		'ps1',
		'json',
		'md',
		'toml',
		'yml',
		'yaml',
		'swift',
		'c',
		'cpp',
		'hpp',
		'html',
		'css',
		'tsv'
	];
	const tokens = [...extensions.map((ext) => `gone/a.${ext}`), 'tests/gone'];
	assert.deepEqual(
		bodyProblems(t, tokens.map((token) => `\`${token}\``).join(' ')),
		tokens.map((token) => `path does not exist: ${token}`)
	);
});

test('prose, unknown extensions, URLs and placeholders are not paths', (t) => {
	const spans = [
		'and/or',
		'gone/a.png',
		'gone/a.lua.bak',
		'a/b?x=1',
		'https://x.invalid/a.lua',
		'@scope/pkg.js',
		'tools/<name>.cjs',
		`${repoPath('{tools}')}/*.cjs`,
		`${repoPath('{tools}')}/{a}.cjs`,
		`${repoPath('{tools}')}/$x.cjs`,
		`${repoPath('{tools}')}/a|b.cjs`
	];
	assert.deepEqual(bodyProblems(t, spans.map((span) => `\`${span}\``).join(' ')), []);
});

test('quotes, punctuation, line numbers and ./ around a path are ignored', (t) => {
	const spans = [
		`""${repoPath('{tools}')}/a.cjs""`,
		`''${repoPath('{tools}')}/a.cjs''`,
		`(("${repoPath('{tools}')}/a.cjs"));`,
		`${repoPath('{tools}')}/a.cjs,;`,
		`${repoPath('{tools}')}/a.cjs..`,
		`${repoPath('{tools}')}/a.cjs:12`,
		`${repoPath('{tools}')}/a.cjs:12-40`,
		`./${repoPath('{tools}')}/a.cjs`,
		`node ${repoPath('{tools}')}/a.cjs --flag`,
		`  ${repoPath('{tools}')}/a.cjs  `
	];
	// One span at a time: the audit reports a repeated problem once.
	for (const span of spans) {
		const found = bodyProblems(t, `\`${span}\``);
		assert.deepEqual(found, [`path does not exist: ${repoPath('{tools}')}/a.cjs`], span);
		assert.deepEqual(
			bodyProblems(t, `\`${span}\``, { [`${repoPath('{tools}')}/a.cjs`]: '' }),
			[],
			span
		);
	}
});

test('only the edges of a token are cleaned', (t) => {
	const spans = [
		`${repoPath('{tools}')}/it's.cjs`,
		`${repoPath('{tools}')}/a(b).cjs`,
		`${repoPath('{tools}')}/a.cjs:1x`,
		`${repoPath('{tools}')}/a.cjs:12x.md`
	];
	assert.deepEqual(bodyProblems(t, spans.map((span) => `\`${span}\``).join(' ')), []);
	assert.deepEqual(bodyProblems(t, `\`${repoPath('{tools}')}/x/./y.cjs\``), [
		`path does not exist: ${repoPath('{tools}')}/x/./y.cjs`
	]);
});

test('a fence opens and closes only at the start of a line', (t) => {
	assert.deepEqual(bodyProblems(t, `see \`\`\`\n\`${repoPath('{tools}')}/a.cjs\`\n\`\`\``), [
		`path does not exist: ${repoPath('{tools}')}/a.cjs`
	]);
	assert.deepEqual(
		bodyProblems(t, `\`\`\`\nx \`\`\` y\n\`${repoPath('{tools}')}/a.cjs\`\n\`\`\``),
		[]
	);
});

test('a bare source file name must be tracked or untracked but not ignored', (t) => {
	const names = ['lua', 'ahk', 'cjs', 'mjs', 'js', 'py', 'sh', 'ps1', 'swift'].map(
		(ext) => `gone_file-1.x.${ext}`
	);
	assert.deepEqual(
		bodyProblems(t, names.map((name) => `\`${name}\``).join(' ')),
		names.map((name) => `no tracked file is named ${name}`)
	);
	const files = { 'deep/dir/here.lua': '', '.gitignore': 'ignored.lua\n', 'ignored.lua': '' };
	assert.deepEqual(bodyProblems(t, '`here.lua` `ignored.lua`', files), [
		'no tracked file is named ignored.lua'
	]);
});

test('user data files and odd names are not checked as bare source files', (t) => {
	const spans = ['paths.toml', 'x.json', 'x.ts', '.lua', '@x.lua', 'x.lua~', 'a+b.lua'];
	assert.deepEqual(bodyProblems(t, spans.map((span) => `\`${span}\``).join(' ')), []);
});

test('fenced blocks and text outside code spans are not references', (t) => {
	const body = [
		`${repoPath('{tools}')}/plain.cjs is prose.`,
		'```bash',
		`node \`${repoPath('{tools}')}/fenced.cjs\``,
		'```',
		`between \`${repoPath('{tools}')}/between.cjs\``,
		'```',
		`\`${repoPath('{tools}')}/fenced2.cjs\``,
		'```',
		`\`${repoPath('{tools}')}/broken`,
		'.cjs`'
	].join('\n');
	assert.deepEqual(bodyProblems(t, body), [
		`path does not exist: ${repoPath('{tools}')}/between.cjs`
	]);
});

// ==========================================
// ==========================================
// ======= 2/ npm scripts and memory ========
// ==========================================
// ==========================================

test('an npm command naming no script is reported', (t) => {
	assert.deepEqual(
		bodyProblems(t, '`npm run gone` `npm other` `npm run -s quiet` `x && npm run a:b.c-d`'),
		['gone', 'other', 'quiet', 'a:b.c-d'].map((name) => `unknown npm script "${name}"`)
	);
});

test('existing scripts and npm built-in commands are accepted', (t) => {
	const spans = [
		'npm run real',
		'npm run -s test:real',
		'npm ci',
		'npm install',
		'npm run',
		'npm test',
		'npm exec'
	];
	assert.deepEqual(bodyProblems(t, spans.map((span) => `\`${span}\``).join(' ')), []);
});

test('a bare script-shaped span of every family names a script', (t) => {
	const names = ['test', 'lint', 'build', 'codegen', 'gen', 'fix', 'check', 'sync', 'format'].map(
		(prefix) => `${prefix}:gone.x-y`
	);
	assert.deepEqual(
		bodyProblems(t, names.map((name) => `\`${name}\``).join(' ')),
		names.map((name) => `unknown npm script "${name}"`)
	);
});

test('other colon words are not scripts', (t) => {
	const spans = ['session:x11', 'xtest:gone', 'test', 'test:', 'test:a/b'];
	assert.deepEqual(bodyProblems(t, spans.map((span) => `\`${span}\``).join(' ')), []);
});

test('a memory slug is a heading of either memory folder, at any depth', (t) => {
	assert.deepEqual(bodyProblems(t, '`project-real` `decision-app` `feedback-app`'), []);
	assert.deepEqual(bodyProblems(t, '`project-gone` `decision-gone` `feedback-gone-2`'), [
		'memory entry not found: project-gone',
		'memory entry not found: decision-gone',
		'memory entry not found: feedback-gone-2'
	]);
});

test('a heading is a memory entry only when the whole line is a level-3 slug', (t) => {
	const files = {
		[`${MEMORY}/odd.md`]:
			'## project-two\n#### project-four\nsee ### project-mid\n### project-tail: text\n'
	};
	assert.deepEqual(
		bodyProblems(t, '`project-two` `project-four` `project-mid` `project-tail`', files),
		['two', 'four', 'mid', 'tail'].map((name) => `memory entry not found: project-${name}`)
	);
});

test('only the memory folders hold memory entries', (t) => {
	const files = { [`${repoPaths.rel('ergoptia.docs')}/elsewhere.md`]: '### project-outside\n' };
	assert.deepEqual(bodyProblems(t, '`project-outside`', files), [
		'memory entry not found: project-outside'
	]);
});

test('a skill named like a slug, and other hyphen words, are no memory entry', (t) => {
	const files = {
		[`${SKILLS}/project-memory/SKILL.md`]: skillText('', { name: 'project-memory' })
	};
	const spans = '`project-memory` `xproject-gone` `project-Gone` `project-gone_x` `release-notes`';
	assert.deepEqual(bodyProblems(t, spans, files), []);
});

// ==========================================
// ==========================================
// ======= 3/ Links and skill names =========
// ==========================================
// ==========================================

test('a relative link must resolve from the file', (t) => {
	const files = { [`${SKILLS}/good/references/detail.md`]: '# D\n' };
	const body =
		'[a](references/detail.md) [b](references/detail.md#part) [c](#here) ' +
		'[d](https://x.invalid/a) [e](mailto:x@y.invalid) [f](gone.md) [g](gone2.md#section) [h](./x:y)';
	assert.deepEqual(bodyProblems(t, body, files), [
		'broken link gone.md',
		'broken link gone2.md',
		'broken link ./x:y'
	]);
});

test('a named skill must exist, in each of its spellings', (t) => {
	const body = 'skill `gone-a`, skills `gone-b`, the `gone-c` skill; skill `good`, a `x` skill.';
	assert.deepEqual(bodyProblems(t, body), [
		'unknown skill "gone-a"',
		'unknown skill "gone-b"',
		'unknown skill "gone-c"'
	]);
});

test('AGENTS.md, the memory index and every skill reference file are audited', (t) => {
	const reference = `${SKILLS}/good/references/deep/detail.md`;
	const fixture = repo(t, {
		'AGENTS.md': `\`${repoPath('{tools}')}/agents-gone.cjs\` \`${repoPath('{tools}')}/agents-gone.cjs\`\n`,
		[`${MEMORY}/README.md`]: '[x](gone.md)\n',
		[reference]: '`npm run gone`\n',
		[`${SKILLS}/good/references/notes.txt`]: '`npm run unread`\n',
		[`${MEMORY}/other.md`]: '`npm run unread`\n'
	});
	assert.deepEqual(fixture.audit(), [
		`AGENTS.md: path does not exist: ${repoPath('{tools}')}/agents-gone.cjs`,
		`${MEMORY}/README.md: broken link gone.md`,
		`${reference}: unknown npm script "gone"`
	]);
});

test('reference files are reported in path order', (t) => {
	const names = ['b.md', 'a.md', 'c.md'];
	const files = Object.fromEntries(
		names.map((name) => [`${SKILLS}/good/references/${name}`, '`npm run gone`\n'])
	);
	assert.deepEqual(
		repo(t, files)
			.audit()
			.map((problem) => path.posix.basename(problem.split(':')[0])),
		['a.md', 'b.md', 'c.md']
	);
});
