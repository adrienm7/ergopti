// tools/test/outside_lots/pages/import_parts.test.cjs

/**
 * ==============================================================================
 * MODULE: Import Parts Test
 * DESCRIPTION:
 * How the files, the names and the rich text of another program are read, what the
 * import dialog is made of, and what a remap becomes.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { test } = require('node:test');
const { pageScripts, plain } = require('../support/page_scripts.cjs');
const { entries, node } = require('../support/page_nodes.cjs');

/** Parts of the import, with what they ask of the others. */
function imports(files, parts = {}) {
	pageScripts(
		files.map((name) => `hotstring_import/${name}.js`),
		{ HOTSTRING_IMPORT_PARTS: parts }
	);
	return parts;
}

/** The import dialog's shared parts, on a document of its own. */
function wizard(more = {}) {
	const nodes = {};
	const document = {
		createElement: (tag) => Object.assign(node(tag), more.element),
		getElementById: (id) => (nodes[id] ??= node(id)),
		...more.document
	};
	const parts = pageScripts(['hotstring_import/wizard/page.js'], {
		document,
		navigator: more.navigator ?? {},
		HotstringEditorPort: {
			t: (key) => ({ one: 'a {x} b {x} {y}', 'import.copy_failed': 'failed' })[key]
		}
	})('HOTSTRING_IMPORT_WIZARD_PARTS');
	return { parts, nodes, document };
}

test('a category becomes a name of its own, a trigger one that is free', () => {
	const { foldName, sectionId, freeTrigger } = imports(['plan/names']);
	assert.equal(foldName('  Éte -- 2024! '), 'ete 2024');
	assert.deepEqual([foldName(''), foldName(null)], ['', '']);
	const taken = new Set(['mail']);
	const ids = ['Mail Pro', 'mail', 'Mail', '★', '★', 'a b c'].map((name) => sectionId(name, taken));
	assert.deepEqual(ids, ['mail_pro', 'mail_2', 'mail_3', 'imported', 'imported_2', 'a_b_c']);
	assert.ok(ids.every((id) => taken.has(id)));
	assert.equal(freeTrigger('x', new Set(['x', 'x2', 'x3'])), 'x4');
	assert.equal(freeTrigger('x', new Set()), 'x2');
});

test('a source is its files, or the ones of its only archive', () => {
	let decoded = 0;
	const archive = {
		'b/one.TXT': [1],
		'__MACOSX/b': [2],
		'b/': [],
		'a.tar.gz': [3],
		'c.md': [6],
		'.hidden': [4]
	};
	const parts = imports(['readers/files'], {
		isZip: (bytes) => bytes[0] === 'zip',
		deps: { zip: () => ({ unzipSync: () => archive }) },
		decodeText: (bytes) => {
			decoded += 1;
			return { text: `text ${bytes}`, replaced: bytes[0] === 4 };
		}
	});
	const of = (entries) => {
		const { name, files } = parts.makeSource('Mine', entries);
		assert.equal(name, 'Mine');
		return files;
	};
	const zip = { path: 'all.zip', bytes: ['zip'] };
	const files = of([zip]);
	assert.deepEqual(
		plain(files.map(({ path, name, extension, bytes }) => [path, name, extension, bytes])),
		[
			['.hidden', '.hidden', '', [4]],
			['a.tar.gz', 'a.tar.gz', 'gz', [3]],
			['b/one.TXT', 'one.TXT', 'txt', [1]],
			['c.md', 'c.md', 'md', [6]]
		]
	);
	assert.equal(decoded, 0, 'nothing is read before it is asked for');
	assert.deepEqual([files[0].text, files[0].replaced, files[0].text], ['text 4', true, 'text 4']);
	assert.deepEqual([files[2].replaced, files[2].text, decoded], [false, 'text 1', 2]);
	assert.deepEqual(plain(of([zip, { path: 'x', bytes: [5] }]).map(({ path }) => path)), [
		'all.zip',
		'x'
	]);
	assert.deepEqual(plain(of([])), []);
});

test('rich text becomes the text a hotstring types', () => {
	let asked;
	const { htmlToText } = imports(['readers/html'], {
		decodeEntities: (text, options) => {
			asked = plain(options);
			return text.replaceAll('&lt;', '<');
		}
	});
	for (const [html, text] of [
		['<p>one</p><p>two</p>', 'one\ntwo'],
		['one<br>two<BR />three', 'one\ntwo\nthree'],
		['<div>a</div><h1>b</h1><h7>c</h7><table><tr><td>d</td></tr></table>e', 'a\nb\ncd\ne'],
		['<ul><li class="x">one</li><li>two</li></ul>', '• one\n• two'],
		['<link rel="x">kept', 'kept'],
		['<a href="https://x">words <b>here</b></a>', 'words here (https://x)'],
		["<A title='t' HREF = 'https://x'> https://x </A>", 'https://x'],
		['<a href="https://x"> <img> </a>', 'https://x'],
		['<abbr href="x">y</abbr>', 'y'],
		['<style>\nx{}\n</style><script>1</script>a<head><title>t</title></head>', 'a'],
		['a<br><br><br><br>b', 'a\n\nb'],
		['<br><br>a<br>', 'a'],
		['&lt;b> stays', '<b> stays']
	])
		assert.equal(htmlToText(html), text, html);
	assert.deepEqual(asked, { nbsp: '\u00a0' });
});

test('the import dialog builds its elements and fills its words', () => {
	const { parts, nodes } = wizard();
	const { state, t, el, rowKey, button, announce } = parts;
	assert.deepEqual(
		[state.sources, state.unread, state.planned, state.lastImport, state.built].map(plain),
		[[], [], null, null, false]
	);
	assert.deepEqual([state.renamed.size, state.excluded.size], [0, 0]);
	assert.deepEqual(
		[parts.MODAL_ID, parts.CHOOSE_FILES_ID],
		['import-modal', 'import-choose-files']
	);
	assert.equal(rowKey(2, { where: 'w', trigger: 't' }), '2\u0000w\u0000t');
	assert.equal(t('one', { x: 1, y: '{x}' }), 'a 1 b 1 {x}');
	assert.equal(t('one'), 'a {x} b {x} {y}');
	assert.throws(() => t('none'), { message: 'hotstring import: missing locale key none' });
	const click = () => {};
	const made = el(
		'div',
		{
			text: 'words',
			on: { click },
			className: 'c',
			hidden: true,
			title: 'T',
			a: null,
			b: undefined,
			c: false,
			d: 0
		},
		['one', null, 'two']
	);
	assert.equal(made.tag, 'div');
	assert.deepEqual([made.text, made.className], ['words', 'c']);
	assert.deepEqual(made.attributes, { hidden: '', title: 'T', d: 0 });
	assert.deepEqual([made.children, made.listeners.click], [['one', 'two'], click]);
	assert.deepEqual(el('p', {}).children, []);
	const small = button('Go', click);
	assert.deepEqual(
		[small.tag, small.attributes, small.className, small.text, small.listeners.click],
		['button', { type: 'button' }, 'btn btn-sm btn-s', 'Go', click]
	);
	const big = button('Go', click, { className: 'btn', id: 'x' });
	assert.deepEqual([big.className, big.attributes.id], ['btn', 'x']);
	announce('said');
	assert.equal(nodes['import-status'].text, 'said');
});

test('a copy goes through the clipboard, else through a selected field', async () => {
	const copied = [];
	const good = wizard({
		navigator: { clipboard: { writeText: async (text) => void copied.push(text) } }
	});
	await good.parts.copy('mine', 'done');
	assert.deepEqual([copied, good.nodes['import-status'].text], [['mine'], 'done']);
	for (const works of [true, false]) {
		const did = [];
		const { parts, nodes } = wizard({
			element: {
				select() {
					did.push(['select', this.value]);
				},
				remove: () => did.push(['remove'])
			},
			document: {
				activeElement: works ? { focus: () => did.push(['focus']) } : null,
				execCommand(name) {
					did.push([name]);
					return works;
				}
			}
		});
		await parts.copy('mine', 'done');
		assert.deepEqual(did, [
			['select', 'mine'],
			['copy'],
			['remove'],
			...(works ? [['focus']] : [])
		]);
		assert.equal(nodes['import-status'].text, works ? 'done' : 'failed');
		const [field] = nodes['import-modal'].children;
		assert.deepEqual(
			[field.tag, field.className, field.attributes],
			['textarea', 'theme-sr-only', { 'aria-hidden': 'true' }]
		);
	}
});

test('a remap becomes a setting of ours, or says why not', () => {
	const parts = {
		KEY_TAP_ACTIONS: { escape: 'tap_escape', other: 'unknown' },
		REASON: { LAYER_NOT_AVAILABLE: 'layer', HOLD_NOT_AVAILABLE: 'hold' }
	};
	pageScripts(['remap_import/core/settings.js'], { REMAP_IMPORT_PARTS: parts });
	const catalog = {
		actions: new Set(['tap_escape', 'copy']),
		layers: new Set(['nav']),
		modifiers: new Set(['ctrl', 'shift', 'alt'])
	};
	const tap = (key, action) => parts.tapAction({ key, tap: action }, catalog);
	assert.equal(tap('caps', 'caps'), '');
	assert.equal(tap('caps', 'escape'), 'tap_escape');
	assert.equal(tap('caps', 'other'), undefined);
	assert.equal(tap('caps', 'copy'), 'copy');
	assert.equal(tap('caps', 'none'), 'none');
	const hold = (value) => plain(parts.holdSetting(value, catalog));
	assert.deepEqual(hold(null), { setting: { hold_modifier: '' } });
	assert.deepEqual(hold({ layer: 'nav' }), { setting: { hold_layer: 'nav' } });
	assert.deepEqual(hold({ layer: '' }), { reason: 'layer' });
	for (const odd of [{}, { modifiers: [] }, { modifiers: ['ctrl', 'hyper'] }])
		assert.deepEqual(hold(odd), { reason: 'hold' });
	assert.deepEqual(hold({ modifiers: ['alt', 'ctrl'] }), {
		setting: { hold_modifier: 'ctrl+alt' }
	});
});
