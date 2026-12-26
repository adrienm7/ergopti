// tools/dev/site/css-px-to-rem.cjs

/**
 * ==============================================================================
 * MODULE: CSS px to rem Converter
 * DESCRIPTION:
 * Rewrites the px lengths of stylesheets as rem (declarations and container
 * queries) and em (media queries, which resolve against the initial font size;
 * a container query's em is the container's own font size, 16 px or not), the
 * cleanup of the `px` kind of the CSS quality ratchet
 * ({tools.test}/test-css-quality-ratchet.cjs).
 *
 * FEATURES & RATIONALE:
 * 1. Equivalent at the default size: one rem is the root's 16 px wherever the
 *    root keeps the browser's font size, so a page looks the same before and
 *    after and then follows the reader's text size. The tool refuses a sheet
 *    whose root sets its own font-size, where rem would not be 16 px.
 * 2. Parsed, not matched: postcss walks declarations and at-rule parameters
 *    only, so comments, strings, url() payloads and selectors stay as written,
 *    and every untouched byte of the file is kept.
 * 3. Dry run by default: it prints per file how many lengths it converts and
 *    writes only with --write.
 *
 * USAGE: node {tools}/dev/site/css-px-to-rem.cjs [--write] <file.css>...
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const postcss = require('postcss');

/** The browser's default root font size, which rem and query em resolve to. */
const ROOT_PX = 16;

const PX_LENGTH = /(?<![\w.-])(-?(?:\d+\.?\d*|\.\d+))px\b/gi;
const OPAQUE = /url\((?:[^()'"]|'[^']*'|"[^"]*")*\)|'(?:\\.|[^'\\])*'|"(?:\\.|[^"\\])*"/gi;

/**
 * Formats a px count in the target unit, without float noise or a trailing zero.
 * @param {string} px
 * @param {string} unit
 * @returns {string}
 */
function convert(px, unit) {
	const n = Number(px);
	if (n === 0) return '0';
	return `${Number((n / ROOT_PX).toFixed(5))}${unit}`;
}

/**
 * Rewrites the px lengths of one value, leaving opaque payloads unchanged.
 * @param {string} value
 * @param {string} unit
 * @returns {{value: string, count: number}}
 */
function rewrite(value, unit) {
	let count = 0;
	let out = '';
	let last = 0;
	for (const m of value.matchAll(OPAQUE)) {
		const part = value.slice(last, m.index).replace(PX_LENGTH, (_, n) => {
			count++;
			return convert(n, unit);
		});
		out += part + m[0];
		last = m.index + m[0].length;
	}
	out += value.slice(last).replace(PX_LENGTH, (_, n) => {
		count++;
		return convert(n, unit);
	});
	return { value: out, count };
}

/**
 * Converts one stylesheet.
 * @param {string} css
 * @returns {{css: string, count: number}}
 */
function convertSheet(css) {
	const root = postcss.parse(css);
	let count = 0;
	root.walkRules((rule) => {
		// The root among a list (`html, body`) sizes the root as surely as alone.
		if (!rule.selectors.some((selector) => /^(?:html|:root)$/i.test(selector.trim()))) return;
		rule.walkDecls(/^font(-size)?$/i, (decl) => {
			if (/\d/.test(decl.value))
				throw new Error(
					`the root sets its font size (${decl.value}); rem would not be ${ROOT_PX}px`
				);
		});
	});
	root.walkDecls((decl) => {
		const r = rewrite(decl.value, 'rem');
		if (r.count) {
			decl.value = r.value;
			count += r.count;
		}
	});
	root.walkAtRules(/^(?:media|container)$/i, (rule) => {
		const r = rewrite(rule.params, /^media$/i.test(rule.name) ? 'em' : 'rem');
		if (r.count) {
			rule.params = r.value;
			count += r.count;
		}
	});
	return { css: root.toString(), count };
}

function main() {
	const args = process.argv.slice(2);
	const write = args.includes('--write');
	const files = args.filter((a) => a !== '--write');
	if (!files.length) throw new Error('usage: css-px-to-rem.cjs [--write] <file.css>...');
	for (const file of files) {
		const before = fs.readFileSync(file, 'utf8');
		if (before.includes('\r')) throw new Error(`${file}: refusing a non-LF file`);
		const { css, count } = convertSheet(before);
		if (/px\b/.test(css.replace(OPAQUE, '').replace(/\/\*[\s\S]*?\*\//g, '')))
			console.log(`${file}: px left outside values (selectors or unparsed text), check by hand`);
		console.log(`${file}: ${count} length(s)${write ? ' converted' : ' to convert'}`);
		if (write && count) fs.writeFileSync(file, css, 'utf8');
	}
}

if (require.main === module) main();

module.exports = { convertSheet, convert, ROOT_PX };
