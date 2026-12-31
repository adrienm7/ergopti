// tools/test/test-launcher-test-helper-names.cjs

/**
 * ==============================================================================
 * MODULE: Launcher Test Helper Names Gate
 * DESCRIPTION:
 * No class of the launcher's Swift tests that is an NSObject on a Mac, which
 * every XCTestCase is, names a helper as an NSObject member it can be called
 * like.
 *
 * WHY THIS EXISTS:
 * A test case wrote `private func copy() throws -> Set<String>`. On Linux an
 * XCTestCase is no NSObject, so the file compiled and its tests ran there. On a
 * Mac `let before = try copy()` met NSObject.copy() too, the compiler called it
 * ambiguous, and no launcher test of that run was built.
 *
 * RULES:
 * 1. The refused names are the members of NSObject a call without an argument
 *    reaches in Swift. A helper that must be given an argument is told apart by
 *    the call, so it passes; one whose parameters all have a default does not.
 * 2. A use whose type is written would still compile, and is refused too: the
 *    next use of the same helper may have none.
 * ==============================================================================
 */

'use strict';

const fs = require('fs');
const path = require('path');
const repoPaths = require('#paths');

const TESTS = repoPaths.rel('ergoptia.macos', 'launcher', 'Tests');
const MIN_TEST_CASES = 100;

/** The classes that stand on NSObject, from which the files' own classes derive. */
const ROOT_CLASSES = ['NSObject', 'XCTestCase'];
const NSOBJECT_MEMBERS = new Set([
	'attributeKeys',
	'autoContentAccessingProxy',
	'classCode',
	'classForArchiver',
	'classForCoder',
	'classForKeyedArchiver',
	'className',
	'copy',
	'debugDescription',
	'description',
	'exposedBindings',
	'finalize',
	'hash',
	'isProxy',
	'mutableCopy',
	'objectSpecifier',
	'observationInfo',
	'scriptingProperties',
	'self',
	'superclass',
	'toManyRelationshipKeys',
	'toOneRelationshipKeys'
]);

/**
 * Where the comment or string that starts at an offset ends.
 * @param {string} text Swift source.
 * @param {number} start Offset of its first character.
 * @returns {number} The offset after it, or `start` when none starts there.
 */
function opaqueEnd(text, start) {
	if (text.startsWith('//', start)) {
		const end = text.indexOf('\n', start);
		return end < 0 ? text.length : end;
	}
	if (text.startsWith('/*', start)) {
		let depth = 1;
		let i = start + 2;
		for (; i < text.length && depth > 0; i++) {
			if (text.startsWith('/*', i)) depth += 1;
			else if (text.startsWith('*/', i)) depth -= 1;
			else continue;
			i += 1;
		}
		return i;
	}
	const opening = /#*"(?:"")?/y;
	opening.lastIndex = start;
	const found = opening.exec(text);
	if (!found) return start;
	const hashes = found[0].replace(/"/g, '');
	// `""` is an empty string, `"""` opens a text of several lines.
	const quote = found[0].slice(hashes.length);
	const closing = quote + hashes;
	const escape = `\\${hashes}`;
	for (let i = start + found[0].length; i < text.length; i++) {
		if (text.startsWith(closing, i)) return i + closing.length;
		if (!text.startsWith(escape, i)) continue;
		i += escape.length;
		if (text[i] === '(') i = groupEnd(text, i) - 1;
	}
	return text.length;
}

/**
 * Where the parentheses that open at an offset close, strings and comments apart.
 * @param {string} text Swift source.
 * @param {number} open Offset of "(".
 * @returns {number} The offset after the matching ")".
 */
function groupEnd(text, open) {
	let depth = 0;
	for (let i = open; i < text.length; ) {
		const end = opaqueEnd(text, i);
		if (end > i) {
			i = end;
			continue;
		}
		if (text[i] === '(') depth += 1;
		else if (text[i] === ')') depth -= 1;
		i += 1;
		if (depth === 0) return i;
	}
	return text.length;
}

/**
 * The source with each comment and string blanked, every offset and line kept.
 * @param {string} text Swift source.
 * @returns {string} Code alone.
 */
function codeOf(text) {
	let out = '';
	for (let i = 0; i < text.length; ) {
		const end = opaqueEnd(text, i);
		out += end > i ? text.slice(i, end).replace(/[^\n]/g, ' ') : text[i];
		i = Math.max(end, i + 1);
	}
	return out;
}

/**
 * Whether a call can leave every parameter out.
 * @param {string} parameters The text between the parentheses.
 * @returns {boolean} True without parameter, or when each has a default.
 */
function callableBare(parameters) {
	let depth = 0;
	const parts = [''];
	for (const character of parameters.replace(/->/g, '  ')) {
		if ('([{<'.includes(character)) depth += 1;
		else if (')]}>'.includes(character)) depth -= 1;
		if (character === ',' && depth === 0) parts.push('');
		else parts[parts.length - 1] += character;
	}
	return parts.every((part) => part.trim() === '' || /[^=!<>]=[^=]/.test(part));
}

/**
 * The types a source declares and the instance methods written directly in each.
 * @param {string} text Swift source.
 * @returns {{name: string, parents: string[], methods: {name: string, line: number}[]}[]}
 */
function typesOf(text) {
	const code = codeOf(text);
	const types = [];
	const open = [];
	let pending = null;
	const word =
		/[{}]|\b(class|extension|struct|enum|protocol|actor)\s+(?!func\b|var\b|let\b|subscript\b)([\w.]+)([^{}]*)(?=\{)|((?:\b(?:static|class)\s+)?)\bfunc\s+`?(\w+)`?\s*(?:<[^>(]*>)?\s*\(/g;
	for (const found of code.matchAll(word)) {
		if (found[0] === '{') {
			open.push(pending);
			pending = null;
		} else if (found[0] === '}') open.pop();
		else if (found[2]) {
			const clause = found[3].replace(/^\s*<[^>]*>/, '').split(/\bwhere\b/)[0];
			const parents = clause.includes(':') ? (clause.split(':')[1].match(/[\w.]+/g) ?? []) : [];
			pending = { name: found[2].split('.').at(-1), parents, methods: [] };
			types.push(pending);
		} else if (!found[4] && open.at(-1)) {
			const start = found.index + found[0].length;
			if (!callableBare(code.slice(start, groupEnd(code, start - 1) - 1))) continue;
			const line = code.slice(0, found.index).split('\n').length;
			open.at(-1).methods.push({ name: found[5], line });
		}
	}
	return types;
}

/**
 * The helpers named as an NSObject member in the classes that are one.
 * @param {Record<string, string>} sources Swift source by file.
 * @returns {{cases: number, hits: string[]}} How many such classes were read, and the refusals.
 */
function judge(sources) {
	const all = Object.entries(sources).flatMap(([file, text]) =>
		typesOf(text).map((type) => ({ ...type, file }))
	);
	const objects = new Set(ROOT_CLASSES);
	for (let size = 0; size !== objects.size; ) {
		size = objects.size;
		for (const type of all)
			if (type.parents.some((parent) => objects.has(parent.split('.').at(-1))))
				objects.add(type.name);
	}
	const ours = all.filter((type) => objects.has(type.name));
	const hits = ours.flatMap((type) =>
		type.methods
			.filter((method) => NSOBJECT_MEMBERS.has(method.name))
			.map((method) => `${type.file}:${method.line} ${type.name}.${method.name}()`)
	);
	return { cases: ours.length, hits };
}

/** Proves the scan refuses what it exists to refuse, and nothing beside it. */
function selfTest() {
	const failures = [];
	const expect = (name, count, ...texts) => {
		const sources = Object.fromEntries(texts.map((text, index) => [`${index}.swift`, text]));
		const found = judge(sources).hits.length;
		if (found !== count) failures.push(`${name}: expected ${count}, found ${found}`);
	};
	const helper = 'private func copy() throws -> Set<String> { [] }';
	const testCase = (body) => `final class ATests: XCTestCase {\n${body}\n}`;
	expect('the helper that broke the Mac build', 1, testCase(helper));
	expect(
		'a helper after a method with a body',
		1,
		testCase(`func testA() { if a { b() } }\n${helper}`)
	);
	expect(
		'a helper whose parameters all have a default',
		1,
		testCase('func hash(_ a: [Int] = [1, 2], b: () -> Int = { 3 }) {}')
	);
	expect('a helper in an extension of the case', 1, testCase(''), `extension ATests { ${helper} }`);
	expect(
		'a case that derives from another file’s',
		1,
		'class Base: XCTestCase {}',
		`final class BTests: Base { ${helper} }`
	);
	expect('a stand-in object', 1, `final class Sender: NSObject, Sending { ${helper} }`);
	expect(
		'a brace in a string before it',
		1,
		testCase(`let a = "}\\(b("}"))}", c = #"\\"}"#\nlet d = """\n}"\n"""\n${helper}`)
	);
	expect(
		'a helper that must be given an argument',
		0,
		testCase('func copy(_ path: String, b: Int = 1) {}')
	);
	expect('a helper with another name', 0, testCase('func stagedPaths() {}'));
	expect('a static helper', 0, testCase('static func copy() {}'));
	expect('a helper inside a test', 0, testCase('func testA() { func copy() {} }'));
	expect('a type that is no object', 0, testCase(`struct Stage { ${helper} }`));
	expect(
		'a helper in a comment or a string',
		0,
		testCase(`/* /* */ ${helper} */ // ${helper}\nlet a = "${helper}"`)
	);
	return failures;
}

function main() {
	const errors = selfTest().map((failure) => `self-test: ${failure}`);
	const files = fs
		.readdirSync(repoPaths.abs('ergoptia.macos', 'launcher', 'Tests'), { recursive: true })
		.map((name) => `${TESTS}/${name.split(path.sep).join('/')}`)
		.filter((name) => name.endsWith('.swift'))
		.sort();
	const { cases, hits } = judge(
		Object.fromEntries(
			files.map((file) => [file, fs.readFileSync(path.join(repoPaths.REPO_ROOT, file), 'utf8')])
		)
	);
	if (cases < MIN_TEST_CASES)
		errors.push(`read only ${cases} test case(s) under ${TESTS}: the walk is broken`);
	for (const hit of hits)
		errors.push(`${hit} is also a member of NSObject: a Mac calls its use ambiguous. Rename it.`);
	if (errors.length > 0) {
		for (const error of errors) console.error(`FAIL: ${error}`);
		process.exit(1);
	}
	console.log(`PASS: ${cases} launcher test classes name no helper as an NSObject member`);
}

main();
