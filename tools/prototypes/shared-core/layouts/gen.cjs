// tools/prototypes/shared-core/layouts/gen.cjs

/**
 * Writes the prototype's Unicode tables and the place of the shared cases into
 * its src folder, with the rules of the hotstrings' codegen-unicode-case.cjs.
 * USAGE: node gen.cjs, in this folder; then cargo test.
 */

'use strict';

// Prototype: emits the Unicode case tables of codegen-unicode-case.cjs as Rust.
const fs = require('fs');
const path = require('path');
const OUT = path.join(__dirname, 'src', 'unicode_case_data.rs');
const repoPaths = require('#paths');
fs.writeFileSync(
	path.join(__dirname, 'src', 'corpus.rs'),
	`pub const CORPUS: &str = ${JSON.stringify(repoPaths.abs('ergoptia.shared', 'tests', 'corpus'))};\n`
);
const lt = new Map();
for (let c = 0; c <= 0x10ffff; c++) {
	if (c >= 0xd800 && c <= 0xdfff) continue;
	const s = String.fromCodePoint(c);
	if (/^\p{Lt}$/u.test(s)) lt.set(s.toLowerCase(), s);
}
const ufc = (t) => {
	const a = [...t];
	return a.length ? a[0].toUpperCase() + a.slice(1).join('') : t;
};
const tc = (ch) => lt.get(ch.toLowerCase()) || ufc(ch.toUpperCase().toLowerCase());
const upper = [],
	lower = [],
	title = [],
	sets = { boundary: [], separator: [], ignorable: [], cased: [] };
for (let c = 0; c <= 0x10ffff; c++) {
	if (c >= 0xd800 && c <= 0xdfff) continue;
	const s = String.fromCodePoint(c);
	const u = s.toUpperCase(),
		l = s.toLowerCase();
	if (/^[\p{White_Space}\p{P}]$/u.test(s)) sets.boundary.push(c);
	if (/^[\p{White_Space}\p{Pd}]$/u.test(s)) sets.separator.push(c);
	if (/^\p{Case_Ignorable}$/u.test(s)) sets.ignorable.push(c);
	if (/^\p{Cased}$/u.test(s)) sets.cased.push(c);
	if (u !== s) {
		upper.push([c, u]);
		const t = tc(s);
		if (t !== s) title.push([c, t]);
	}
	if (l !== s) lower.push([c, l]);
}
const lit = (s) => JSON.stringify(s).replace(/\\u([0-9a-f]{4})/gi, '\\u{$1}');
const multi = [];
const mi = (s) => {
	let i = multi.indexOf(s);
	if (i < 0) {
		i = multi.length;
		multi.push(s);
	}
	return i;
};
const map = (n, a) =>
	`pub static ${n}: &[(u32, u32)] = &[\n${a
		.map(([c, s]) => {
			const v = [...s];
			const x = v.length === 1 ? v[0].codePointAt(0) : 0x110000 + mi(s);
			return `\t(0x${c.toString(16)}, 0x${x.toString(16)}),`;
		})
		.join('\n')}\n];\n`;
const ranges = (a) => {
	const r = [];
	for (const c of a) {
		const l = r[r.length - 1];
		if (l && l[1] + 1 === c) l[1] = c;
		else r.push([c, c]);
	}
	return r;
};
const set = (n, a) =>
	`pub static ${n}: &[(u32, u32)] = &[\n${ranges(a)
		.map(([x, y]) => `\t(0x${x.toString(16)}, 0x${y.toString(16)}),`)
		.join('\n')}\n];\n`;
fs.writeFileSync(
	OUT,
	`// Generated prototype tables (Unicode ${process.versions.unicode}).\n\n` +
		map('UPPER', upper) +
		map('LOWER', lower) +
		map('TITLE', title) +
		set('BOUNDARY', sets.boundary) +
		set('WORD_SEPARATOR', sets.separator) +
		set('CASE_IGNORABLE', sets.ignorable) +
		set('CASED', sets.cased) +
		`pub static MULTI: &[&str] = &[${multi.map(lit).join(', ')}];\n`
);
console.log(upper.length, lower.length, title.length);
// The phones' layout reading: letters, and the characters that decompose into a letter and one non-spacing mark.
const letters = [],
	marked = [];
for (let c = 0; c <= 0x10ffff; c++) {
	if (c >= 0xd800 && c <= 0xdfff) continue;
	const s = String.fromCodePoint(c);
	if (/^\p{L}$/u.test(s)) letters.push(c);
	const d = [...s.normalize('NFD')];
	if (d.length === 2 && /^\p{L}$/u.test(d[0]) && /^\p{Mn}$/u.test(d[1]))
		marked.push([c, d[1].codePointAt(0)]);
}
fs.appendFileSync(
	OUT,
	set('LETTER', letters) +
		`pub static MARK_OF: &[(u32, u32)] = &[\n${marked.map(([c, m]) => `\t(0x${c.toString(16)}, 0x${m.toString(16)}),`).join('\n')}\n];\n`
);
console.log('marked', marked.length);
const mn = [];
for (let c = 0; c <= 0x10ffff; c++) {
	if (c >= 0xd800 && c <= 0xdfff) continue;
	if (/^\p{Mn}$/u.test(String.fromCodePoint(c))) mn.push(c);
}
fs.appendFileSync(OUT, set('NONSPACING_MARK', mn));
