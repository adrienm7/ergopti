// tools/test/mutation/tools/mutation-verdicts/shell-mutants.test.js

/**
 * ==============================================================================
 * MODULE: Shell Mutation Operators
 * DESCRIPTION:
 * Which characters of a script are code, and each operator with what it leaves
 * alone: comments, strings and here-documents.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import test from 'node:test';

import shellMutants from '../../../../mutation/shell-mutants.cjs';

const { listShellMutants, marks } = shellMutants;

const show = (mutant) => `${mutant.original} -> ${mutant.replacement}`;
const only = (source, operator) =>
	listShellMutants(source)
		.filter((mutant) => mutant.operator === operator)
		.map(show);
const marked = (source) => marks(source).join('');

test('code, quotes and comments are told apart', () => {
	assert.equal(marked('a b'), 'ccc');
	assert.equal(marked("a 'b' c"), 'ccooocc');
	assert.equal(marked('a "b" c'), 'ccdddcc');
	assert.equal(marked('a # b\nc'), 'ccooocc');
	assert.equal(marked('a#b'), 'ccc');
	assert.equal(marked('# all'), 'ooooo');
	assert.equal(marked('a;#b'), 'ccoo');
	assert.equal(marked('a&#'), 'cco');
	assert.equal(marked('a|#'), 'cco');
	assert.equal(marked('a(#'), 'cco');
	assert.equal(marked("'open"), 'ooooo');
});

test('an escaped character is what surrounds it, and a $( ) is code again', () => {
	assert.equal(marked('a\\"b'), 'cccc');
	assert.equal(marked('"a\\"b" c'), 'ddddddcc');
	assert.equal(marked('"$(a)" b'), 'dccccdcc');
	assert.equal(marked('"$( (a) )" "'), 'dccccccccdcd');
	assert.equal(marked('"$(a "b")"'), 'dccccdddcd');
});

test('a here-document holds no code until its own delimiter', () => {
	for (const [opening, closing] of [
		['cat <<EOF', 'EOF'],
		['cat <<"EOF"', 'EOF'],
		["cat <<'EOF'", 'EOF'],
		['cat <<\\EOF', 'EOF'],
		['cat <<-EOF', '\t\tEOF'],
		['cat << EOF', 'EOF']
	]) {
		const source = `${opening}\n[ -f x ] && a\nEOFX\n${closing}\nb && c\n`;
		assert.deepEqual(only(source, 'logic'), ['&& -> ||'], opening);
		assert.equal(listShellMutants(source).find((m) => m.operator === 'logic').line, 5, opening);
	}
});

test('two here-documents of one line are skipped in turn', () => {
	const source = 'cat <<A <<B\n&&\nA\n&&\nB\nx || y\n';
	assert.deepEqual(only(source, 'logic'), ['|| -> &&']);
});

test('a here-document never closed hides the rest, a here-string opens none', () => {
	assert.deepEqual(only('cat <<EOF\na && b\n', 'logic'), []);
	assert.deepEqual(only('cat <<<EOF\na && b\n', 'logic'), ['&& -> ||']);
	assert.deepEqual(only('cat <<-EOF\n  EOF\na && b\nEOF\n', 'logic'), []);
});

test('a condition is negated, or its negation removed', () => {
	assert.deepEqual(only('if a; then b; elif c; then d; fi\nwhile e; do f; done', 'negate'), [
		'if  -> if ! ',
		'elif  -> elif ! ',
		'while  -> while ! '
	]);
	assert.deepEqual(only('until ! a; do :; done', 'negate'), ['until !  -> until ']);
	assert.deepEqual(only('a; if b; then :; fi', 'negate'), ['if  -> if ! ']);
	assert.deepEqual(only('  if b; then :; fi', 'negate'), ['if  -> if ! ']);
	assert.deepEqual(only('then if b; else if c; do if d', 'negate').length, 3);
	assert.deepEqual(only('echo if b\n# if c\necho "if d"', 'negate'), []);
});

test('each comparison in a test becomes its opposite', () => {
	const pairs = [
		['=', '!='],
		['==', '!='],
		['!=', '='],
		['-eq', '-ne'],
		['-ne', '-eq'],
		['-lt', '-le'],
		['-le', '-lt'],
		['-gt', '-ge'],
		['-ge', '-gt']
	];
	for (const [sign, opposite] of pairs)
		assert.deepEqual(only(`[ a ${sign} b ]`, 'comparison'), [`${sign} -> ${opposite}`], sign);
	assert.deepEqual(only('[ -z a ]', 'comparison'), ['-z -> -n']);
	assert.deepEqual(only('[[ -n a ]]', 'comparison'), ['-n -> -z']);
	assert.deepEqual(only('test a = b', 'comparison'), ['= -> !=']);
	assert.deepEqual(only('if ![ a = b ]; then :; fi', 'comparison'), ['= -> !=']);
});

test('a sign outside a test, or on another line than it, is no comparison', () => {
	for (const source of ['a = b', 'mytest a = b', '[ a ]\nx = y', 'echo "[ a = b ]"', '[a=b]'])
		assert.deepEqual(only(source, 'comparison'), [], source);
});

test('a file test is answered both ways', () => {
	for (const flag of ['-e', '-f', '-d', '-x', '-r', '-w', '-s', '-L'])
		assert.deepEqual(
			only(`[ ${flag} a ]`, 'file test'),
			[`[ ${flag} a ] -> true`, `[ ${flag} a ] -> false`],
			flag
		);
	assert.deepEqual(only('if [[ ! -f a ]]; then :; fi', 'file test'), [
		'[[ ! -f a ]] -> true',
		'[[ ! -f a ]] -> false'
	]);
	assert.deepEqual(only('a && [ -d b ]', 'file test').length, 2);
	assert.deepEqual(only('![ -d b ]', 'file test').length, 2);
	assert.deepEqual(only('[ -n a ]', 'file test'), []);
	assert.deepEqual(only('echo "[ -f a ]"', 'file test'), []);
});

test('and and or swap, but not inside a string or a comment', () => {
	assert.deepEqual(only('a && b || c', 'logic'), ['&& -> ||', '|| -> &&']);
	assert.deepEqual(only('echo "a && b" # c || d', 'logic'), []);
});

test('a guard that ignores a failure is removed', () => {
	const guards = ['|| true', '|| :', '|| return', '|| return 1', '|| exit', '|| exit 2'];
	for (const guard of [...guards, '|| continue', '|| break'])
		assert.deepEqual(only(`a ${guard}`, 'guard'), [` ${guard} -> `], guard);
	assert.deepEqual(only('{ a || true; }', 'guard'), [' || true -> ']);
	assert.deepEqual(only('(a || true)', 'guard'), [' || true -> ']);
	assert.deepEqual(only('a || truest', 'guard'), []);
	assert.deepEqual(only('a || b', 'guard'), []);
});

test('an exit status flips between success and failure', () => {
	assert.deepEqual(only('exit 0; return 1; exit 2', 'status'), [
		'exit 0 -> exit 1',
		'return 1 -> return 0',
		'exit 2 -> exit 0'
	]);
	assert.deepEqual(only('{ return 0; }', 'status'), ['return 0 -> return 1']);
	assert.deepEqual(only('echo return 0x\nmyexit 1', 'status'), []);
});

test('a jump turns into the other one', () => {
	assert.deepEqual(only('break; continue', 'jump'), ['break -> continue', 'continue -> break']);
	assert.deepEqual(only('nobreak; breaks', 'jump'), []);
});

test('a default value is emptied, in code and inside a string', () => {
	assert.deepEqual(only('x=${A:-b} y=${1:=c} z=${D-e} w=${F=g} "${H:-i}"', 'default'), [
		'b -> ',
		'c -> ',
		'e -> ',
		'g -> ',
		'i -> '
	]);
	assert.deepEqual(only("'${A:-b}' # ${C:-d}", 'default'), []);
	assert.deepEqual(only('${A:+b} ${A#c} ${A:-}', 'default'), []);
});

test('each strict option is relaxed alone', () => {
	const relaxed = (line) =>
		listShellMutants(line)
			.filter((mutant) => mutant.operator === 'strictness')
			.map((mutant) => mutant.replacement);
	assert.deepEqual(relaxed('set -e'), ['--']);
	assert.deepEqual(relaxed('set -u'), ['--']);
	assert.deepEqual(relaxed('set -eu'), ['-u', '-e']);
	assert.deepEqual(relaxed('set -euo pipefail'), ['-uo pipefail', '-eo pipefail', '-eu']);
	assert.deepEqual(relaxed('set -eo pipefail'), ['-o pipefail', '-e']);
	assert.deepEqual(relaxed('set -o pipefail'), []);
	assert.deepEqual(relaxed('  set -e; a'), ['--']);
	assert.deepEqual(relaxed('echo set -e'), []);
});

test('the pattern of a case is replaced, the catch-all is not', () => {
	const source = 'case $x in\n\ta) : ;;\n\t"b c" | d) : ;;\n\t*) : ;;\nesac\ne) f\n';
	assert.deepEqual(only(source, 'pattern'), ['a -> __never__', '"b c" | d -> __never__']);
});

test('nested cases are counted, and no pattern stands after their end', () => {
	const source = 'case a in\nx)\ncase b in\ny) ;;\nesac\nz) ;;\nesac\nw) ;;\n';
	assert.deepEqual(only(source, 'pattern'), ['x -> __never__', 'y -> __never__', 'z -> __never__']);
});

test('a one-line command is replaced by nothing to do', () => {
	const gone = (source) => only(source, 'statement');
	assert.deepEqual(gone('  run a\n'), ['run a -> :']);
	for (const command of ['./a', '"$a"', '$a b', '[ -f a ]', '.a', '/bin/a', '~/a', '! a', '_a'])
		assert.deepEqual(gone(command), [`${command} -> :`], command);
});

test('a line that opens or closes a construction is no command', () => {
	for (const line of [
		'',
		'if a',
		'fi',
		'done',
		'export A=1',
		'local x=1',
		': ignored',
		'a &&',
		'a ||',
		'a |',
		'a {',
		'(',
		'x then',
		'x do',
		'x else',
		'a ;;',
		'a \\',
		'f () {',
		'g()',
		'x) a',
		'cat <<EOF',
		'a; fi',
		'a; done',
		'a; esac',
		'a; }'
	])
		assert.deepEqual(only(line, 'statement'), [], JSON.stringify(line));
});

test('the line after a backslash continues it, and a quoted line is no command', () => {
	assert.deepEqual(only('a \\\nb\n', 'statement'), []);
	const inside = only('echo "\nrm -rf b\n"\n', 'statement');
	assert.deepEqual(
		inside.filter((mutant) => mutant.includes('rm')),
		[]
	);
});

test('a mutant says its lines, its span and its range, in source order', () => {
	const source = 'a\nif b; then\n\tc || d\nfi\n';
	const found = listShellMutants(source);
	assert.deepEqual(
		found.map((m) => [m.operator, m.line, m.endLine, m.span]),
		[
			['statement', 1, 1, [1, 1]],
			['negate', 2, 2, [2, 2]],
			['statement', 3, 3, [3, 3]],
			['logic', 3, 3, [3, 3]]
		]
	);
	for (const mutant of found) assert.equal(source.slice(mutant.start, mutant.end), mutant.original);
});

test('two mutants that start together are ordered by their end, not by the operator', () => {
	// The bracket is listed before the case pattern it overlaps, yet the
	// pattern ends first: only the tie-break on the end puts it first.
	const source = 'case $x in\n[ -f a) ] ;;\nesac\n';
	assert.deepEqual(
		listShellMutants(source).map((m) => [m.operator, m.start, m.end]),
		[
			['pattern', 11, 17],
			['file test', 11, 20],
			['file test', 11, 20]
		]
	);
});

test('nested brackets inside $( ) close one at a time', () => {
	assert.deepEqual(only('x="$( ( (a) ) ; b && c)"', 'logic'), ['&& -> ||']);
});

test('an empty quote or comment ends where it stands', () => {
	assert.deepEqual(only("a '' && b 'c'", 'logic'), ['&& -> ||']);
	assert.deepEqual(only('#\na && b\n', 'logic'), ['&& -> ||']);
});

test('a bracket or a variable inside a string opens no code', () => {
	assert.deepEqual(only('echo "x (a && b)"', 'logic'), []);
	assert.deepEqual(only('echo "$x && y"', 'logic'), []);
});

test('a here-document starts on the next line and ends with its delimiter', () => {
	assert.deepEqual(only('cat <<F\na && b\nF\n', 'logic'), []);
	assert.deepEqual(only('cat <<EOF\nEOF\na && b\n', 'logic'), ['&& -> ||']);
	assert.deepEqual(only('cat <<EOF\nEOF', 'statement'), []);
	assert.deepEqual(only('cat <<EOF\n\tEOF\na && b\nEOF\n', 'logic'), []);
	assert.deepEqual(only('cat <<EOF\nrm -r x\nEOF\n', 'statement'), []);
});

test('lines are counted from the first character, and a strictness names its range', () => {
	assert.equal(listShellMutants('\na && b').at(-1).line, 2);
	const [relaxed] = listShellMutants('set -e').filter((m) => m.operator === 'strictness');
	assert.deepEqual([relaxed.start, relaxed.end, relaxed.original], [4, 6, '-e']);
});
