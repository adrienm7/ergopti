// packages/features/hotstrings/web/tests/web/unit/toml_reader.test.ts

import { describe, expect, it } from 'vitest';
import { readToml, type TomlTable } from '../../../src/web/toml_reader.js';

/** Reads and turns the tables into plain objects for comparison. */
function plain(text: string) {
	const doc = readToml(text);
	return { root: JSON.parse(JSON.stringify(doc.root)), errors: doc.errors };
}

function errorsOf(text: string) {
	return readToml(text).errors;
}

describe('readToml values', () => {
	it('ends a line at a carriage return alone, as the desktop readers do', () => {
		expect(
			plain('[a] # one\rx = 1\ry = [1, # two\r2]\r\r\nz = """b\rc\r\nd"""\r[b]\rx = 2')
		).toEqual({ root: { a: { x: 1, y: [1, 2], z: 'b\nc\nd' }, b: { x: 2 } }, errors: [] });
		expect(errorsOf('a = 1\rb = "x\ry"\rc = = 2\rd = 3').map((error) => error.line)).toEqual([
			2, 3, 4
		]);
	});

	it('reads strings, escapes, booleans, numbers, arrays and inline tables', () => {
		const text = [
			'# comment',
			'a = "x\\ty\\n\\"q\\" \\\\ \\u00e9 \\U0001F600 \\b\\f\\r" # trailing',
			"b = 'C:\\path'",
			'c = true',
			'd = false',
			'e = -1_000',
			'f = 1.5e3',
			'g = [1, "two", [true], ] ',
			'h = { x = 1, "y z" = { w = "v" } }',
			'i = {}',
			'j = [',
			'  1, # one',
			'  2',
			']',
			'k = []',
			'"quoted key" = 1',
			"'lit key' = 2",
			'dotted . key = 3'
		].join('\r\n');
		expect(plain(text)).toEqual({
			root: {
				a: 'x\ty\n"q" \\ é 😀 \b\f\r',
				b: 'C:\\path',
				c: true,
				d: false,
				e: -1000,
				f: 1500,
				g: [1, 'two', [true]],
				h: { x: 1, 'y z': { w: 'v' } },
				i: {},
				j: [1, 2],
				k: [],
				'quoted key': 1,
				'lit key': 2,
				dotted: { key: 3 }
			},
			errors: []
		});
	});

	it('reads multi-line strings', () => {
		const text = [
			'a = """',
			'one',
			'two \\',
			'   three"""',
			'b = """x\\ty""""',
			"c = '''",
			'raw \\n',
			"line'''",
			"d = '''q'''''",
			'e = """\r\nwin"""'
		].join('\n');
		expect(plain(text).root).toEqual({
			a: 'one\ntwo three',
			b: 'x\ty"',
			c: 'raw \\n\nline',
			d: "q''",
			e: 'win'
		});
	});

	it('reads tables, arrays of tables and sub-tables of their last element', () => {
		const text = [
			'[a.b]',
			'x = 1',
			'[[list]]',
			'n = 1',
			'[list.sub]',
			'm = 2',
			'[[list]]',
			'n = 2'
		].join('\n');
		const doc = readToml(text);
		expect(JSON.parse(JSON.stringify(doc.root))).toEqual({
			a: { b: { x: 1 } },
			list: [{ n: 1, sub: { m: 2 } }, { n: 2 }]
		});
		const list = doc.root.list as unknown as TomlTable[];
		expect(doc.tableLines.get(list[0]!)).toBe(3);
		expect(doc.tableLines.get(list[1]!)).toBe(7);
		expect(doc.keyLines.get(list[1]!)?.get('n')).toBe(8);
	});

	it('keeps __proto__ as plain data', () => {
		const doc = readToml('__proto__ = 1');
		expect(Object.keys(doc.root)).toEqual(['__proto__']);
		expect(Object.getPrototypeOf(doc.root)).toBeNull();
	});
});

describe('readToml layout', () => {
	it('skips spaces and tabs before statements, keys and values', () => {
		expect(plain('\ta = 1\n b = 2\n\tc\t=\t3').root).toEqual({ a: 1, b: 2, c: 3 });
	});

	it('ends a comment at its newline and at the end of the input', () => {
		expect(plain('# note\na = 1 # trailing\nb = 2').root).toEqual({ a: 1, b: 2 });
		expect(plain('a = 1 # note').root).toEqual({ a: 1 });
	});

	it('never reads a dotted key whose dot is on another line', () => {
		expect(errorsOf('a.\nb = 1').length).toBeGreaterThan(0);
	});

	it('never reads an inline table across a line break', () => {
		for (const text of ['a = {\nb = 1 }', 'a = { b =\n1 }']) {
			expect(errorsOf(text).length).toBeGreaterThan(0);
		}
	});

	it('rejects a line break where a key, an equals sign, a value or an inline table cannot break', () => {
		for (const text of ['a\n= 1', 'a =\n1', 'a\n.b = 1', 'a = { b = 1\n}']) {
			expect(errorsOf(text).length).toBeGreaterThan(0);
		}
	});

	it('rejects junk right after an array-of-table header', () => {
		expect(errorsOf('[[a]] x')[0]?.message).toBe('expected the end of the line');
	});
});

describe('readToml numbers', () => {
	it('reads every number form the pattern accepts', () => {
		expect(plain('a = 1e10\nb = 1e+10\nc = 1e-10\nd = 1.25\ne = 1_000.5\nf = -0.5').root).toEqual({
			a: 1e10,
			b: 1e10,
			c: 1e-10,
			d: 1.25,
			e: 1000.5,
			f: -0.5
		});
	});

	it('reads a whole number in the three other bases', () => {
		expect(plain('a = 0x1F\nb = 0xf_f\nc = 0o17\nd = 0b10_1\ne = 0').root).toEqual({
			a: 31,
			b: 255,
			c: 15,
			d: 5,
			e: 0
		});
		for (const text of ['0x', '0x_1', '0x1_', '0o8', '0b2', '-0x1', '+0b1', '0X1']) {
			expect(errorsOf(`a = ${text}`)[0]?.message, text).toBe('unsupported value');
		}
	});

	it('rejects a letter or a colon right after a number', () => {
		expect(errorsOf('a = 1x')[0]?.message).toBe('unsupported value');
		expect(errorsOf('a = 1:2')[0]?.message).toBe('unsupported value');
	});
});

describe('readToml strings', () => {
	it('accepts the last non-surrogate code point and rejects a surrogate', () => {
		expect(plain('a = "\\U0010FFFF"').root).toEqual({ a: '\u{10ffff}' });
		expect(errorsOf('a = "\\uDFFF"')[0]?.message).toBe('invalid unicode escape');
	});

	it('rejects a basic string that spans a line', () => {
		expect(errorsOf('a = "open\nclose"')[0]?.message).toBe('unterminated string');
	});

	it('reads a literal string that ends before the line break after it, or at the end of the input', () => {
		expect(plain("a = 'x'\nb = 2").root).toEqual({ a: 'x', b: 2 });
		expect(plain("a = 'x'").root).toEqual({ a: 'x' });
	});
});

describe('readToml tables', () => {
	it('names the dotted path of a table defined twice', () => {
		expect(errorsOf('[a.b]\n[a.b]').map((e) => e.message)).toContain(
			"table 'a.b' is defined twice"
		);
	});

	it('refuses a table header whose table an array-of-tables element already created', () => {
		expect(errorsOf('[[a.b]]\nx = 1\n[a.b]\ny = 2').map((e) => e.message)).toContain(
			"table 'a.b' is defined twice"
		);
	});
});

describe('readToml errors', () => {
	it.each([
		['a = 1979-05-27', 'unsupported value'],
		['a = 07:30', 'unsupported value'],
		['a = inf', 'unsupported value'],
		['a = 0x1G', 'unsupported value'],
		['a = 1 2', 'expected the end of the line'],
		['a 1', "expected '='"],
		['= 1', 'expected a key'],
		['[a', "expected ']'"],
		['[[a]', "expected ']]'"],
		['[a] x', 'expected the end of the line'],
		['a = "open', 'unterminated string'],
		["a = 'open", 'unterminated string'],
		["a = 'open\nb = 'x'", 'unterminated string'],
		['a = """open', 'unterminated string'],
		["a = '''open", 'unterminated string'],
		['a = "\\x"', "invalid escape '\\x'"],
		['a = "\\u12"', 'invalid unicode escape'],
		['a = "\\UFFFFFFFF"', 'invalid unicode escape'],
		['a = "\\uD800"', 'invalid unicode escape'],
		['a = [1 2]', "expected ']' or ','"],
		['a = { b = 1 c = 2 }', "expected '}' or ','"],
		['a = { b 1 }', "expected '='"],
		['a = 1\na = 2', "key 'a' is defined twice"],
		['[t]\n[t]', "table 't' is defined twice"],
		['a = 1\n[a.b]', "'a' is not a table"],
		['a = []\n[a.b]', "'a' is not a table"],
		['a = 1\n[[a]]', "'a' is not an array of tables"]
	])('reports %j', (text, message) => {
		const errors = errorsOf(text);
		expect(errors.map((e) => e.message)).toContain(message);
	});

	it('locates an error and resumes at the next line', () => {
		const doc = readToml('a = 1\nb = ?\nc = 3');
		expect(doc.errors).toEqual([{ line: 2, message: 'unsupported value' }]);
		expect(doc.root.c).toBe(3);
	});

	it('rethrows what is not a syntax error', () => {
		const original = String.fromCodePoint;
		String.fromCodePoint = () => {
			throw new Error('boom');
		};
		try {
			expect(() => readToml('a = "\\u0041"')).toThrow('boom');
		} finally {
			String.fromCodePoint = original;
		}
	});
});
