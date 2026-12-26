// tools/test/svelte-site/server/site-server-learn-sequences.test.mjs

/**
 * ==============================================================================
 * MODULE: Learn Sequences Behaviour
 * DESCRIPTION:
 * Runs lib/server/learn-sequences.server.js with drawings that answer what they
 * were given: keys pressed in order, a key held, a layer, a key's names, one key
 * in three files and a typing speed.
 * ==============================================================================
 */

import repoPaths from '../../../lib/repo-paths.cjs';
import assert from 'node:assert/strict';
import { test } from 'node:test';
import { loadServerModule } from '../support/mutation-site-server-loader.mjs';

const escape = (text) => text.replace(/[<>&"]/g, (sign) => `&#${sign.codePointAt(0)};`);
const seen = {};
const read = [];
const required = [];

const load = () =>
	loadServerModule('learn-sequences.server.js', {
		'#manifest/products.json': { default: { products: { app: { current: { slug: 'tool' } } } } },
		'./data.server.js': {
			requiredValue: (key) => {
				required.push(key);
				return 200;
			},
			hotstring: (trigger) => ({ keys: [trigger, '<'], output: `${trigger}&out` })
		},
		'./driver-files.server.js': {
			repoPaths: { abs: (...parts) => parts.join('/') },
			readJson: (path) => {
				read.push(path);
				return { keys: [{ code: 'KeyA', ahk: 'SC01E', mac: 0, xkb: 'AC01' }] };
			}
		},
		'./learn-keyboards.server.js': {
			ARROW: ' > ',
			escape,
			tinted: (share) => ({ tint: share }),
			keycap: (layout, code) => `${layout}:${code}`,
			layoutOf: (id) => ({ name: `Name of ${id}` }),
			drawKeyboard: (drawing) => {
				seen.drawing = drawing;
				return '<svg/>';
			},
			figure: (...parts) => parts,
			table: (...parts) => parts
		}
	});

const words = {
	t: (key, vars) => (vars ? `${key}${JSON.stringify(vars)}` : key),
	number: (value, options) => `n${value}${options ? options.maximumFractionDigits : ''}`
};

test('keys pressed in order, the shipped hotstrings after the examples', async () => {
	const { SEQUENCES } = await load();
	assert.deepEqual(required, ['tap_hold.tool.default_activation_ms']);
	assert.equal(
		SEQUENCES.steps({ rows: [{ keys: ['a', 'b'], writes: 'c"' }], hotstrings: ['x'] }, words),
		'<div class="scroll" role="group" tabindex="0" aria-label="learn.demos.steps.press, learn.demos.steps.writes">' +
			'<table class="steps"><thead><tr><th scope="col">learn.demos.steps.press</th><th scope="col">learn.demos.steps.writes</th></tr></thead><tbody>' +
			'<tr><td><kbd class="keys"><kbd>a</kbd><kbd>b</kbd></kbd></td><td>c&#34;</td></tr>' +
			'<tr><td><kbd class="keys"><kbd>x</kbd><kbd>&#60;</kbd></kbd></td><td>x&#38;out</td></tr>' +
			'</tbody></table></div>\n'
	);
	assert.match(SEQUENCES.steps({}, words), /<tbody><\/tbody>/);
});

test('a timeline scales its bars past the later of the delay and the last release', async () => {
	const { SEQUENCES } = await load();
	const press = (key, down, up) => ({ key, down, up });
	const line = (key, down, up, from, to, limit) =>
		`<li><span>learn.demos.timeline.press{&#34;key&#34;:&#34;${key}&#34;,&#34;down&#34;:${down},&#34;up&#34;:${up}}</span>` +
		`<span class="bar" aria-hidden="true" style="--from:${from};--to:${to};--limit:${limit}"></span></li>`;
	const figure = (lines, result) =>
		`<figure class="timeline"><ol>${lines}</ol><figcaption>learn.demos.timeline.caption{&#34;delay&#34;:200,&#34;result&#34;:&#34;${result}&#34;}</figcaption></figure>\n`;
	// The delay is 200 ms and the margin 15 %: the whole of the first is 230 ms, of the second 460.
	assert.equal(
		SEQUENCES.timeline(
			{
				cases: [
					{ presses: [press('a', 0, 23), press('b', 46, 115)], result: 'r' },
					{ presses: [press('c', 92, 400)], result: 's' }
				]
			},
			words
		),
		figure(
			line('a', 0, 23, '0.0%', '10.0%', '87.0%') + line('b', 46, 115, '20.0%', '50.0%', '87.0%'),
			'r'
		) + figure(line('c', 92, 400, '20.0%', '87.0%', '43.5%'), 's')
	);
});

test('a layer shows what its keys do over the layout, named for a reader', async () => {
	const { SEQUENCES } = await load();
	const legends = { KeyA: 'left', KeyB: 'right' };
	const [svg, label, caption] = SEQUENCES.overlay(
		{ layout: 'l', legends, caption: 'Cap' },
		{ id: 'o' }
	);
	assert.equal(svg, '<svg/>');
	assert.equal(label, 'Name of l: l:KeyA > left, l:KeyB > right');
	assert.equal(caption, 'Cap');
	assert.equal(seen.drawing.id, 'o');
	assert.equal(seen.drawing.layout, 'l');
	assert.deepEqual(seen.drawing.keys, {
		KeyA: { style: { tint: 40 } },
		KeyB: { style: { tint: 40 } }
	});
	assert.equal(seen.drawing.legend('KeyA'), 'left');
	assert.equal(seen.drawing.legend('KeyZ'), undefined);
	SEQUENCES.overlay({ layout: 'l', legends, keep: true }, { id: 'o' });
	assert.equal(seen.drawing.legend('KeyZ'), 'l:KeyZ');
	assert.equal(seen.drawing.legend('KeyB'), 'right');
});

test('the names of one key on each system and in each layout', async () => {
	const { SEQUENCES } = await load();
	const [caption, heads, rows] = SEQUENCES.codes({ code: 'KeyA', layouts: ['q', 'z'] }, words);
	assert.equal(read.at(-1), `${repoPaths.APP_ID}.shared/layouts/data/mac_keycodes.json`);
	assert.equal(caption, 'learn.demos.codes.caption{"key":"q:KeyA"}');
	assert.deepEqual(heads, ['learn.demos.codes.where', 'learn.demos.codes.name']);
	assert.deepEqual(rows, [
		['learn.demos.codes.windows', 'SC01E'],
		['learn.demos.codes.macos', '0'],
		['learn.demos.codes.linux', 'AC01'],
		['learn.demos.codes.typed{"layout":"Name of q"}', 'q:KeyA'],
		['learn.demos.codes.typed{"layout":"Name of z"}', 'z:KeyA']
	]);
	assert.throws(
		() => SEQUENCES.codes({ code: 'KeyB', layouts: ['q'] }, words),
		new Error('learn: no key code for KeyB')
	);
});

test('one key in several files, all of them or one', async () => {
	const { SEQUENCES } = await load();
	const sources = [
		{ format: 'klc', text: '<k>' },
		{ format: 'xkb', text: 'key' }
	];
	const figure = (format, text) =>
		`<figure><figcaption>learn.demos.files.${format}</figcaption><pre><code>${text}</code></pre></figure>\n`;
	assert.equal(
		SEQUENCES.files({ sources }, words),
		figure('klc', '&#60;k&#62;') + figure('xkb', 'key')
	);
	assert.equal(SEQUENCES.files({ sources, only: 'xkb' }, words), figure('xkb', 'key'));
	assert.equal(SEQUENCES.files({ sources, only: 'none' }, words), '');
});

test('a typing speed, the first character taking no time', async () => {
	const { SEQUENCES } = await load();
	const [caption, heads, rows] = SEQUENCES.speed({ characters: 101, seconds: 20 }, words);
	assert.equal(caption, 'learn.demos.speed.caption{"characters":101,"seconds":20}');
	assert.deepEqual(heads, ['learn.demos.speed.step', 'learn.demos.speed.value']);
	assert.deepEqual(rows, [
		['learn.demos.speed.timed', 'n100'],
		['learn.demos.speed.per_second', 'n51'],
		['learn.demos.speed.words{"length":5}', 'n601']
	]);
	let asked;
	SEQUENCES.speed(
		{ characters: 2, seconds: 1 },
		{ t: (key) => key, number: (value, options) => (asked = options) }
	);
	assert.deepEqual(asked, { maximumFractionDigits: 1, minimumFractionDigits: 1 });
	assert.deepEqual(Object.keys(SEQUENCES), [
		'steps',
		'timeline',
		'overlay',
		'codes',
		'files',
		'speed'
	]);
});
