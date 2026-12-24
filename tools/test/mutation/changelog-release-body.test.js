// tools/test/mutation/changelog-release-body.test.js

/**
 * ==============================================================================
 * MODULE: Release Body Sections Mutation Suite
 * DESCRIPTION:
 * Pins the splitter (_shared/ui/changelog/release_body.js) line by line: each
 * recognised marker, heading, fold, footer and github.com-only line, with the
 * nearest line that must not be recognised.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import test from 'node:test';
import { load, page, result, section, split } from './lib/release-body.js';

test('the section names are published as a copy the splitter does not read', () => {
	const fresh = load();
	assert.deepEqual([...fresh.RELEASE_BODY_SECTIONS], ['intro', 'downloads', 'changelog', 'footer']);
	fresh.RELEASE_BODY_SECTIONS.push('extra');
	assert.equal(fresh.splitReleaseBody(section('extra', 'x').join('\n')).format, 'unknown');
});

test('a body that is not text, or is blank, is an empty unknown body', () => {
	for (const source of [undefined, null, 12, ['## Downloads'], '', '\n \n']) {
		assert.deepEqual({ ...page.splitReleaseBody(source) }, result('unknown'));
	}
});

test('an unknown body keeps its text, without outer blank lines and rules', () => {
	assert.deepEqual(split('a', 'b'), result('unknown', { changelog: 'a\nb' }));
	assert.equal(page.splitReleaseBody('a\r\nb\rc').changelog, 'a\nb\nc');
	for (const rule of [
		'---',
		'***',
		'___',
		'- - -',
		'   ---',
		'----',
		'---  \t',
		'-\t-\t-',
		'  \t'
	]) {
		assert.equal(split(rule, rule, 'x', rule, rule).changelog, 'x', JSON.stringify(rule));
	}
	for (const text of ['    ---', '--', '-*-', '--- x', 'x ---', '-x-x-']) {
		assert.equal(split(text, 'm', text).changelog, `${text}\nm\n${text}`, JSON.stringify(text));
	}
	assert.equal(split('', '---').changelog, '');
});

test('the CI markers split a body into its four sections', () => {
	const body = [
		'',
		...section('intro', '', '## Ergopti 1.2', '', 'Hello', ''),
		'  ',
		...section('downloads', '## Downloads', '', 'd1'),
		...section('changelog', '## Changelog ##', '', 'c1'),
		...section('footer', '---', 'f1'),
		''
	];
	assert.deepEqual(
		split(...body),
		result('marked', {
			title: 'Ergopti 1.2',
			intro: 'Hello',
			changelog: 'c1',
			downloads: 'd1',
			footer: 'f1'
		})
	);
});

test('a marked body may carry any subset of the sections', () => {
	assert.deepEqual(split(...section('changelog', 'c')), result('marked', { changelog: 'c' }));
	assert.deepEqual(split(...section('intro', 'i')), result('marked', { intro: 'i' }));
	assert.deepEqual(split(...section('downloads', 'd')), result('marked', { downloads: 'd' }));
});

test('markers tolerate trailing blanks only', () => {
	const open = '<!-- ergopti:section=intro -->';
	const close = '<!-- /ergopti:section -->';
	assert.equal(split(`${open} \t`, 'i', `${close} \t`).format, 'marked');
	assert.equal(split(`x${open}`, 'i', close).format, 'unknown');
	assert.equal(split(`${open}x`, 'i', close).format, 'unknown');
	assert.equal(split(open, 'i', `x${close}`).format, 'unknown');
	assert.equal(split(open, 'i', `${close}x`).format, 'unknown');
});

test('a broken marker structure is refused as a whole', () => {
	const open = (name) => `<!-- ergopti:section=${name} -->`;
	const close = '<!-- /ergopti:section -->';
	const broken = {
		'an unknown name': section('extra', 'x'),
		'a repeated name': [...section('intro', 'x'), ...section('intro', 'y')],
		'a nested section': [open('intro'), open('footer'), 'x', close],
		'an unclosed section': [open('intro'), 'x'],
		'a close alone': [close],
		'a second close': [...section('intro', 'x'), close],
		'text before': ['t', ...section('intro', 'x')],
		'text between': [...section('intro', 'x'), 't', ...section('footer', 'y')],
		'text after': [...section('intro', 'x'), 't']
	};
	for (const [name, lines] of Object.entries(broken)) {
		assert.deepEqual(
			split(...lines),
			result('unknown', { changelog: page.splitReleaseBody(lines.join('\n')).changelog }),
			name
		);
		assert.notEqual(split(...lines).changelog, '', name);
	}
});

test('a marker inside a code fence is content', () => {
	const close = '<!-- /ergopti:section -->';
	const open = '<!-- ergopti:section=footer -->';
	assert.equal(
		split(...section('intro', '```', close, open, '```')).intro,
		['```', close, open, '```'].join('\n')
	);
});

test('fences hide headings, with the renderer opening and closing rule', () => {
	const hidden = [
		['```', '```'],
		['~~~', '~~~'],
		[' ```', '```'],
		['   ```', '  ```'],
		['```js', '```'],
		['````', '````']
	];
	for (const [open, close] of hidden) {
		assert.equal(split(open, '## Downloads', close).format, 'unknown', open);
		assert.equal(split(open, 'x', close, '## Downloads').format, 'legacy', `${open} closes`);
	}
	for (const open of ['    ```', 'x ```', '``', '~~']) {
		assert.equal(split(open, '## Downloads').format, 'legacy', open);
	}
	assert.equal(split('````', '```', '## Downloads', '````').format, 'unknown');
	assert.equal(split('~~~~', '~~~', '## Downloads').format, 'unknown');
	assert.equal(split('```', '## Downloads').format, 'unknown', 'an unclosed fence runs on');
	assert.equal(split('```', 'x', '   ```', '## Downloads').format, 'legacy');
});

test('a title alone makes no legacy body, either heading alone does', () => {
	assert.equal(split('## Ergopti 1', 'x').format, 'unknown');
	assert.deepEqual(split('## Downloads', 'd'), result('legacy', { downloads: 'd' }));
	assert.deepEqual(split('## Changelog', 'c'), result('legacy', { changelog: 'c' }));
});

test('the section headings, and what is not one', () => {
	for (const name of ['Downloads', 'Changelog']) {
		for (const heading of [
			`## ${name}`,
			`##   ${name}  `,
			`## ${name} ##`,
			`## ${name}   #  `,
			`   ## ${name}`
		]) {
			const got = split(heading, 'body');
			assert.equal(got.format, 'legacy', heading);
			assert.equal(got[name.toLowerCase()], 'body', heading);
		}
		for (const text of [
			`    ## ${name}`,
			`x ## ${name}`,
			`### ${name}`,
			`##${name}`,
			`## ${name} more`,
			`## ${name}##`,
			`## ${name} ## x`
		]) {
			assert.equal(split(text, 'body').format, 'unknown', text);
		}
	}
});

test('the title heading names the release and leaves the intro', () => {
	const titles = {
		'## Ergopti 1.0': 'Ergopti 1.0',
		'##   Ergopti 1.0  ##  ': 'Ergopti 1.0',
		'   ## Ergopti C#': 'Ergopti C#',
		'## Ergopti ###': 'Ergopti'
	};
	for (const [heading, title] of Object.entries(titles)) {
		assert.deepEqual(
			split(heading, 'i', '## Downloads', 'd'),
			result('legacy', { title, intro: 'i', downloads: 'd' }),
			heading
		);
	}
	for (const text of ['## Ergoptix', '### Ergopti', '    ## Ergopti', 'x ## Ergopti', '## The']) {
		assert.deepEqual(
			split(text, '## Downloads', 'd'),
			result('legacy', { intro: text, downloads: 'd' }),
			text
		);
	}
});

test('the first heading of each kind anchors its section', () => {
	assert.deepEqual(
		split('p', '## Ergopti 1', 'a', '## Downloads', 'd', '## Ergopti 2', 'b'),
		result('legacy', {
			intro: 'p\n## Ergopti 1\na',
			downloads: 'd\n## Ergopti 2\nb'
		})
	);
	assert.equal(split('## Downloads', 'd', '## Downloads', 'e').downloads, 'd\n## Downloads\ne');
	assert.equal(split('## Changelog', 'c', '## Changelog', 'e').changelog, 'c\n## Changelog\ne');
});

test('sections are cut in the order the body gives them', () => {
	assert.deepEqual(
		split('## Changelog', 'c', '## Downloads', 'd'),
		result('legacy', { changelog: 'c', downloads: 'd' })
	);
	assert.deepEqual(
		split('## Downloads', 'd', '## Changelog', 'c'),
		result('legacy', { changelog: 'c', downloads: 'd' })
	);
	assert.deepEqual(
		split('## Changelog', 'c', '## Ergopti 1', 'i'),
		result('legacy', { title: 'Ergopti 1', intro: 'i', changelog: 'c' })
	);
});
