// tools/test/test-gui-title-rules.cjs

/**
 * ==============================================================================
 * MODULE: Window Title Audit Rules
 * DESCRIPTION:
 * What the title audit reads in a source (strings, comments, assignments) and
 * what it refuses at each call, then the command on a planted checkout.
 *
 * ROOT CAUSE ENCODED:
 * A platform folder that yielded no source was audited as a platform without
 * any window: the gate reported no violation and stayed green.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { spawnSync } = require('node:child_process');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');

const { rel } = require('../lib/repo-paths.cjs');
const audit = require('../lint/audit-gui-titles.cjs');
const products = require('../lib/products.cjs');

// The brands the composers add, as the product manifest spells them.
const APP = products.name('app', 'display');
const LAB = products.name('lab', 'display');
const PLUS = products.manifest.products.app.former[0].file_stem;

const NAMES = [LAB];
const LOCALES = {
	en: { brand: 'Ergopti - Paths', plain: 'Paths' },
	fr: { brand: 'Chemins', plain: 'Chemins' }
};
const RAW = 'raw native title lacks a product prefix';
const DOUBLE = 'branded input to a prefix-adding wrapper';
const BYPASS = 'native dialog bypasses its shared-caption owner';
const CAPTIONED = 'captioned Gui bypasses the shared title factory';

/** What a source yields: each finding as one line, then the two counts. */
function verdict(source, { lua = false, relative = '', names = NAMES } = {}) {
	const { findings, checked, dynamic } = audit.auditSource(source, lua, LOCALES, relative, names);
	return [
		...findings.map(({ line, call, reason, values }) =>
			[line, call, reason, ...values.map((v) => (v.key ? `${v.locale}:${v.key}` : v.value))].join(
				'|'
			)
		),
		`${checked} checked, ${dynamic} dynamic`
	];
}
const clean = (checked, dynamic = 0) => [`${checked} checked, ${dynamic} dynamic`];
const one = (finding, dynamic = 0) => [finding, `1 checked, ${dynamic} dynamic`];
/** Holds a table of [source, verdict, options]. */
const hold = (table) => {
	for (const [source, expected, options] of table)
		assert.deepEqual(verdict(source, options), expected, source);
};

/** The tokens of a source, strings quoted, each with its line. */
function reading() {
	const read = (source, lua = false) =>
		audit
			.tokens(source, lua)
			.map(({ value, line, string }) => `${line}:${string ? `"${value}"` : value}`);
	assert.deepEqual(read('a := b . "c" ..d'), ['1:a', '1::=', '1:b', '1:.', '1:"c"', '1:..', '1:d']);
	assert.deepEqual(read('a ; "x"\nb /* "y"\n"z" */ c\n\'d\ne\' f_1'), [
		'1:a',
		'2:b',
		'3:c',
		'4:"d\ne"',
		'5:f_1'
	]);
	assert.deepEqual(read('"a`"b" "c\\d" x;'), ['1:"a"b"', '1:"c\\d"', '1:x']);
	assert.deepEqual(read('"a\\"b" \'c`d\' -- "x"\ny ; z', true), [
		'1:"a"b"',
		'1:"c`d"',
		'2:y',
		'2:;',
		'2:z'
	]);
	assert.deepEqual(read('[[a\nb]] [==[c]]d]==] --[[ e\nf ]] g', true), [
		'1:"a\nb"',
		'2:"c]]d"',
		'3:g'
	]);
	// Nothing closed: the rest of the file is inside.
	assert.deepEqual(read('a /* "b"'), ['1:a']);
	assert.deepEqual(read('a ; b'), ['1:a']);
	assert.deepEqual(read('a -- b', true), ['1:a']);
	assert.deepEqual(read('a --[[ b\nc', true), ['1:a']);
	assert.deepEqual(read('[[ab', true), ['1:"ab"']);
	assert.deepEqual(read('"ab'), ['1:"ab"']);
	assert.deepEqual(read('"a`'), ['1:"a`"']);
	// Outside Lua, brackets and dashes are what they are.
	assert.deepEqual(read('[[a]] -- b').length, 8);
	// An end found at once, or right after the opening.
	assert.deepEqual(read(';\nb'), ['2:b']);
	assert.deepEqual(read('[[x]]y /* z */w', true).slice(0, 2), ['1:"x"', '1:y']);
	assert.deepEqual(read('/* z */w'), ['1:w']);
	assert.deepEqual(read('"a`b'), ['1:"ab"']);
	const [text] = audit.tokens('"a`nb"', false);
	assert.deepEqual([text.value, text.raw], ['anb', 'a`nb']);
	assert.equal(audit.tokens('[[a`n]]', true)[0].raw, 'a`n');

	const args = (source) =>
		audit
			.argumentsAt(audit.tokens(source, false), 1)
			?.args.map((arg) => arg.map((token) => token.value).join(' '));
	assert.deepEqual(args('f(a, g(b, c), [d, e], {h, i}, ")", ",")'), [
		'a',
		'g ( b , c )',
		'[ d , e ]',
		'{ h , i }',
		')',
		','
	]);
	assert.equal(args('f(a, (b)'), undefined);
}

/** Which argument of each call is its caption, and what it may carry. */
function wrappers() {
	hold([
		['Gui_Create("Ergopti", "A", "Ergopti")', clean(1)],
		['Gui_Create("o", "Ergopti A")', one(`1|Gui_Create|${DOUBLE}|Ergopti A`)],
		[`Ui_MsgBox("Ergopti", "${APP} T")`, one(`1|Ui_MsgBox|${DOUBLE}|${APP} T`)],
		[`Ui_InputBox("Ergopti", "${PLUS}")`, one(`1|Ui_InputBox|${DOUBLE}|${PLUS}`)],
		[
			'Ui_FileSelect("Ergopti", "Ergopti", "Ergopti x")',
			one(`1|Ui_FileSelect|${DOUBLE}|Ergopti x`)
		],
		[
			'Ui_DirSelect("Ergopti", 2, "Ergopti", " Ergopti x")',
			one(`1|Ui_DirSelect|${DOUBLE}| Ergopti x`)
		],
		['WindowTitle("Ergopti x", "y")', one(`1|WindowTitle|${DOUBLE}|Ergopti x`)],
		['window_title("Ergopti x")', one(`1|window_title|${DOUBLE}|Ergopti x`)],
		['set_window_title("Ergopti", "Ergopti x")', one(`1|set_window_title|${DOUBLE}|Ergopti x`)],
		['set_title("Ergopti", "Ergopti x")', one(`1|set_title|${DOUBLE}|Ergopti x`)],
		['set_title("Paths")', one(`1|set_title|${RAW}|Paths`)],
		['set_title("Ergopti Paths")', clean(1)],
		['windowTitle("Paths")', one(`1|windowTitle|${RAW}|Paths`)],
		[`windowTitle("${APP} Paths")`, clean(1)],
		['windowTitle(t("brand"))', clean(1)],
		['windowTitle(t("plain"))', one(`1|windowTitle|${RAW}|en:plain|fr:plain`)],
		['Gui_Create("o", t("brand"))', one(`1|Gui_Create|${DOUBLE}|en:brand`)],
		['Gui_Create("o", t("plain"))', clean(1)],
		['Gui_Create("o", I18n.get("brand"))', one(`1|Gui_Create|${DOUBLE}|en:brand`)],
		[`Gui_Create("o", "${LAB}")`, clean(1)],
		[`Gui_Create("o", "${LAB}")`, one(`1|Gui_Create|${DOUBLE}|${LAB}`), { names: [] }],
		// A composed caption already carries the brand.
		['Gui_Create("o", WindowTitle("A"))', [`1|Gui_Create|${DOUBLE}|${PLUS}`, ...clean(2)]],
		['windowTitle(window_title("A"))', clean(2)],
		// Unresolved captions are counted, a missing one is not a call to check.
		['Gui_Create("o", Name())', clean(1, 1)],
		['Gui_Create("o", t("absent"))', clean(1, 1)],
		['Gui_Create("o")', clean(0)],
		['Gui_Create()', clean(0)],
		['Gui_Create("o", "Ergopti"', clean(0)],
		['Other("Ergopti")', clean(0)],
		['"Gui_Create"("Ergopti")', clean(0)],
		['Gui_Create . "(" "Ergopti")', clean(0)]
	]);
}

/** What is a call, and what defines the function it names. */
function definitions() {
	hold([
		// A call that opens a block is a call: only a definition is left alone.
		['if set_window_title(w, "Ergopti x") {\n}', one(`1|set_window_title|${DOUBLE}|Ergopti x`)],
		['static WindowTitle(label) {\n}', clean(0)],
		['WindowTitle(label) {', clean(1, 1)],
		['Ui_MsgBox(x, "Ergopti x") {\n}', clean(0), { lua: true }],
		// A definition is not a call.
		['Gui_Create(a, b) {\n}', clean(0)],
		['Gui_Create(o := "", title := "Ergopti")', clean(0)],
		['function window_title(label) "Ergopti" end', clean(0), { lua: true }],
		['function M.set_title("Ergopti") end', clean(0), { lua: true }],
		[
			'show_webview({ title = "Ergopti x" })',
			one(`1|show_webview|${DOUBLE}|Ergopti x`),
			{ lua: true }
		],
		[
			'show_webview({ a = { title = "Ergopti" }, b = f(title), "title", title = "Paths", c = "Ergopti" })',
			clean(1),
			{ lua: true }
		],
		[
			'show_webview({ title = pick("A", "Ergopti x"), c = "d" })',
			one(`1|show_webview|${DOUBLE}|Ergopti x`),
			{ lua: true }
		],
		['show_webview({ title = { "A" }, c = "Ergopti" })', clean(1), { lua: true }],
		['show_webview({ width = 1 })', clean(0), { lua: true }],
		...[
			'{ a = x[1], title = "Ergopti x" }',
			'{ "{", title = "Ergopti x" }',
			'{ title = pick({}, "Ergopti x"), c = 1 }',
			'{ title = t[1] .. "Ergopti x" }'
		].map((table) => [
			`show_webview(${table})`,
			one(`1|show_webview|${DOUBLE}|Ergopti x`),
			{ lua: true }
		]),
		['show_webview({ title = "Ergopti"', clean(0), { lua: true }]
	]);
}

/** A raw Gui shows a caption unless it says otherwise. */
function rawWindows() {
	hold([
		['Gui("-Caption +ToolWindow")', clean(0)],
		['Gui("+AlwaysOnTop -caption")', clean(0)],
		['Gui("+AlwaysOnTop -Captioned", "Ergopti")', one(`1|Gui|${CAPTIONED}`)],
		['Gui("x-Caption", "Ergopti")', one(`1|Gui|${CAPTIONED}`)],
		['Gui()', one(`1|Gui|${CAPTIONED}`)],
		['Gui("", WindowTitle)', one(`1|Gui|${CAPTIONED}`)],
		['Gui("", "WindowTitle(")', one(`1|Gui|${CAPTIONED}`)],
		['Gui("", WindowTitle("A"))', clean(2)],
		['Gui("", "a" . WindowTitle("A"))', clean(2)]
	]);
}

/** A caption held in a local is followed to its assignment, nearby only. */
function assignments() {
	const flagged = (line) => one(`${line}|Gui_Create|${DOUBLE}|Ergopti x`);
	const lost = clean(1, 1);
	const gap = (lines) => `T := "Ergopti x"${'\n'.repeat(lines)}Gui_Create(o, T)`;
	hold(
		[
			[gap(1), flagged(2)],
			['T = "Ergopti x"\nGui_Create(o, T)', flagged(2)],
			['T == "Ergopti x"\nGui_Create(o, T)', lost],
			[gap(8), flagged(9)],
			[gap(9), lost],
			['U := "Ergopti x"\nT := U\nGui_Create(o, T)', flagged(3)],
			['T := "Ergopti x"\nT := "Paths"\nGui_Create(o, T)', clean(1)],
			['T := pick("Ergopti x")\nGui_Create(o, T)', flagged(2)],
			['T := "A"\n"Ergopti x"\nGui_Create(o, T)', clean(1)],
			['T := T\nGui_Create(o, T)', lost],
			['T := U\nU := T\nGui_Create(o, U)', lost],
			['Gui_Create(o, T)\nT := "Ergopti x"', lost],
			['obj.T := "Ergopti x"\nGui_Create(o, T)', lost],
			['obj:T := "Ergopti x"\nGui_Create(o, T)', lost],
			['obj[T := "Ergopti x"\nGui_Create(o, T)', lost],

			['T := "Ergopti x"\nfunction f()\nGui_Create(o, T)', lost],
			['T := "Ergopti x"\n{\nGui_Create(o, T)', lost],
			['T := "Ergopti x"\n}\nGui_Create(o, T)', lost],
			['T := "{"\nU := "Ergopti x"\nGui_Create(o, U)', flagged(3)],
			// Inside an expression: a bare name is followed, a member, a call or a table is not.
			['T := "Ergopti x"\nGui_Create(o, "" T)', flagged(2)],
			['T := "Ergopti x"\nGui_Create(o, "" . a.T)', clean(1)],
			['T := "Ergopti x"\nGui_Create(o, "" . a:T)', clean(1)],
			['T := "Ergopti x"\nGui_Create(o, "" T())', clean(1)],
			['T := "Ergopti x"\nGui_Create(o, "" T[1])', clean(1)],
			['T := "Ergopti x"\nGui_Create(o, "" T.a)', clean(1)],
			['Gui_Create(o, row["Ergopti"])', lost],
			['Gui_Create(o, t(K))', lost],
			['K := "brand"\nGui_Create(o, t(K))', one(`2|Gui_Create|${DOUBLE}|en:brand`)],
			['T := t("brand"\nGui_Create(o, T)', clean(1)],
			['Gui_Create(o, "Ergopti x" . t("plain"', one('1|Gui_Create|x'), { skip: true }]
		].filter(([, , options]) => !options?.skip)
	);
}

/** The caption a WebView host reads from its options. */
function hostTitles() {
	const at = (line, call, value) => `${line}|${call}|${DOUBLE}|${value}`;
	hold([
		['Opts["Title"] := "Ergopti x"', one(at(1, '["Title"]', 'Ergopti x'))],
		['T := "Ergopti x"\nOpts["Title"] := T', one(at(2, '["Title"]', 'Ergopti x'))],
		['Opts["Title"] := "Paths"', clean(1)],
		['Opts["Title"] := Name()', clean(1, 1)],
		['Opts["Title"] :=', clean(1, 1)],
		['Opts["Title"] := "Paths"\n"Ergopti"', clean(1)],
		['Opts["Other"] := "Ergopti"', clean(0)],
		['Opts("Title") := "Ergopti"', clean(0)],
		['"[" "Title"] := "Ergopti"', clean(0)],
		['Opts[Title] := "Ergopti"', clean(0)],
		['Opts["Title") := "Ergopti"', clean(0)],
		['Opts["Title"] . "Ergopti"', clean(0)],
		['Opts["Title"] ":=" "Ergopti"', clean(0)],
		['Opts["Title"] := "Ergopti"', clean(0), { lua: true }],
		['o := Map("a", 1, "Title", "Ergopti x")', one(at(1, 'Map("Title")', 'Ergopti x'))],
		['o := Map("Title")', clean(0)],
		['o := Map("Ergopti", "Title")', clean(0)],
		['o := Map(Title, "Ergopti")', clean(0)],
		['o := Map("x" . "Title", "Ergopti")', clean(0)],
		['o := Map("Title", "Ergopti x"', clean(0)],
		['o := Map("Title", "Ergopti")', clean(0), { lua: true }]
	]);
}

/** Native dialogs belong to the one delegate file, each in its own function. */
function nativeDialogs() {
	const owner = { relative: 'windows/core/ui/engine/native_dialogs.ahk' };
	const delegate = (name, body) => `${name}(Text, Title) {\n${body}\n}`;
	const refused = (line, call) => [`${line}|${call}|${BYPASS}`, ...clean(2, 1)];
	const lone = (line, call) => one(`${line}|${call}|${BYPASS}`);
	const title = 'WindowTitle(Title)';
	const good = [
		['Ui_MsgBox', `MsgBox(Text, ${title})`],
		['Ui_InputBox', `InputBox(Text, ${title})`],
		['Ui_FileSelect', `FileSelect(1, 2, ${title})`],
		['Ui_DirSelect', `_Ui_FolderSelect(1, 2, 3, ${title})`],
		['Ui_InputBox', `Caption := ${title}\nInputBox(Text, Caption)`],
		['Ui_InputBox', `Caption := ${title}, Other := 1\nInputBox(Text, Caption)`]
	];
	for (const [name, body] of good)
		assert.deepEqual(verdict(delegate(name, body), owner), clean(2, 1), body);
	const inner = `Outer() {\n${delegate('Ui_MsgBox', `MsgBox(Text, ${title})`)}\n}`;
	assert.deepEqual(verdict(inner, owner), clean(2, 1), 'the innermost function owns the call');

	// A block inside the delegate is not another function.
	for (const keyword of ['if', 'while', 'for', 'switch', 'catch', 'If']) {
		const body = `${keyword} (x)\n{\n}\n${keyword} (x) {\nMsgBox(Text, ${title})\n}`;
		assert.deepEqual(verdict(delegate('Ui_MsgBox', body), owner), clean(2, 1), keyword);
	}
	// Nor is a quoted name or a parenthesis followed by a brace.
	for (const opening of ['"Other"(x) {', '% (x) {', 'y := Other(x) {']) {
		const body = `${opening}\nMsgBox(Text, ${title})\n}`;
		assert.deepEqual(verdict(delegate('Ui_MsgBox', body), owner), clean(2, 1), opening);
	}
	const nested = `Ui_MsgBox(Text, Title) {\n{ \n} "}"\nMsgBox(Text, ${title})\n}`;
	assert.deepEqual(verdict(nested, owner), clean(2, 1));

	hold([
		['MsgBox("a", Caption)', lone(1, 'MsgBox')],
		['Ui_MsgBox(a, b) {', clean(1, 1)],
		['MsgBox("a", "b")', lone(1, 'MsgBox')],
		['InputBox("a")', lone(1, 'InputBox')],
		['x := FileSelect()', lone(1, 'FileSelect')],
		['DirSelect()', lone(1, 'DirSelect')],
		['_Ui_FolderSelect()', lone(1, '_Ui_FolderSelect')],
		['MsgBox(a := 1)', lone(1, 'MsgBox')],
		['MsgBox("a") {\n}', clean(0)],
		['Ui_MsgBox(a, b) {\n}', clean(0)],
		['MsgBox("a", "b")', clean(0), { lua: true }]
	]);
	for (const [source, expected] of [
		[delegate('Ui_MsgBox', `MsgBox(Text, Title)`), lone(2, 'MsgBox')],
		[delegate('Other', `MsgBox(Text, ${title})`), refused(2, 'MsgBox')],
		[delegate('Ui_DirSelect', `DirSelect(1, ${title})`), refused(2, 'DirSelect')],
		[`MsgBox(Text, ${title})`, refused(1, 'MsgBox')],
		[delegate('Ui_MsgBox', `MsgBox(Text)`), lone(2, 'MsgBox')],
		[delegate('Ui_MsgBox', `MsgBox(Text, WindowTitle(Other))`), refused(2, 'MsgBox')],
		[delegate('Ui_MsgBox', `MsgBox(Text, ${title} . "x")`), refused(2, 'MsgBox')],
		[delegate('Ui_MsgBox', `MsgBox(Text, Other(Title))`), lone(2, 'MsgBox')],
		[delegate('Ui_MsgBox', `MsgBox(Text, WindowTitle["Title"])`), lone(2, 'MsgBox')],
		[delegate('Ui_MsgBox', `MsgBox(Text, "WindowTitle" (Title))`), lone(2, 'MsgBox')],
		[delegate('Ui_InputBox', `InputBox(Text, Caption)`), lone(2, 'InputBox')],
		[delegate('Ui_InputBox', `InputBox(Text, "Caption")`), lone(2, 'InputBox')]
	])
		assert.deepEqual(verdict(source, owner), expected, source);
	for (const assigned of [
		`Caption := ${title}\nCaption := "x"`,
		`Caption := ${title} . "x"`,
		`Caption := ${title}\nCaption .= "x"`,
		`Caption := ${title}\nCaption += 1`,
		`Caption := Title`
	]) {
		const source = delegate('Ui_InputBox', `${assigned}\nInputBox(Text, Caption)`);
		assert.equal(verdict(source, owner).at(0).endsWith(`InputBox|${BYPASS}`), true, assigned);
	}
	assert.deepEqual(
		verdict(delegate('Ui_MsgBox', `MsgBox(Text, ${title})`), {}),
		refused(2, 'MsgBox')
	);
}

/** The command on a planted checkout. */
function command() {
	const root = fs.mkdtempSync(path.join(os.tmpdir(), 'gui-titles-'));
	const plant = (file, text) => {
		fs.mkdirSync(path.dirname(path.join(root, file)), { recursive: true });
		fs.writeFileSync(path.join(root, file), text);
	};
	const manifest = `${rel('ergoptia.shared')}/ui/apps.manifest.json`;
	const named = (names) =>
		plant(manifest, JSON.stringify({ window_title: { product_names: names } }));
	const run = () => {
		const lines = [];
		const { log, error } = console;
		console.log = console.error = (line) => lines.push(line);
		try {
			return { status: audit.main(root), lines };
		} finally {
			Object.assign(console, { log, error });
		}
	};
	const summary = (checked, dynamic, violations) =>
		`GUI title audit: ${checked} call sites across Windows/macOS/Linux; ${dynamic} dynamic inputs ` +
		`unresolved; 2 locales; ${violations} violations; 0 non-blocking raw-title review items.`;
	const windows = `${rel('ergoptia.windows')}/a.ahk`;
	const macos = `${rel('ergoptia.macos')}/deep/b.lua`;
	const linux = `${rel('ergoptia.linux')}/c.lua`;
	try {
		named(NAMES);
		const locales = rel('i18n', 'data/locales');
		plant(`${locales}/en.json`, JSON.stringify({ brand: '{@app} - Paths' }));
		plant(`${locales}/fr.json`, JSON.stringify({ brand: 'Chemins' }));
		plant(`${locales}/notes.txt`, 'not a catalogue');
		plant(windows, 'Gui_Create(o, "Paths")\n');
		plant(macos, 'set_title(Name())\n');
		plant(linux, 'window_title("Paths")\n');
		for (const folder of ['tests', 'vendor', '_generated', 'node_modules', '.git'])
			plant(`${rel('ergoptia.windows')}/${folder}/skipped.ahk`, 'Gui_Create(o, "Ergopti")');
		plant(`${rel('ergoptia.macos')}/skipped.txt`, 'window_title("Ergopti")');
		assert.deepEqual(run(), { status: 0, lines: [summary(3, 1, 0)] });

		// Only each driver's own language is read, below its own folder.
		plant(`${rel('ergoptia.windows')}/notes.txt`, 'Gui_Create(o, "Ergopti")');
		plant(`${rel('ergoptia.shared')}/aside.ahk`, 'Gui_Create(o, "Ergopti")');
		plant(`${rel('ergoptia.shared')}/aside.lua`, 'window_title("Ergopti")');
		assert.deepEqual(run(), { status: 0, lines: [summary(3, 1, 0)] });
		plant(`${locales}/fr.json`, JSON.stringify({ brand: 'Ergopti - Chemins' }));
		plant(windows, 'Gui_Create(o, t("brand"))\n');
		assert.equal(run().lines[0], `${windows}:1: Gui_Create: ${DOUBLE} (en:brand, fr:brand).`);
		plant(`${locales}/fr.json`, JSON.stringify({ brand: 'Chemins' }));
		plant(windows, 'Gui_Create(o, t("brand"))\nGui_Create(o, "Ergopti x")\n');
		plant(linux, '\nwindow_title(flag and "Ergopti b" or "Ergopti b")\n');
		const { status, lines } = run();
		assert.equal(status, 1);
		assert.deepEqual(lines, [
			`${windows}:1: Gui_Create: ${DOUBLE} (en:brand).`,
			`${windows}:2: Gui_Create: ${DOUBLE} ("Ergopti x").`,
			`${linux}:2: window_title: ${DOUBLE} ("Ergopti b").`,
			summary(4, 1, 3)
		]);
		// The delegate file is known by its place below the driver folder.
		plant(
			`${rel('ergoptia.windows')}/core/ui/engine/native_dialogs.ahk`,
			'Ui_MsgBox(Text, Title) {\nMsgBox(Text, WindowTitle(Title))\n}\n'
		);
		assert.equal(run().lines.at(-1), summary(6, 2, 3));
		// From the command line, on the checkout it is given.
		const cli = require.resolve('../lint/audit-gui-titles.cjs');
		const given = spawnSync(process.execPath, [cli, root], { encoding: 'utf8' });
		assert.deepEqual([given.status, given.stdout], [1, `${summary(6, 2, 3)}\n`]);
		const loaded = spawnSync(process.execPath, ['-e', `require(${JSON.stringify(cli)})`], {
			encoding: 'utf8'
		});
		assert.deepEqual([loaded.status, loaded.stdout], [0, '']);

		refusals({ root, plant, named, run, manifest, macos });
	} finally {
		fs.rmSync(root, { recursive: true, force: true });
	}
}

/** The manifest it refuses, and a platform it no longer finds. */
function refusals({ root, plant, named, run, manifest, macos }) {
	for (const names of [undefined, 'Ergopti', [''], [1]]) {
		named(names);
		assert.throws(() => audit.productNames(root), {
			name: 'TypeError',
			message: /window_title\.product_names must list non-empty names\.$/
		});
	}
	plant(manifest, '{}');
	assert.throws(() => run(), /must list non-empty names/);
	named([]);
	assert.deepEqual(audit.productNames(root), []);
	assert.throws(() => audit.isBranded('Ergopti', undefined), {
		message: 'isBranded requires the policy product names.'
	});
	// A platform folder without a source has moved: nothing was audited.
	fs.rmSync(path.join(root, macos));
	assert.throws(() => run(), {
		message: `audit-gui-titles: no .lua source under ${rel('ergoptia.macos')}.`
	});
}

reading();
wrappers();
definitions();
rawWindows();
assignments();
hostTitles();
nativeDialogs();
command();
console.log('window title audit rules: ok');
