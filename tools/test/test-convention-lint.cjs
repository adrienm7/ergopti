// tools/test/test-convention-lint.cjs

/**
 * ==============================================================================
 * MODULE: Convention Lint
 * DESCRIPTION:
 * What the convention lint refuses, rewrites and prints on a planted checkout.
 * ==============================================================================
 */

'use strict';

// A hook's GIT_DIR / GIT_INDEX_FILE must not reach a fixture repository's git calls.
require('./lib/isolated-git-env.cjs').isolateProcessGitEnv();

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');

const { rel } = require('../lib/repo-paths.cjs');
const { withScratchRepository } = require('./lib/scratch-repository.cjs');
const { main } = require('../lint/lint-conventions.js');

const SHARED = rel('ergoptia.shared');
const SCANS = { ahk: ['win'], lua: ['lua'], toml: ['{ergoptia.shared}'] };
const AHK = 'win/a.ahk';
const LUA = 'lua/b.lua';
const rule = (marker, title, equals) => `${marker} ${'='.repeat(equals * 2 + 2 + title.length)}`;
/** A banner as the conventions want it, after its blank lines. */
const banner = (marker, title, equals) => {
	const line = `${marker} ${'='.repeat(equals)} ${title} ${'='.repeat(equals)}`;
	const rules = Array(equals === 7 ? 2 : 1).fill(rule(marker, title, equals));
	return [...Array(equals === 7 ? 5 : 3).fill(''), ...rules, line, ...rules].join('\n');
};

/** Runs the lint on the planted checkout; returns its status, output and warnings. */
function lint(root, ...argv) {
	const given = typeof argv[0] === 'object' ? argv.shift() : {};
	const printed = [];
	const warned = [];
	const { log, warn } = console;
	console.log = (line) => printed.push(line);
	console.warn = (line) => warned.push(line.replace(/^ {2}WARN {2}/, ''));
	try {
		return { status: main(argv, { root, scans: SCANS, ...given }), printed, warned };
	} finally {
		Object.assign(console, { log, warn });
	}
}

/** A checkout that follows every convention. */
function plant({ write, git }) {
	write(AHK, `; win/a.ahk\n${banner(';', 'One', 7)}\n${banner(';', 'Two', 5)}\nx := 1\n`);
	write(LUA, `--- lua/b.lua\n${banner('--', 'One', 7)}\n${banner('---', 'Two', 5)}\n`);
	write(`${SHARED}/data.toml`, '# Comment = 1\n[Section]\nsnake_case = 1\n');
	write(`${SHARED}/ui/changelog/script.js`, "btnGh.style.display = 'none';\n");
	write(`${SHARED}/ui/changelog/style.css`, '.btn-github {\n\tdisplay: none;\n}\n');
	write(rel('tools.lint') + '/hex-literal-baseline.json', '{}\n');
	git('add', '-A');
	git('commit', '-q', '-m', 'planted');
}

const OK = 'lint-conventions: OK — no violations found.';

/** A clean tree, then what each check reports. */
function checks(repo) {
	const { root, write, read, git } = repo;
	plant(repo);
	const clean = lint(root);
	assert.deepEqual(clean.warned, []);
	assert.deepEqual(clean.printed, [
		'lint-conventions: scanning…',
		'  AHK files : 1',
		'  Lua files : 1',
		'  TOML files: 1',
		'',
		'',
		OK
	]);
	assert.equal(clean.status, 0);

	const reported = (file, text) => {
		const before = fs.existsSync(path.join(root, file)) ? read(file) : null;
		write(file, text);
		const { warned } = lint(root);
		if (before === null) fs.rmSync(path.join(root, file));
		else write(file, before);
		return warned;
	};
	for (const [file, text, expected] of HEADERS)
		assert.deepEqual(reported(file, text), expected, text);
	for (const [file, text, expected] of CONTENT)
		assert.deepEqual(reported(file, text), expected, text);

	// The exit status follows the flags.
	write(LUA, 'return 1\n');
	for (const [argv, status] of [
		[[], 0],
		[['--fail-on-violations'], 1],
		[['--fail-on-violations', '--warn-only'], 0]
	]) {
		const run = lint(root, ...argv);
		assert.equal(run.status, status, argv.join(' '));
		assert.deepEqual(run.printed.slice(5), [
			'',
			'lint-conventions: 1 violation(s) found.',
			...(status === 0 ? ['  (running in warn-only mode — exit 0)'] : [])
		]);
	}
}

const header = (text) => [`lua/b.lua:1  First non-empty line is not a comment: ${text}`];
const HEADERS = [
	[LUA, '', ['lua/b.lua:1  File is empty or has no content in first 5 lines']],
	[
		LUA,
		'\n\n\n\n\n-- lua/b.lua\n',
		['lua/b.lua:1  File is empty or has no content in first 5 lines']
	],
	[LUA, '\n\n\n\n-- lua/b.lua\n', []],
	[LUA, '\uFEFF-- lua/b.lua\r\n', []],
	[LUA, '\n  \nreturn 1\n', ['lua/b.lua:3  First non-empty line is not a comment: return 1']],
	[LUA, `${'x'.repeat(70)}\n`, header('x'.repeat(60))],
	[LUA, '; lua/b.lua\n', header('; lua/b.lua')],
	[LUA, '--\n', header('--')],
	[
		AHK,
		'-- win/a.ahk\n',
		[
			'win/a.ahk:1  First non-empty line is not a comment: -- win/a.ahk',
			'win/a.ahk:1  Lua-style comment (-- comment) found in AHK file.'
		]
	],
	[
		LUA,
		'-- a sentence about nothing in particular, long enough to be cut off\n',
		[
			'lua/b.lua:1  Header comment does not look like a file path: -- a sentence about nothing in particular, long enough to be'
		]
	],
	[AHK, ';win\\a.ahk\n', []]
];

const head = { [AHK]: '; win/a.ahk\n', [LUA]: '-- lua/b.lua\n' };
const at = (file, text, ...warnings) => [
	file,
	head[file] + text,
	warnings.map((warning) => `${file}${warning}`)
];
const toml = `${SHARED}/new.toml`;
const blank = (count) => '\n'.repeat(count);
const majors = (marker, lines) => [`${marker} ${'='.repeat(19)}`, ...lines].join('\n');
const CONTENT = [
	[
		toml,
		'  Key = 1\n_Ok = 2\nx = "A = 1"\n[T]\n# B = 1\n',
		[`${SHARED}/new.toml:1  PascalCase TOML key: "Key" — use snake_case`]
	],
	[`${SHARED}/paths.toml`, 'Key = 1\n', []],
	[`${SHARED}/tests/corpus/layouts/source/a.toml`, 'KeyA = 1\n', []],
	at(AHK, 'x := JSON.parse("1")\n', '  JSON.parse() is not valid AHK. Use JsonParse() instead.'),
	at(AHK, '; JSON.parse(\n/* JSON.parse(\n*/\n'),
	at(AHK, '  -- note\n', ':2  Lua-style comment (-- comment) found in AHK file.'),
	at(AHK, 'x--\n--y\n'),
	at(
		AHK,
		'x := "`""\n',
		":2  Found backtick-escaped quote (`\"). Prefer single-quoted strings '...' for cleaner Regex/literals in AHK v2."
	),
	at(AHK, '  ; a `" in a comment\n'),
	['win/wrap_symbols_config.ahk', '; win/wrap_symbols_config.ahk\nx := "`""\n', []],
	// The typed-selection read is guarded by the active wrap pairs.
	...[
		['x := GetUIASelection()\n', true],
		['x := 1\n', false],
		['_UIA_WRAP_PAIRS.Has(c)\nx := GetUIASelection()\n', false],
		['WrapSymbols_GetActivePairs().Has(c)\nx := GetUIASelection()\n', false],
		['P := WrapSymbols_GetActivePairs()\nP.Has(c)\nx := GetUIASelection()\n', false],
		[
			'A := WrapSymbols_GetActivePairs()\nB := WrapSymbols_GetActivePairs()\nB.Has(c)\nx := GetUIASelection()\n',
			false
		],
		['P := WrapSymbols_GetActivePairs()\nQ.Has(c)\nx := GetUIASelection()\n', true],
		['; GetUIASelection()\n', false]
	].map(([body, refused]) => [
		'win/inputhook.ahk',
		`; win/inputhook.ahk\n${body}`,
		refused
			? [
					'win/inputhook.ahk  GetUIASelection used without an active-pairs .Has guard. This causes severe lag.'
				]
			: []
	]),
	// Blank lines before a section.
	at(LUA, `${blank(4)}${majors('--', ['-- ===== x'])}\n`),
	at(
		AHK,
		`${blank(4)}; ${'='.repeat(17)}\n; ${'='.repeat(17)}\n; ======= T =======\n; ${'='.repeat(17)}\n; ${'='.repeat(17)}\n`,
		':8  Major section needs 5 blank lines before it, found 4'
	),
	at(
		LUA,
		`${blank(2)}-- ${'='.repeat(13)}\n-- ===== T =====\n-- ${'='.repeat(13)}\n`,
		':5  Minor section needs 3 blank lines before it, found 2'
	),
	[
		LUA,
		'-- ===== lua/b.lua =====\n',
		[
			'lua/b.lua:1  Minor banner needs 1 rule line(s) above the title, found 0',
			'lua/b.lua:1  Minor banner needs 1 rule line(s) below the title, found 0'
		]
	],
	// Banner counts, markers and lengths.
	at(
		LUA,
		`${blank(6)}-- ${'='.repeat(17)}\n-- ======= T =======\n-- ${'='.repeat(17)}\n--- ${'='.repeat(17)}\n-- ${'='.repeat(16)}\n`,
		':9  Major banner needs 2 rule line(s) above the title, found 1',
		':9  Major banner needs 2 rule line(s) below the title, found 3',
		":11  Banner marker '---' does not match title line marker '--'",
		':12  Banner line length 19 does not match title line length 20'
	),
	at(
		LUA,
		`${blank(3)}--- ${'='.repeat(13)}\n-- ===== T =====\n-- ${'='.repeat(12)}\n`,
		":5  Banner marker '---' does not match title line marker '--'",
		':7  Banner line length 15 does not match title line length 16'
	),
	at(LUA, '-- ======= T =====\n', ':2  Unbalanced = counts: 7 left vs 5 right')
];

/** Each fixer rewrites what its check reports, and keeps the mark and the endings. */
function fixes(repo) {
	const { root, write, read } = repo;
	plant(repo);
	const fixed = (flag, file, before, after, what) => {
		write(file, before);
		const run = lint(root, flag);
		assert.ok(
			run.printed.includes(`  Fixed ${what} in ${before === after ? 0 : 1} file(s).`),
			run.printed.join('\n')
		);
		assert.equal(read(file), after, `${flag} ${JSON.stringify(before)}`);
		return run;
	};
	const banners = (before, after) => fixed('--fix-banners', LUA, before, after, 'banners');
	const top = `-- lua/b.lua\n${blank(5)}`;
	const good = banner('--', 'T', 7).trimStart();
	const title = '-- ======= T =======';
	const fill = rule('--', 'T', 7);
	banners(`${top}${title}\n`, `${top}${good}\n`);
	banners(`${top}--- ${'='.repeat(3)}\n${title}\n${fill}\n-- =\nx\n`, `${top}${good}\nx\n`);
	// Two titles: each gets its own rules, the first one's do not move the second.
	banners(`${top}${title}\n${blank(5)}${title}\n`, `${top}${good}\n${blank(5)}${good}\n`);
	const minor = '-- ===== T =====';
	banners(`${top}${minor}\n`, `${top}${banner('--', 'T', 5).trimStart()}\n`);
	// A surplus rule stays, to be read by a person; an unbalanced title is left.
	const surplus = `${top}${fill}\n${good}\n`;
	banners(surplus, surplus);
	banners(`${top}-- ======= T =====\n`, `${top}-- ======= T =====\n`);
	banners(
		`\uFEFF${top}${title}\n`.replace(/\n/g, '\r\n'),
		`\uFEFF${top}${good}\n`.replace(/\n/g, '\r\n')
	);

	const balance = (before, after) =>
		fixed('--fix-unbalanced', LUA, before, after, 'unbalanced = counts');
	balance(`${top}-- =\n-- ===== T =======\n-- =\n`, `${top}${fill}\n${title}\n${fill}\n`);
	balance(`${top}-- ======= T =====\nx\n`, `${top}${title}\nx\n`);
	balance(`-- ===== T =======`, title);
	balance(`${top}${good}\n`, `${top}${good}\n`);

	const space = (before, after) => fixed('--fix-spacing', LUA, before, after, 'section spacing');
	const head = '-- lua/b.lua';
	const two = `${fill}\n${fill}\n${title}`;
	const one = `${rule('--', 'T', 5)}\n${minor}`;
	space(`${head}\n${two}\n${blank(1)}${one}\n`, `${head}\n${blank(5)}${two}\n${blank(3)}${one}\n`);
	space(`${head}\n${blank(5)}${two}\n`, `${head}\n${blank(5)}${two}\n`);
	// A title without the room for its rules is not a section.
	space(`${title}\n`, `${title}\n`);
}

/** Commit trailers, web pages and the hex baseline. */
function repository(repo) {
	const { root, write, read, git } = repo;
	plant(repo);
	git('commit', '-q', '--allow-empty', '-m', 'x\n\n  Claude-Session: y');
	assert.deepEqual(
		lint(root).warned,
		['git-log:3  Tool attribution trailer found in recent commit: Claude-Session: y'].map((line) =>
			`  WARN  ${line}`.replace(/^ {2}WARN {2}/, '')
		)
	);
	git('commit', '-q', '--allow-empty', '--amend', '-m', 'x\n\nNo Co-Authored-By: here');
	assert.deepEqual(lint(root).warned, []);

	const script = `${SHARED}/ui/changelog/script.js`;
	const style = `${SHARED}/ui/changelog/style.css`;
	write(script, 'btnGh.style.display = "none";\n');
	assert.deepEqual(lint(root).warned, []);
	write(script, '');
	write(style, '.btn-github {\n}\n.other { display: none; }\n');
	assert.deepEqual(lint(root).warned, [
		`${script}  Does not hide GitHub button on clearContent().`,
		`${style}  Does not hide .btn-github by default.`
	]);
	write(script, "btnGh.style.display = 'none';\n");
	write(style, '.btn-github{display:none;}\n');
	// A page that moved is not a page that follows the rule.
	for (const file of [script, style]) {
		const text = read(file);
		fs.rmSync(path.join(root, file));
		assert.throws(() => lint(root), /ENOENT/, file);
		write(file, text);
	}
	// Nor is a history Git cannot read a history without a trailer.
	const gitDir = path.join(root, '.git');
	fs.renameSync(gitDir, `${gitDir}-away`);
	assert.throws(() => lint(root), /Command failed: git rev-parse --git-dir/);
	fs.renameSync(`${gitDir}-away`, gitDir);

	// The hex baseline only goes down.
	const owned = `${SHARED}/ui/theme.css`;
	const used = `${SHARED}/ui/page.css`;
	const baseline = `${rel('tools.lint')}/hex-literal-baseline.json`;
	write(owned, 'a { color: #123456 }\n');
	write(used, 'a {\n color: #abc; b: #def }\n');
	git('add', '-A');
	const hint =
		'Use a var(--theme-*) token or the generated native palette (_shared/core/ui/data/native_theme.toml).';
	assert.deepEqual(lint(root).warned, [
		`${used}:2  2 hex colour literal(s) outside the theme, baseline 0 (2:#abc, 2:#def). ${hint}`
	]);
	const written = lint(root, '--update-hex-baseline');
	assert.ok(written.printed.includes(`  Wrote ${path.join(root, baseline)} (1 file(s)).`));
	assert.equal(read(baseline), `{\n\t"${used}": 2\n}\n`);
	assert.deepEqual(lint(root).warned, []);
	write(used, 'a { color: #abc }\n');
	assert.deepEqual(lint(root).warned, [
		`${used}  Only 1 hex colour literal(s) remain, baseline says 2: lower it with --update-hex-baseline.`
	]);
	write(used, 'a { }\n');
	assert.deepEqual(lint(root).warned, [
		`${used}  Has no hex colour literal left (or is gone), but the baseline lists it: lower it with --update-hex-baseline.`
	]);
}

/** A file in a folder listed inside another listed folder is read once. */
function nested(repo) {
	const { root, write } = repo;
	plant(repo);
	write('win/inner/c.ahk', 'x := 1\n');
	const scans = { ...SCANS, ahk: ['win', 'win/inner'] };
	const run = lint(root, { scans });
	assert.equal(run.printed[1], '  AHK files : 2');
	assert.equal(run.warned.length, 1, run.warned.join('\n'));
}

/** A folder that yields nothing is a moved folder. */
function empty(repo) {
	const { root, write } = repo;
	plant(repo);
	fs.rmSync(path.join(root, LUA));
	write(LUA, '-- lua/b.lua\n');
	fs.rmSync(path.join(root, AHK));
	assert.throws(() => lint(root), /no \.ahk found under win\./);
	write(AHK, '; win/a.ahk\n');
	fs.rmSync(path.join(root, LUA));
	assert.throws(() => lint(root), {
		message:
			'lint-conventions: FATAL — no .lua found under lua. The scan path is stale; ' +
			'fix it rather than letting the checks pass on an empty set.'
	});
}

for (const body of [checks, fixes, repository, nested, empty]) withScratchRepository(body);
console.log('convention lint: ok');
