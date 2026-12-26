// tools/test/mutation/tools/dev/css-px-to-rem.test.js

/**
 * ==============================================================================
 * MODULE: CSS px to rem Converter Tests
 * DESCRIPTION:
 * The converter's exact rewrites and refusals, then its command line on an
 * in-memory file system: messages, dry run and the written bytes.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import test from 'node:test';

import { load, tool, fakeFs, fakeProcess, fakeConsole } from '../lib/load-source.js';

const { convertSheet, convert, ROOT_PX } = load(tool('dev', 'site/css-px-to-rem.cjs'), {
	fakes: { fs: fakeFs() }
}).exports;
const css = (input) => convertSheet(input);

test('one rem is sixteen pixels, five decimals at most, zero without unit', () => {
	assert.equal(ROOT_PX, 16);
	assert.equal(convert('8', 'rem'), '0.5rem');
	assert.equal(convert('-32', 'em'), '-2em');
	assert.equal(convert('1', 'rem'), '0.0625rem');
	assert.equal(convert('0.00', 'rem'), '0');
	assert.equal(convert('1.1111111', 'rem'), '0.06944rem');
});

test('every px length of a value converts, and only px lengths', () => {
	const input =
		'a { m: 16px -8PX .5px 1.px; n: a16px 1.5.2px x-16px 16pxx 16p; o: calc(100% - 32px) }';
	assert.deepEqual(css(input), {
		css: 'a { m: 1rem -0.5rem 0.03125rem 0.0625rem; n: a16px 1.5.2px x-16px 16pxx 16p; o: calc(100% - 2rem) }',
		count: 5
	});
});

test('multi-digit lengths keep every digit', () => {
	assert.equal(css('a{w:160px;h:12.25px;t:-.25px}').css, 'a{w:10rem;h:0.76563rem;t:-0.01563rem}');
});

test('strings and url payloads stay as written, lengths around them convert', () => {
	const opaque = [
		'url(a-16px.png)',
		'url( "1) 16px" )',
		"url('2) 16px' x)",
		'URL(16px)',
		'"16px \\" 16px"',
		"'16px \\' 16px'"
	];
	for (const part of opaque)
		assert.deepEqual(
			css(`a{b: 16px ${part} 32px}`),
			{ css: `a{b: 1rem ${part} 2rem}`, count: 2 },
			part
		);
	assert.deepEqual(css("a{b:'x' 16px 'y' 16px}"), { css: "a{b:'x' 1rem 'y' 1rem}", count: 2 });
});

test('comments and selectors are untouched', () => {
	const input = '/* 16px */ a[data-x="16px"] { color: red }';
	assert.deepEqual(css(input), { css: input, count: 0 });
});

test('media queries use em, container queries rem, other at-rules nothing', () => {
	assert.deepEqual(css('@media (min-width: 320px) and (max-width:640px) {}'), {
		css: '@media (min-width: 20em) and (max-width:40em) {}',
		count: 2
	});
	assert.equal(css('@MEDIA (width: 16px) {}').css, '@MEDIA (width: 1em) {}');
	assert.deepEqual(css('@container (width > 32px) {}'), {
		css: '@container (width > 2rem) {}',
		count: 1
	});
	for (const rule of ['@supports (width: 16px) {}', '@xmedia 16px;', '@containerx 16px;'])
		assert.deepEqual(css(rule), { css: rule, count: 0 }, rule);
	assert.equal(css('a{m:16px}@media (w:16px){b{m:16px}}').count, 3);
});

test('a root that sets its font size is refused', () => {
	for (const input of [
		'html { font-size: 62.5% }',
		':root { font: 14px serif }',
		'HTML { FONT-SIZE: 1em }',
		'body,\n html { font-size: 10px }',
		'@media print { :root { font-size: 2em } }'
	])
		assert.throws(
			() => css(input),
			/^Error: the root sets its font size \(.+\); rem would not be 16px$/,
			input
		);
});

test('other rules and keyword sizes are not the root font size', () => {
	for (const input of [
		'html { font-size: inherit }',
		'body { font-size: 62.5% }',
		'html body { font-size: 62.5% }',
		'.html { font-size: 62.5% }',
		'xhtml { font-size: 62.5% }',
		'htmlx { font-size: 62.5% }',
		'x:root { font-size: 62.5% }',
		':rootx { font-size: 62.5% }',
		'html { font-sizes: 62.5%; xfont: 1px; font-size-adjust: 0.5; font-weight: 700 }'
	])
		assert.doesNotThrow(() => css(input), input);
});

/** Runs the command line. */
function run(args, files = {}) {
	const fs = fakeFs(files);
	const console_ = fakeConsole();
	load(tool('dev', 'site/css-px-to-rem.cjs'), {
		main: true,
		console: console_,
		process: fakeProcess({ argv: ['node', 'x', ...args] }),
		fakes: { fs }
	});
	return { fs, out: console_.out };
}

test('a dry run counts, --write writes what changed', () => {
	const files = { a: 'a{m:16px 8px}', b: 'b{m:1rem}' };
	const dry = run(['a', 'b'], files);
	assert.deepEqual(dry.out, ['a: 2 length(s) to convert', 'b: 0 length(s) to convert']);
	assert.deepEqual(dry.fs.log, []);
	assert.deepEqual(dry.fs.reads, [
		['a', 'utf8'],
		['b', 'utf8']
	]);
	const written = run(['a', '--write', 'b'], files);
	assert.deepEqual(written.out, ['a: 2 length(s) converted', 'b: 0 length(s) converted']);
	assert.deepEqual(written.fs.log, [['write', 'a', 'a{m:1rem 0.5rem}', 'utf8']]);
});

test('px left outside values is reported, not px in strings or comments', () => {
	const left = 'a: px left outside values (selectors or unparsed text), check by hand';
	assert.deepEqual(run(['a'], { a: '.w-16px{}' }).out, [left, 'a: 0 length(s) to convert']);
	for (const quiet of ['a{c:"16px"}', '/* 16px\n 2px */', 'a{}/*1px*/b{}/*2px*/', '.pxl{}'])
		assert.deepEqual(run(['a'], { a: quiet }).out, ['a: 0 length(s) to convert'], quiet);
	assert.equal(run(['a'], { a: '/*x*/ .h-2px{} /*y*/' }).out[0], left);
	assert.equal(run(['a'], { a: '.h-2px/*c*/{}' }).out[0], left);
	assert.equal(run(['a'], { a: '.h-2px"c"{}' }).out[0], left);
});

test('no file or a CRLF file is refused', () => {
	const usage = { message: 'usage: css-px-to-rem.cjs [--write] <file.css>...' };
	assert.throws(() => run([]), usage);
	assert.throws(() => run(['--write']), usage);
	assert.throws(() => run(['a'], { a: 'a{}\r\n' }), { message: 'a: refusing a non-LF file' });
});
