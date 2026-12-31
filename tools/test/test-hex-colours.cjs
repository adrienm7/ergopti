// tools/test/test-hex-colours.cjs

/**
 * ==============================================================================
 * MODULE: Hex Colour Scanner Guard
 * DESCRIPTION:
 * Pins what `tools/lint/hex-colours.cjs` counts as a colour literal, and that
 * its census reads the real driver tree.
 *
 * ROOT CAUSE ENCODED:
 * The parity audit counted the colours with a one-off grep that no later step
 * could rerun, so "810 literals" could neither be confirmed nor driven down.
 * A scanner that counted comments, issue numbers or HTML entities would make
 * every later number meaningless, and one that read an empty tree would report
 * a clean theme while measuring nothing.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const { spawnSync } = require('node:child_process');
const { withScratchRepository } = require('./lib/scratch-repository.cjs');
const hex = require('../lint/hex-colours.cjs');

const ROOT = path.resolve(__dirname, '..', '..');

/** The lower-cased literal values one text yields. */
function values(text, extension) {
	return hex.scanText(text, extension).map((found) => found.value);
}

// 1. CSS: three, six and eight digits count; comments, selectors and longer
//    runs (an issue number) do not.
assert.deepEqual(
	values(
		'a { color: #FFF; border: 1px solid #1E88E5; }\n' +
			'/* was #123456 */\n' +
			'#add-button { background: #11223344; }\n' +
			'b { content: "#1234"; }\n',
		'.css'
	),
	['#fff', '#1e88e5', '#11223344']
);

// 2. HTML: an entity is not a colour, and a commented-out style is not either.
assert.deepEqual(
	values('<p>it&#039;s</p><!-- #ff0000 --><b style="color:#0a84ff">x</b>', '.html'),
	['#0a84ff']
);

// 3. JavaScript: a line comment is dropped, a URL is kept as code.
assert.deepEqual(
	values("const a = '#1e88e5'; // #ff0000\nconst u = 'https://x.test/a'; const b = '#000';", '.js'),
	['#1e88e5', '#000']
);

// 4. Lua: line and long comments are dropped.
assert.deepEqual(
	values('local c = "#e53935" -- #000000\n--[[ #111111\n]] local d = "#43a047"', '.lua'),
	['#e53935', '#43a047']
);

// 5. AutoHotkey: a `;` comment is dropped, a `;` inside code is not a comment.
assert.deepEqual(values('Hex := "#AD61FF" ; #000000\nX := "a;b"\n/* #222222 */', '.ahk'), [
	'#ad61ff'
]);

// 6. TOML, Python and shell open comments with `#`: only quoted literals count.
assert.deepEqual(values('color = "#1e88e5" # was #ff0000\n# #00ff00\n', '.toml'), ['#1e88e5']);

// 7. Line numbers survive a removed multi-line comment.
assert.deepEqual(
	hex.scanText('/* one\ntwo\nthree */\nx { color: #abc; }', '.css').map((found) => found.line),
	[4]
);

// 8. A language without a rule is refused rather than silently skipped.
assert.throws(() => hex.scanText('#fff', '.md'), /no scanning rule/);

// 9. The census reads the real tree: the shared pages are in it, tests are not,
//    and the --accent survey finds stylesheets to survey.
const files = hex.scannedFiles(ROOT);
assert.ok(files.length > 100, `the scan covers ${files.length} file(s); the scan path is stale`);
assert.ok(
	files.some((file) => file.startsWith(`${hex.DRIVERS_REL}/common/ui/`) && file.endsWith('.css')),
	'the shared stylesheets are scanned'
);
assert.ok(
	!files.some((file) => /(^|\/)tests?\//.test(file)),
	'test fixtures are not part of the census'
);
// 10. The Lab's keyviz copies keep the package's own palette and are left out;
//     the trainer page that loads it is still scanned.
assert.ok(
	!files.includes(`${hex.DRIVERS_REL}/common/ui/keyviz.css`),
	'the keyviz mount is not part of the census'
);
assert.ok(
	require('../codegen/layouts/codegen-keyviz-bundle.cjs').BUNDLES.every(
		({ output, style }) => !files.includes(output) && !files.includes(style)
	),
	'the generated keyviz bundle is not part of the census'
);
assert.ok(
	files.includes(`${hex.DRIVERS_REL}/common/ui/ergotype/style.css`),
	'the trainer page beside it is scanned'
);
const result = hex.census(ROOT);
assert.ok(result.gate.literals > 0 && result.audit.literals > 0, 'the census measured nothing');
assert.match(hex.formatCensus(result), /--accent declarations: \d+/);

// 11. What each language hides and keeps.
assert.deepEqual(values('x /* #111\n #222 */ #333 /* #444 */ #555', '.css'), ['#333', '#555']);
assert.deepEqual(values('<!-- #111\n --> #222 <!-- #333 -->\n/* #444 */ #555 // #666', '.html'), [
	'#222',
	'#555'
]);
assert.deepEqual(values('// #111\nx // #222\n"a:" //#333', '.mjs'), []);
assert.deepEqual(values('"x://h/#111" "a\\//#222" #333', '.cjs'), ['#111', '#222', '#333']);
assert.deepEqual(values('a /* #111 */ // #222\n', '.swift'), []);
assert.deepEqual(values('--[==[ #111\n ]] #222 ]==] #333 -- #444\n// #555', '.lua'), [
	'#333',
	'#555'
]);
assert.deepEqual(values('/* #111 */\n; #222\nx\t; #333\ny;#444', '.ahk'), ['#444']);
assert.deepEqual(values('{"a": "#111", "b": "// #222"}', '.json'), ['#111', '#222']);
for (const extension of ['.toml', '.py', '.sh'])
	assert.deepEqual(values('a = \'#111\' b="#222" #333 "#444 " " #555" "#1234"', extension), [
		'#111',
		'#222'
	]);
assert.deepEqual(
	values('&#039; a#111 ab#222 #abcdef01 #abcdef0 #abcde #ab #12345678 #123-4 #AbC;', '.css'),
	['#abcdef01', '#12345678', '#abc']
);
// A removed comment leaves nothing behind, and another language's marker is text.
for (const [text, extension] of [
	['/* a */#abc', '.css'],
	['<!-- a -->#abc', '.html'],
	['#abc ;c', '.ahk'],
	['#abc--c', '.lua'],
	['"<!--" #abc "-->"', '.js'],
	['{"a": "/* #abc */"}', '.json'],
	['"/*" #abc "*/"', '.lua']
])
	assert.deepEqual(values(text, extension), ['#abc'], `${extension} ${text}`);
assert.deepEqual(values('#abcd//c', '.js'), []);
// Windows line endings and removed comments leave the line numbers alone.
assert.deepEqual(hex.scanText('<!--\r\n\r\n--><b>\r\n#abc', '.html'), [{ value: '#abc', line: 4 }]);
assert.deepEqual(hex.scanText('--[[\n\n]]\n"#abc"', '.lua'), [{ value: '#abc', line: 4 }]);

// 12. The census of a planted tree, counted by area.
withScratchRepository(({ root, write, remove, git }) => {
	const at = (file) => `${hex.DRIVERS_REL}/${file}`;
	const shared = path.posix.basename(require('../lib/paths.cjs').SHARED_REL);
	assert.throws(
		() => hex.scannedFiles(root),
		new RegExp(
			`^Error: hex-colours: no source file found under ${hex.DRIVERS_REL}; the scan path is stale\\.$`
		)
	);
	const planted = {
		[`${shared}/ui/b.css`]:
			':root { --accent : #AABBCC ; } /* --accent: #000000 */ a{--accent:red}',
		[`${shared}/ui/a.css`]: '.a { --accent: RED; color: #abc }',
		[`${shared}/core/c.js`]: 'const c = "#abcdef"; x = "--accent: blue"; // #ABCDEF',
		'os_one/d.lua': 'return "#111111", "#222222", "#333333", "#444444"',
		'os_two/e.ahk': 'x := "plain"',
		'os_two/g.css': 'a { b: #111111 } /* #555555 */',
		'os_two/h.ahk': '; #666666'
	};
	const ignored = [
		'old/f.css',
		'os_one/tests/f.css',
		'os_one/test/f.css',
		'test/f.css',
		'os_one/vendor/f.css',
		'os_one/notes.md'
	];
	for (const [file, text] of Object.entries(planted)) write(at(file), text);
	for (const file of ignored) write(at(file), '#ff0000 #ff0000');
	write(at('os_one/gone.css'), '#ff0000');
	write('outside.css', '#ff0000');
	git('add', '-A');
	remove(at('os_one/gone.css'));
	write(at('os_one/untracked.css'), '#ff0000');

	assert.deepEqual(hex.scannedFiles(root), Object.keys(planted).map(at).sort());
	assert.deepEqual(
		[...hex.scanTree(root).keys()],
		['core/c.js', 'ui/a.css', 'ui/b.css']
			.map((file) => at(`${shared}/${file}`))
			.concat(at('os_one/d.lua'), at('os_two/g.css'))
			.sort()
	);
	const report = hex.formatCensus(hex.census(root));
	assert.equal(
		report,
		[
			`Hex colour census of ${hex.DRIVERS_REL} (7 source files; tests, old/ and vendor/ excluded)`,
			"  six-digit, comments included (the audit's measure): 11 literal(s) in 5 file(s), 9 distinct",
			`    os_one 4, os_two 3, ${shared}/core 2, ${shared}/ui 2`,
			"  3-, 6- and 8-digit, comments excluded (the gate's measure): 8 literal(s) in 5 file(s), 7 distinct",
			`    os_one 4, ${shared}/ui 2, ${shared}/core 1, os_two 1`,
			'  --accent declarations: 3, 2 value(s): #aabbcc, red'
		].join('\n')
	);
	assert.deepEqual(
		hex.census(root).accents.map(({ file, value }) => [file, value]),
		[
			[at(`${shared}/ui/a.css`), 'red'],
			[at(`${shared}/ui/b.css`), '#aabbcc'],
			[at(`${shared}/ui/b.css`), 'red']
		]
	);
});

/** A file another program removes while the tree is read is not source any more. */
function checkLeavingFile({ root, write, remove, git }) {
	const leaving = `${hex.DRIVERS_REL}/common/ui/leaving.css`;
	write(`${hex.DRIVERS_REL}/common/ui/stays.css`, 'a { b: #123456 }');
	git('add', '-A');
	const read = fs.readFileSync;
	for (const scan of [hex.scanTree, hex.census]) {
		const before = scan(root);
		write(leaving, 'a { b: #999999 }');
		git('add', '-A', '--', leaving);
		fs.readFileSync = (name, ...rest) => {
			if (name === path.join(root, leaving)) remove(leaving);
			return read(name, ...rest);
		};
		try {
			assert.deepEqual(scan(root), before);
		} finally {
			fs.readFileSync = read;
		}
		assert.ok(!fs.existsSync(path.join(root, leaving)), 'the file left during the scan');
		git('add', '-A', '--', leaving);
	}
}
withScratchRepository(checkLeavingFile);

// 13. The command line.
const command = (...args) =>
	spawnSync(process.execPath, [require.resolve('../lint/hex-colours.cjs'), ...args], {
		encoding: 'utf8'
	});
const censused = command('--census');
assert.equal(censused.status, 0, censused.stderr);
assert.equal(censused.stdout, `${hex.formatCensus(result)}\n`);
const refused = command();
assert.deepEqual(
	[refused.status, refused.stderr],
	[
		2,
		`usage: node ${require('../lib/repo-paths.cjs').rel('tools.lint', 'hex-colours.cjs')} --census\n`
	]
);

console.log(
	`[OK] hex colour scanner: ${result.gate.literals} literal(s) in ${result.gate.files} of ` +
		`${result.scannedFiles} source file(s).`
);
