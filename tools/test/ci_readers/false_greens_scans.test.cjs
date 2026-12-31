// tools/test/ci_readers/false_greens_scans.test.cjs

/**
 * ==============================================================================
 * MODULE: Unfloored Scans And Skipped Corpora Tests
 * DESCRIPTION:
 * find-false-greens.cjs names a loop over matches whose test passes when nothing matches, and
 * a test that gives up without a word when its corpus is not there.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const test = require('node:test');
const { Finder, over } = require('./support/false_greens.cjs');

const lua = over(Finder.findUnflooredScans, '.lua');
const ahk = over(Finder.findUnflooredScans, '.ahk');
const LOOP = 'for word in text:gmatch("%a+") do';
const FOUND = [`2: ${LOOP}`];
/** A Lua case around a scan: lines before the loop, in it and after it. */
const inCase = (before, inside, after) => [
	'it("a", function()',
	...before,
	LOOP,
	...inside,
	'end',
	...after,
	'end)'
];
/** The scan of a case whose loop asserts, with these other lines in the file. */
const scan = (inside = [], after = [], outside = []) =>
	lua(...inCase([], ['assert_true(ok(word))', ...inside], after), ...outside);
const WHILE = 'while (At := RegExMatch(Text, "x", &Hit, At)) {';
const inFunction = (inside = [], after = [], outside = []) =>
	ahk('Scan() {', WHILE, 'Assert(Ok(Hit))', ...inside, '}', ...after, '}', ...outside);
const AHK_FOUND = [`2: ${WHILE}`];

test('a loop over matches that asserts only inside itself is named', () => {
	assert.deepEqual(scan(), FOUND);
	assert.deepEqual(inFunction(), AHK_FOUND);
	assert.deepEqual(
		lua(
			'it("a", function()',
			'for a in string.gmatch(text, "x") do',
			'assert_eq(a, 1)',
			'end',
			'end)'
		),
		['2: for a in string.gmatch(text, "x") do']
	);
	assert.deepEqual(
		lua('it("a", function()', 'for a in text : gfind(p) do', 'assert_eq(a, 1)', 'end', 'end)')
			.length,
		1
	);
	assert.deepEqual(
		ahk('Scan() {', 'Loop RegExMatch(T, "x") {', 'AssertEqual(1, A)', '}', '}').length,
		1
	);
	const [finding] = Finder.findUnflooredScans(
		'/a/test_a.lua',
		inCase(['  local x = 1'], ['  assert_eq(1, 1)'], []).join('\n'),
		'.lua'
	);
	assert.deepEqual(
		[finding.line, finding.detail],
		[3, 'scan loop never asserts it matched anything — a broken pattern passes']
	);
});

test('a loop that matches nothing against a moving text is no scan', () => {
	for (const loop of [
		'for c in ("123"):gmatch(".") do',
		"for c in ('a b') : gmatch('%a') do",
		'for c in text:gmatch(".") do',
		"for c in text:gmatch( '.' ) do",
		'for _, c in ipairs(list) do',
		'local n = text:gmatch(p)'
	])
		assert.deepEqual(lua('it("a", function()', loop, 'assert_eq(c, 1)', 'end', 'end)'), [], loop);
	assert.deepEqual(ahk('Scan() {', 'if RegExMatch(T, "x") {', 'Assert(A)', '}', '}'), []);
	// Between two cases there is none to pass.
	assert.deepEqual(lua(LOOP, 'assert_eq(1, 1)', 'end'), []);
	// After a loop over characters, the next one is still judged.
	assert.equal(
		lua(
			'it("a", function()',
			'for c in text:gmatch(".") do',
			'end',
			LOOP,
			'assert_eq(1, 1)',
			'end',
			'end)'
		).length,
		1
	);
	// Nothing is asserted, and nothing kept: another detector names a dead test.
	assert.deepEqual(lua(...inCase([], ['print(word)'], [])), []);
});

test('each case is judged alone, whatever its title, its comments and its loops hold', () => {
	const floored = [
		'it("does not do it then", function()',
		LOOP,
		'seen = seen + 1',
		'end',
		'-- if it does not end',
		'assert_true(seen > 0)',
		'end)'
	];
	const bare = ['it("scans", function()', LOOP, 'assert_eq(1, 1)', 'end', 'end)'];
	assert.deepEqual(lua(...floored, ...bare), [`${floored.length + 2}: ${LOOP}`]);
	assert.deepEqual(lua(...bare, ...floored), FOUND);
});

test('a count of the turns that is asserted is a floor', () => {
	const floor = ['assert_true(seen > 0)'];
	for (const count of ['seen = seen + 1', 'seen=seen+1', 'seen += 1'])
		assert.deepEqual(scan([count], floor), [], count);
	assert.deepEqual(scan(['seen = seen + 1'], ['assert_eq(', '"a long message"', ', seen, 3)']), []);
	for (const count of ['Seen += 1', 'Seen++', 'Seen  +=  1'])
		assert.deepEqual(inFunction([count], ['Assert(Seen > 0)']), [], count);
	assert.deepEqual(scan(['seen = seen + 1']), FOUND);
	assert.deepEqual(scan(['seen = seen + 1'], ['print(seen)']), FOUND);
	assert.deepEqual(scan(['seen = other + 1'], floor), FOUND);
	assert.deepEqual(scan(['seen = seen + 1'], ['assert_true(unseen > 0)']), FOUND);
	assert.deepEqual(scan(['seen = seen + 1'], [`assert_eq(1, 1)${' '.repeat(260)}seen`]), FOUND);
	assert.deepEqual(scan(['a = a + 1', 'seen = seen + 1'], floor), []);
});

test('what the loop keeps is a floor once its size is asserted, in the file', () => {
	const kept = [
		'table.insert(rows, word)',
		'rows.insert(word)',
		'rows[#rows + 1] = word',
		'rows[t[1]] = word'
	];
	for (const keep of kept)
		for (const floor of [
			'assert_true(#rows > 0)',
			'assert_true(#rows >= 2)',
			'assert_true(#rows ~= 0)',
			'assert_true(# rows == n)',
			'assert_eq(#rows, 3)',
			'assert_eq(3, #rows)',
			'assert_eq("a.b", #rows, "why")'
		])
			assert.deepEqual(scan([keep], [floor]), [], `${keep} ${floor}`);
	assert.deepEqual(scan([kept[0]], [], ['assert_eq(#rows, 3)']), []);
	assert.deepEqual(scan([kept[0]]), FOUND);
	for (const other of ['assert_eq(#other, 3)', 'print(#rows)', 'assert_true(ready)'])
		assert.deepEqual(scan([kept[0]], [other]), FOUND, other);
	assert.deepEqual(scan(['local same = rows[1] == word'], ['assert_eq(#rows, 3)']), FOUND);
	for (const keep of [
		'Rows.Push(Hit[1])',
		'Rows . Push (Hit)',
		'Rows[Names[1]] := true',
		'Rows[1] := Hit'
	])
		for (const floor of [
			'Assert(Rows.Length > 0)',
			'AssertEqual(Rows.Count, 2)',
			'AssertEqual(2, Rows.Length)',
			'Assert(Rows . Count != 0)'
		])
			assert.deepEqual(inFunction([keep], [floor]), [], `${keep} ${floor}`);
	assert.deepEqual(inFunction(['Rows.Push(Hit)']), AHK_FOUND);
	// One of several is enough.
	assert.deepEqual(scan([kept[0], 'table.insert(other, word)'], ['assert_eq(#other, 3)']), []);
});

test('a flag the loop raises is a floor once it is asserted', () => {
	for (const raise of ['flagged = true', 'if bad(word) then flagged = true end', 'flagged = false'])
		for (const floor of ['assert_true(flagged)', 'assert_true(flagged, "why")'])
			assert.deepEqual(scan([raise], [floor]), [], raise);
	assert.deepEqual(inFunction(['if (X) { Flagged := true }'], ['Assert(Flagged)']), []);
	assert.deepEqual(scan(['flagged = true']), FOUND);
	assert.deepEqual(scan(['flagged = true and word'], ['assert_true(flagged)']), FOUND);
	assert.deepEqual(scan(['flagged = compute()'], ['assert_true(flagged)']), FOUND);
	assert.deepEqual(inFunction(['Last := Hit.Pos'], ['Assert(Last > 0)']), []);
	assert.deepEqual(inFunction(['Last := Hit.Pos'], ['Assert(Last >= 1)']), []);
	assert.deepEqual(inFunction(['Last := Hit.Len'], ['Assert(Last > 0)']), AHK_FOUND);
	assert.deepEqual(inFunction(['Last := Hit.Pos'], ['Assert(Last > First)']), AHK_FOUND);
});

test('any list of the same case asserted as not empty is a floor', () => {
	for (const floor of ['assert_true(#files > 0)', 'assert_true(ok and # files ~= 0)'])
		assert.deepEqual(scan([], [floor]), [], floor);
	assert.deepEqual(inFunction([], ['Assert(Files.Length > 0)']), []);
	assert.deepEqual(inFunction([], ['Assert(Files . Count != 0)']), []);
	assert.deepEqual(scan([], ['assert_true(#files >= 0)']), []);
	assert.deepEqual(scan([], ['assert_true(#files > 3)']), FOUND);
	assert.deepEqual(scan([], [], ['assert_true(#files > 0)']), FOUND);
});

test('a helper that only gathers is floored by its caller', () => {
	const helper = (keep, ...caller) =>
		ahk('Gather() {', WHILE, keep, '}', 'return Rows', '}', ...caller);
	const keep = 'Rows.Push(Hit)';
	for (const floor of [
		'Assert(Found.Length > 0)',
		'Assert(Found.Count == N)',
		'Assert(Checked >= 11)',
		'Assert(Checked > 1)'
	])
		assert.deepEqual(helper(keep, floor), [], floor);
	assert.deepEqual(helper(keep), AHK_FOUND);
	assert.deepEqual(helper(keep, 'Assert(Found)'), AHK_FOUND);
	assert.deepEqual(helper('Say(Hit)', 'Assert(Other)'), []);
	// One that asserts by itself too, when it returns its count.
	const counting = (back, ...caller) =>
		ahk('Scan() {', WHILE, 'Assert(Ok(Hit))', 'Seen += 1', '}', back, '}', ...caller);
	for (const back of ['return Seen', 'return { a: 1, seen: Seen }']) {
		assert.deepEqual(counting(back, 'Assert(Lines >= 5)'), [], back);
		assert.deepEqual(counting(back), AHK_FOUND, back);
	}
	assert.deepEqual(counting('return Other', 'Assert(Lines >= 5)'), AHK_FOUND);
	// A helper that asserts by itself owes its own floor.
	assert.deepEqual(inFunction(['Rows.Push(Hit)'], [], ['Assert(Checked >= 11)']), AHK_FOUND);
	assert.deepEqual(inFunction([], [], ['Assert(Checked >= 11)']), AHK_FOUND);
});

test('a text found by its declaration, and asserted as found, is a floor', () => {
	const read = (reader, floor) => scan([], [floor], [`local text = helpers.${reader}("x")`]);
	for (const reader of ['read_driver_source', 'read_file'])
		for (const floor of [
			'assert_true(text ~= nil)',
			'assert_true(',
			'assert_true(a and text  !=  nil)'
		])
			assert.deepEqual(
				read(reader, floor === 'assert_true(' ? 'assert_true(\ntext ~= nil)' : floor),
				[],
				floor
			);
	assert.deepEqual(read('read_bytes', 'assert_true(text ~= nil)'), FOUND);
	assert.deepEqual(read('read_file', 'assert_true(other ~= nil)'), FOUND);
	assert.deepEqual(read('read_file', 'assert_true(text)'), FOUND);
	assert.deepEqual(read('read_file', `assert_eq(1, 1)${' '.repeat(140)}text ~= nil`), FOUND);
	assert.deepEqual(inFunction([], [], ['read_file("x")', 'Assert(Text != nil)']), AHK_FOUND);
});

const skipsLua = over(Finder.findCorpusSkips, '.lua');
const skipsAhk = over(Finder.findCorpusSkips, '.ahk');

test('a test that gives up without its corpus is named', () => {
	for (const loader of ['load_corpus()', 'helpers.read_fixture("a")', 'Vectors("a")'])
		for (const guard of [
			'if not data then return end',
			'if data == nil then return end',
			'if not data then'
		])
			assert.deepEqual(
				skipsLua(`local data = ${loader}`, guard, '  return', 'end'),
				[`2: ${guard}`],
				`${loader} ${guard}`
			);
	for (const guard of [
		'if Data = "" {',
		'if (Data == "") {',
		'if !Data {',
		'if (!Data) {',
		'if !Data',
		'if Data {'
	])
		assert.deepEqual(
			skipsAhk('	Data := _Corpus_Parse()', guard, 'return', '}'),
			[`2: ${guard}`],
			guard
		);
	assert.deepEqual(
		skipsAhk(
			'Data := A.FixtureOf("x")',
			'; said',
			'',
			'Other()',
			'if !Data {',
			'; why',
			'',
			'return',
			'}'
		),
		['5: if !Data {']
	);
	const [finding] = Finder.findCorpusSkips(
		'/a/b.lua',
		'local d = corpus()\nif not d then return end',
		'.lua'
	);
	assert.equal(
		finding.detail,
		'"d" came from a corpus loader — skipping makes a missing contract pass'
	);
});

test('a guard that fails, comes late or is about something else is honest', () => {
	const after = (...lines) => skipsLua('local data = load_corpus()', ...lines);
	for (const said of [
		'error("no corpus")',
		'assert(data)',
		'helpers.assert_true(data)',
		'throw(1)',
		'Test ("a")'
	])
		assert.deepEqual(after('if not data then', said, 'return', 'end'), [], said);
	assert.deepEqual(after('if not data then', 'x()', 'end'), []);
	assert.deepEqual(after('if not other then return end'), []);
	assert.deepEqual(after('-- if not data then return end'), []);
	assert.deepEqual(after('a()', 'b()', 'c()', 'd()', 'if not data then return end'), []);
	assert.deepEqual(after('a()', 'b()', 'c()', 'if not data then return end'), [
		'5: if not data then return end'
	]);
	// The first guard decides.
	assert.deepEqual(
		after('if not data then error("a") end', '', '', 'if not data then return end'),
		[]
	);
	assert.deepEqual(skipsLua('-- local data = load_corpus()', 'if not data then return end'), []);
	assert.deepEqual(skipsLua('local data = load_all()', 'if not data then return end'), []);
	assert.deepEqual(skipsAhk('Data := Parse()', 'if !Data {', 'return', '}'), []);
	assert.deepEqual(skipsAhk('Data := Corpus()', 'if Data = "x" {', 'return', '}'), []);
	assert.deepEqual(
		skipsAhk('Data := Corpus()', 'if !Data {', 'throw Error("a")', '}', 'return'),
		[]
	);
	assert.deepEqual(skipsLua('local data = load_corpus()'), []);
});

test('what a guard does is read in its own block, however long, and not after it', () => {
	const lua = (...lines) => skipsLua('local data = load_corpus()', ...lines);
	const ahk = (...lines) => skipsAhk('Data := Corpus()', ...lines);
	assert.deepEqual(lua('if not data then return end', 'assert_eq(data.a, 1)'), [
		'2: if not data then return end'
	]);
	assert.deepEqual(lua('if not data then', 'a()', 'b()', 'c()', 'return', 'end'), [
		'2: if not data then'
	]);
	assert.deepEqual(lua('if not data then', '-- error("a")', 'return "assert(x)"', 'end').length, 1);
	assert.deepEqual(lua('if not data then x() end', 'return'), []);
	assert.deepEqual(lua('', '', 'if x then y() end', 'if not data then return end'), [
		'5: if not data then return end'
	]);
	for (const guard of [
		['if !Data {', 'return', '}'],
		['if !Data {', 'A()', 'B()', 'C()', 'return', '}'],
		['if !Data { return }'],
		['if !Data', '{', '	return', '}'],
		['if !Data', '', '; why', '	return'],
		['if !Data {', '; Assert(X)', 'return "Assert(X)"', '}']
	])
		assert.deepEqual(ahk(...guard, 'Assert(Data)'), [`2: ${guard[0]}`], guard.join('|'));
	for (const guard of [
		['if !Data {', 'X()', '}', 'return'],
		['if !Data', '	X()', 'return'],
		['if !Data', '	X := {a: 1}', 'return'],
		['if !Data', '	for A in B {', '		C(A)', '	}', 'return'],
		['if !Data {', 'X := 1', 'Assert(X)', 'return', '}'],
		['if !Data']
	])
		assert.deepEqual(ahk(...guard), [], guard.join('|'));
});
