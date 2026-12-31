// tools/test/test-convention-lint.cjs

/**
 * ==============================================================================
 * MODULE: Convention Lint
 * DESCRIPTION:
 * What the convention lint refuses, rewrites and prints on a planted checkout.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { spawnSync } = require('node:child_process');
const { syncBuiltinESMExports } = require('node:module');
const fs = require('node:fs');
const path = require('node:path');

const { rel, expand } = require('../lib/repo-paths.cjs');
const products = require('../lib/product/products.cjs');
const { withScratchRepository } = require('./lib/scratch-repository.cjs');
const { mountList } = require('../build/build-module-mounts.cjs');
const { main, TREES, checkNoCoAuthor } = require('../lint/lint-conventions.js');
const fixture = require('./lib/convention-lint-fixture.cjs');

const { AHK, LUA, OK, SHARED, SMALL, banner, plant, rule } = fixture;
const lint = fixture.runner(main);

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
	// Only the file that reads the selection is held to the guard.
	['win/other.ahk', '; win/other.ahk\nx := GetUIASelection()\n', []],
	// A comment is not part of the code around it.
	[
		'win/inputhook.ahk',
		'; win/inputhook.ahk\nWrapSymbols_GetActivePairs()/* why */.Has(c)\nx := GetUIASelection()\n',
		[]
	],
	[
		'win/inputhook.ahk',
		'; win/inputhook.ahk\nP :=; why\nWrapSymbols_GetActivePairs()\nP.Has(c)\nx := GetUIASelection()\n',
		[]
	],
	at(
		AHK,
		`\n\n; ${'='.repeat(13)}\n; ===== T =====\n; ${'='.repeat(13)}\n`,
		':5  Minor section needs 3 blank lines before it, found 2'
	),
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
	assert.throws(() => lint(root), /Command failed: git ls-files/);
	assert.throws(
		() => checkNoCoAuthor({ root, violations: 0, warn: () => {} }),
		/Command failed: git rev-parse --git-dir/
	);
	fs.renameSync(`${gitDir}-away`, gitDir);

	// The hex baseline only goes down.
	const owned = `${SHARED}/ui/theme.css`;
	const used = `${SHARED}/ui/page.css`;
	const baseline = `${rel('tools.lint')}/baselines/hex-literal-baseline.json`;
	write(owned, 'a { color: #123456 }\n');
	write(used, 'a {\n color: #abc; b: #def }\n');
	git('add', '-A');
	const hint =
		'Use a var(--theme-*) token or the generated native palette (common/core/ui/data/native_theme.toml).';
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

/** A folder added to a tree is read without a list; copies and foreign code are not. */
function added(repo) {
	const { root, write } = repo;
	plant(repo);
	write('win/brand/new/c.ahk', 'x := 1\n');
	for (const file of [
		'win/vendor/v.ahk',
		'win/node_modules/n.ahk',
		'win/_generated/g.ahk',
		'win/docs/history/h.ahk',
		'win/mounted/m.ahk',
		'win/one.ahk',
		'win/ignored/i.ahk'
	])
		write(file, 'x := 1\n');
	write('.gitignore', 'ignored/\n');
	const run = lint(root, { mounts: ['win/mounted', 'win/one.ahk'] });
	assert.equal(run.printed[1], '  AHK files : 2');
	assert.deepEqual(run.warned, [
		'win/brand/new/c.ahk:1  First non-empty line is not a comment: x := 1'
	]);
	// A tracked file deleted from the checkout is not read.
	repo.git('add', '-A');
	fs.rmSync(path.join(root, 'win/brand/new/c.ahk'));
	assert.deepEqual(lint(root, { mounts: ['win/mounted', 'win/one.ahk'] }).warned, []);
}

/** What a walk leaves out, line endings, and titles with no room above. */
function walking(repo) {
	const { root, write } = repo;
	plant(repo);
	for (const folder of ['node_modules', '.git-not', 'vendor', '.git'])
		write(`lua/${folder}/x.lua`, 'return 1\n');
	write('lua/deep/er/y.lua', 'return 1\n');
	// A link to nothing is not a source. Creating one needs a privilege on Windows.
	if (process.platform !== 'win32') fs.symlinkSync('nowhere', path.join(root, 'lua/gone.lua'));
	write(LUA, '-- lua/b.lua\r\n\r\n-- ======= T =====\r\n');
	assert.deepEqual(lint(root).warned.sort(), [
		'lua/.git-not/x.lua:1  First non-empty line is not a comment: return 1',
		'lua/b.lua:3  Unbalanced = counts: 7 left vs 5 right',
		'lua/deep/er/y.lua:1  First non-empty line is not a comment: return 1'
	]);
	for (const file of ['lua/.git-not/x.lua', 'lua/deep/er/y.lua', 'lua/b.lua'])
		write(file, '-- lua/b.lua\n');
	// A banner that opens the file has no blank line before it, one title line has none to fix.
	const opening = `-- ${'='.repeat(13)}\n-- ===== T =====\n-- ${'='.repeat(13)}\n`;
	write('lua/b.lua', opening);
	assert.deepEqual(lint(root).warned, [
		`${LUA}:1  Header comment does not look like a file path: -- ${'='.repeat(13)}`,
		`${LUA}:2  Minor section needs 3 blank lines before it, found 0`
	]);
	write(LUA, '-- ===== lua/b.lua =====\n');
	assert.equal(lint(root).warned.length, 2, 'two missing rules, no blank-line demand');
}

/** A file another program removes between the listing and its reading is not source. */
function vanishing(repo) {
	const { root, write } = repo;
	plant(repo);
	const gone = [
		['win/brief.ahk', 'x := 1\n', []],
		['lua/brief.lua', 'return 1\n', []],
		[`${SHARED}/brief.toml`, 'BadKey = 1\n', []],
		['win/fixed.ahk', 'x := 1\n', ['--fix-banners', '--fix-unbalanced', '--fix-spacing']]
	];
	const read = fs.readFileSync;
	for (const [file, text, flags] of gone) {
		write(file, text);
		const full = path.join(root, file);
		let removed = 0;
		const watched = (name, ...rest) => {
			if (name === full && fs.existsSync(full)) {
				fs.rmSync(full);
				removed += 1;
			}
			return read(name, ...rest);
		};
		fs.readFileSync = watched;
		syncBuiltinESMExports();
		try {
			const run = lint(root, ...flags);
			assert.deepEqual([run.warned, run.status], [[], 0], file);
			assert.equal(removed, 1, `${file} went away while it was read`);
		} finally {
			fs.readFileSync = read;
			syncBuiltinESMExports();
		}
	}
	// Any other refusal stops the lint: a file nobody could read was not checked.
	write('win/held.ahk', '; win/held.ahk\n');
	const held = path.join(root, 'win/held.ahk');
	fs.readFileSync = (name, ...rest) => {
		if (name === held) throw Object.assign(new Error('held'), { code: 'EACCES' });
		return read(name, ...rest);
	};
	syncBuiltinESMExports();
	try {
		assert.throws(() => lint(root), /held/);
	} finally {
		fs.readFileSync = read;
		syncBuiltinESMExports();
	}
}

/** Which history a trailer is searched in. */
function history(repo) {
	const { root, git } = repo;
	plant(repo);
	const signed = (subject) =>
		git('commit', '-q', '--allow-empty', '-m', `${subject}\n\nCo-Authored-By: x`);
	const empty = (count) => {
		for (let i = 0; i < count; i++) git('commit', '-q', '--allow-empty', '-m', `n${i}`);
	};
	signed('old');
	empty(20);
	assert.deepEqual(lint(root).warned, [], 'without a release ref, the last twenty');
	git('reset', '-q', '--hard', 'HEAD~1');
	assert.equal(lint(root).warned.length, 1);
	// What dev already published is accepted history.
	git('update-ref', 'refs/remotes/origin/dev', 'HEAD');
	assert.deepEqual(lint(root).warned, []);
}

/** Each tree of the default scan is read, and nothing beside them. */
function layout(repo) {
	const checkout = path.join(repo.root, 'checkout');
	const put = (file, text) => repo.write(`checkout/${file}`, text);
	const counts = {};
	for (const [language, comment] of [
		['ahk', ';'],
		['lua', '--']
	]) {
		for (const tree of TREES[language])
			put(`${expand(tree)}/fresh/fixture.${language}`, `${comment} a/fixture.${language}\n`);
		put(`outside.${language}`, 'x\n');
		counts[language] = TREES[language].length;
	}
	for (const tree of TREES.toml) put(`${expand(tree)}/fixture.toml`, 'a = 1\n');
	put('outside.toml', 'A = 1\n');
	put(`${rel('ergoptia.windows')}/pyproject.toml`, 'A = 1\n');
	// A driver's entry point names no path; a module beside it does.
	put(`${rel('ergoptia.macos')}/init.lua`, '--- init.lua\n');
	repo.write('config/other.toml', 'a = 1\n');
	// The maintainer's configuration repository still bears the former folder name.
	const sibling = products.manifest.products.app.former[0].folder;
	repo.write(`config/${sibling}/sibling.toml`, 'a = 1\n');
	repo.write(`config/${sibling}/deep/nested.toml`, 'a = 1\n');
	repo.write(`config/${sibling}/deep/note.txt`, 'A = 1\n');
	repo.write(`config/${sibling}/vendor/foreign.toml`, 'A = 1\n');
	// A folder a package is copied into holds nothing of its own.
	put(`${mountList()[0].to}/copy.lua`, 'x\n');
	put(`${SHARED}/ui/changelog/script.js`, "btnGh.style.display = 'none';\n");
	put(`${SHARED}/ui/changelog/style.css`, '.btn-github {\n\tdisplay: none;\n}\n');
	put(`${rel('tools.lint')}/baselines/hex-literal-baseline.json`, '{}\n');
	repo.git('add', '-A');
	const run = lint(checkout, { trees: TREES, mounts: undefined });
	assert.deepEqual(run.printed.slice(1, 4), [
		`  AHK files : ${counts.ahk}`,
		`  Lua files : ${counts.lua + 1}`,
		`  TOML files: ${TREES.toml.length + 2}`
	]);
	assert.deepEqual(run.warned, []);
	// The shared data always holds TOML: an empty one is a stale path.
	fs.rmSync(path.join(checkout, `${SHARED}/fixture.toml`));
	assert.throws(() => lint(checkout, { trees: TREES }), /no \.toml found under /);
}

/** The committed checkout passes, and loading the module lints nothing. */
function committed() {
	const script = require.resolve('../lint/lint-conventions.js');
	const run = spawnSync(process.execPath, [script, '--fail-on-violations'], { encoding: 'utf8' });
	assert.equal(run.status, 0, run.stderr);
	assert.match(run.stdout, /no violations found/);
	const loaded = spawnSync(process.execPath, ['-e', `require(${JSON.stringify(script)})`], {
		encoding: 'utf8'
	});
	assert.deepEqual([loaded.status, loaded.stdout], [0, '']);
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

for (const body of [checks, repository, vanishing, history, added, walking, layout, empty])
	withScratchRepository(body);
committed();
console.log('convention lint: ok');
