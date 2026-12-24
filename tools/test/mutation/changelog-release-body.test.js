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
import fs from 'node:fs';
import path from 'node:path';
import process from 'node:process';
import test from 'node:test';
import vm from 'node:vm';

import paths from '../../lib/paths.cjs';

const { sharedRel } = paths;
const FILE = path.resolve(
	import.meta.dirname,
	'../../..',
	sharedRel('ui/changelog/release_body.js')
);
const script = new vm.Script(fs.readFileSync(FILE, 'utf8'), { filename: FILE });

/**
 * Loads a fresh copy of the splitter.
 * @returns {object} The page's window.
 */
function load() {
	const context = vm.createContext({ process, window: {} });
	script.runInContext(context);
	return context.window;
}

const page = load();

/**
 * Splits a body given as lines.
 * @param {...string} lines
 * @returns {object} The sections, in this realm.
 */
function split(...lines) {
	return { ...page.splitReleaseBody(lines.join('\n')) };
}

/**
 * The expected result, empty wherever not stated.
 * @param {string} format
 * @param {object} [fields]
 * @returns {object}
 */
function result(format, fields) {
	return {
		format,
		title: '',
		intro: '',
		changelog: '',
		downloads: '',
		footer: '',
		...fields
	};
}

/**
 * Wraps lines in one CI section.
 * @param {string} name
 * @param {...string} lines
 * @returns {string[]}
 */
function section(name, ...lines) {
	return [`<!-- ergopti:section=${name} -->`, ...lines, '<!-- /ergopti:section -->'];
}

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
	for (const text of ['## Ergoptia', '### Ergopti', '    ## Ergopti', 'x ## Ergopti', '## The']) {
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

const fold = (summary, ...lines) => [
	'<details>',
	`<summary>${summary}</summary>`,
	...lines,
	'</details>'
];

test('a fold summed up as the changelog is the changelog section', () => {
	for (const summary of [
		'Changelog',
		'<strong>Changelog</strong>',
		'**Changelog**',
		'\\_Changelog_',
		'  changelog (3)  '
	]) {
		assert.deepEqual(
			split('i', ...fold(summary, '', 'c')),
			result('legacy', { intro: 'i', changelog: 'c' }),
			summary
		);
	}
	assert.equal(
		split('<details open>  ', '', '   <summary>Changelog</summary> ', 'c').format,
		'legacy'
	);
	assert.equal(
		split('   <details>', '<summary>Changelog</summary>', '   </details> ').format,
		'legacy'
	);
	for (const summary of ['Changelogs', 'Full Changelog', 'Downloads']) {
		assert.equal(split(...fold(summary, 'c')).format, 'unknown', summary);
	}
});

test('only the exact fold lines open a changelog fold', () => {
	const summary = '<summary>Changelog</summary>';
	for (const open of ['    <details>', 'x<details>', '<details>x', '<details class="a">', 'text']) {
		assert.equal(split(open, summary).format, 'unknown', open);
	}
	for (const line of [`    ${summary}`, `x${summary}`, `${summary}x`]) {
		assert.equal(split('<details>', line).format, 'unknown', line);
	}
	assert.equal(split('<details>', 'x', summary).format, 'unknown');
	assert.equal(split('x', summary, '<details>', '').format, 'unknown', 'nothing follows the fold');
});

test('what follows the changelog fold goes to the footer', () => {
	const nested = ['<details>', '<summary>More</summary>', 'm', '</details>'];
	assert.deepEqual(
		split(...fold('Changelog', ...nested, 'c'), 'after'),
		result('legacy', { changelog: [...nested, 'c'].join('\n'), footer: 'after' })
	);
	assert.deepEqual(
		split(...fold('Changelog', 'c'), 'after', '## Downloads', 'd'),
		result('legacy', { changelog: 'c', downloads: 'd', footer: 'after' })
	);
	assert.deepEqual(
		split(...fold('Changelog', 'c'), 'after', '', '_Generated by CI_'),
		result('legacy', { changelog: 'c', footer: 'after\n\n_Generated by CI_' })
	);
});

test('only the exact closing tag ends a fold', () => {
	for (const line of ['x</details>', '</details>x', '    </details>']) {
		assert.deepEqual(
			split(...fold('Changelog', line, 'c'), 'after'),
			result('legacy', { changelog: `${line}\nc`, footer: 'after' }),
			line
		);
	}
	assert.deepEqual(
		split('<details>', '<summary>Changelog</summary>', 'c', '</details> \t', 'after'),
		result('legacy', { changelog: 'c', footer: 'after' })
	);
});

test('a blank line before what follows the fold keeps it', () => {
	assert.equal(split(...fold('Changelog', 'c'), '', 'after').footer, 'after');
});

test('a heading inside the changelog fold still cuts its section there', () => {
	const got = split(...fold('Changelog', 'c', '## Downloads', 'd'));
	assert.equal(got.changelog, '<details>\n<summary>Changelog</summary>\nc');
	assert.equal(got.downloads, 'd\n</details>');
});

test('a footer on the second line is still a footer', () => {
	assert.deepEqual(
		split('## Downloads', '_Generated by CI_'),
		result('legacy', { footer: '_Generated by CI_' })
	);
});

test('a closing tag inside a fence does not end the fold', () => {
	const code = ['```', '</details>', '```', 'c'];
	assert.deepEqual(
		split(...fold('Changelog', ...code)),
		result('legacy', { changelog: code.join('\n') })
	);
});

test('an unclosed changelog fold runs to the end and stays folded', () => {
	const body = ['<details>', '<summary>Changelog</summary>', 'c'];
	assert.deepEqual(split(...body), result('legacy', { changelog: body.join('\n') }));
});

test('a section is unwrapped only when one summed-up fold holds all of it', () => {
	const unwrap = (...lines) => split(...section('changelog', ...lines)).changelog;
	assert.equal(unwrap(...fold('any')), '');
	assert.equal(unwrap('', '<details>', '', '<summary>s</summary>', 'x', '</details>', ''), 'x');
	const kept = [
		['<details>', 'x', '</details>'],
		['<details>', '<summary>s</summary>', 'x'],
		[...fold('a', 'x'), ...fold('b', 'y')],
		['t', '<summary>s</summary>', '<details>', '</details>'],
		[...fold('a', 'x'), 'y']
	];
	for (const lines of kept) assert.equal(unwrap(...lines), lines.join('\n'));
});

test('a section drops its own heading only', () => {
	assert.equal(split(...section('changelog', ...fold('s', '## Changelog', 'c'))).changelog, 'c');
	assert.equal(split(...section('changelog', 'c', '## Changelog')).changelog, 'c\n## Changelog');
	assert.equal(split(...section('changelog', '## Downloads')).changelog, '## Downloads');
	assert.equal(split(...section('downloads', '## Changelog')).downloads, '## Changelog');
});

test('the generated-by line and its rule make the footer', () => {
	for (const line of ['_Generated by CI_', '*Generated by CI*', '   _Generated by CI_  \t']) {
		assert.deepEqual(
			split('## Downloads', 'd', '', '---', '', line, ''),
			result('legacy', { downloads: 'd', footer: line }),
			line
		);
	}
	assert.deepEqual(
		split('## Downloads', 'd', 'last', '_Generated by CI_'),
		result('legacy', { downloads: 'd\nlast', footer: '_Generated by CI_' })
	);
	for (const text of [
		'Generated by CI_',
		'_Generated by CI',
		'x _Generated by CI_',
		'    _Generated by CI_',
		'_Generated byte_',
		'_Generated by CI_ x'
	]) {
		assert.deepEqual(split('## Downloads', text), result('legacy', { downloads: text }), text);
	}
});

test('a generated-by line inside a fence, or not last, is content', () => {
	assert.equal(split('## Downloads', '```', '_Generated by CI_').footer, '');
	assert.equal(split('## Downloads', '_Generated by CI_', 'x').footer, '');
});

test('the jump link and empty anchors are dropped from every section', () => {
	const chrome = [
		'**[x](#downloads)**',
		'   **[Skip](https://h/r#downloads-v1-0)**  \t',
		'**[x](#user-content-downloads_A9)**',
		'<a id="v1-0_A"></a>',
		'   <a name=""></a> \t'
	];
	for (const line of chrome) {
		assert.deepEqual(
			split(
				...section('intro', 'i', line),
				...section('changelog', line, 'c'),
				...section('downloads', 'd', line),
				...section('footer', line, 'f')
			),
			result('marked', { intro: 'i', changelog: 'c', downloads: 'd', footer: 'f' }),
			line
		);
	}
});

test('lines that only resemble the github.com chrome stay', () => {
	const kept = [
		'a **[x](#downloads)**',
		'    **[x](#downloads)**',
		'**[x](#downloads)** more',
		'**[](#install)**',
		'**[a]b](#downloads)**',
		'**[x](a b#downloads)**',
		'**[x](#downloads x)**',
		'[x](#downloads)',
		'x<a id="a"></a>',
		'    <a id="a"></a>',
		'<a id="a"></a>x',
		'<a id="a b"></a>',
		'<a href="a"></a>'
	];
	for (const line of kept) {
		assert.equal(split(...section('downloads', 'd', line, 'e')).downloads, `d\n${line}\ne`, line);
	}
	assert.equal(
		split(...section('intro', '```', '**[x](#downloads)**', '```')).intro,
		'```\n**[x](#downloads)**\n```'
	);
});

test('the timestamp note moves from the intro to the head of the changelog', () => {
	const note = '> Timestamps are in **Paris time**.';
	assert.deepEqual(
		split('a', note, 'b', '## Changelog', '', 'c'),
		result('legacy', { intro: 'a\nb', changelog: `${note}\n\nc` })
	);
	assert.equal(split('a', '', note, '## Changelog', 'c').intro, 'a');
	for (const spelled of ['>Timestamps are in UTC', '   > Timestamps are in UTC']) {
		assert.equal(split('a', spelled, '## Changelog', 'c').changelog, `${spelled}\n\nc`);
	}
	for (const text of [
		'Timestamps are in UTC',
		'x > Timestamps are in UTC',
		'    > Timestamps are in UTC',
		'>  Timestamps are in UTC',
		'> Timestamps are inline'
	]) {
		assert.deepEqual(
			split('a', text, '## Changelog', 'c'),
			result('legacy', { intro: `a\n${text}`, changelog: 'c' }),
			text
		);
	}
});

test('only the first note moves, never a fenced one, never without a changelog', () => {
	const first = '> Timestamps are in A';
	const second = '> Timestamps are in B';
	assert.deepEqual(
		split(first, second, '## Changelog', 'c'),
		result('legacy', { intro: second, changelog: `${first}\n\nc` })
	);
	const fenced = ['```', first, '```'].join('\n');
	assert.deepEqual(
		split(fenced, '## Changelog', 'c'),
		result('legacy', { intro: fenced, changelog: 'c' })
	);
	assert.deepEqual(
		split(first, '## Downloads', 'd'),
		result('legacy', { intro: first, downloads: 'd' })
	);
});
