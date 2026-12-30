// tools/test/mutation/tools/modules/rename-fixups.test.js

/**
 * ==============================================================================
 * MODULE: Folder Rename Safety Tests
 * DESCRIPTION:
 * Runs rename-fixups.cjs and rename-rules.cjs ({tools}/lib/modules) on planted
 * files: what follows a renamed folder, what stops the rename, and the occurrences
 * of the old name that must stay.
 *
 * ROOT CAUSE ENCODED:
 * A rename rewrites the whole checkout. A review resealed by it stands in for a
 * person's review, and a package path it renames points at nothing on a user's
 * machine.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import crypto from 'node:crypto';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import test from 'node:test';

import siteContent from '../../../../lib/site/site-content.cjs';
import translation from '../../../../lib/modules/readme-translation.cjs';
import fixups from '../../../../lib/modules/rename-fixups.cjs';
import rules from '../../../../lib/modules/rename-rules.cjs';

const sha = (bytes) => crypto.createHash('sha256').update(bytes).digest('hex');
const moved = (rel) => rel.replace(/^old\//, 'new/');

/** A folder that holds these files, and how to read one. */
function plant(t, files) {
	const root = fs.mkdtempSync(path.join(os.tmpdir(), 'rename-'));
	t.after(() => fs.rmSync(root, { recursive: true }));
	const at = (rel) => path.join(root, rel);
	Object.entries(files).forEach(([rel, text]) => {
		fs.mkdirSync(path.dirname(at(rel)), { recursive: true });
		fs.writeFileSync(at(rel), text);
	});
	return { root, read: (rel) => fs.readFileSync(at(rel), 'utf8') };
}

test('a receipt that awaits a review stops the rename', (t) => {
	const owners = [
		{ file: 'old/a.lua', sha256: sha('reviewed') },
		{ file: 'old/b.lua', sha256: sha('another text') }
	];
	const { root } = plant(t, {
		'old/a.lua': 'reviewed',
		'old/b.lua': 'changed since',
		'receipt.json': JSON.stringify({ owners })
	});
	const check = (...sources) =>
		fixups.checkReceipts(
			root,
			['receipt.json'],
			sources.map((source) => ({ source }))
		);
	assert.equal(check('old/a.lua'), 1, 'the other file is not rewritten: its review can wait');
	assert.equal(check('old/c.lua'), 0);
	assert.throws(() => check('old/a.lua', 'old/b.lua'), {
		message: 'receipt.json: old/b.lua awaits review; review it before the rename.'
	});
});

test('a pin follows its file, and the pin of the file that holds it', (t) => {
	const holder = `first ${sha('text old')}`;
	const files = {
		'old/a.txt': 'text old',
		'old/holder.txt': holder,
		'top.txt': `second ${sha(holder)}`,
		'none.txt': `nobody ${sha('elsewhere')}`,
		'binary.bin': `\0${sha('text old')}`
	};
	const { root, read } = plant(t, files);
	const pins = fixups.hashPins(
		root,
		[{ source: 'old/a.txt', file: 'new/a.txt' }],
		[...Object.keys(files), 'deleted.txt'],
		moved
	);
	assert.deepEqual(pins, [
		{ holder: 'new/holder.txt', pinned: sha('text old'), file: 'new/a.txt' },
		{ holder: 'top.txt', pinned: sha(holder), file: 'new/holder.txt' }
	]);
	fs.renameSync(path.join(root, 'old'), path.join(root, 'new'));
	fs.writeFileSync(path.join(root, 'new/a.txt'), 'text new');
	fixups.resealPins(root, pins);
	assert.equal(read('new/holder.txt'), `first ${sha('text new')}`);
	assert.equal(read('top.txt'), `second ${sha(read('new/holder.txt'))}`);
	assert.equal(read('none.txt'), files['none.txt']);
});

test('files that pin each other are refused, not written forever', (t) => {
	const { root, read } = plant(t, { a: 'one', b: 'two' });
	const pins = [
		{ holder: 'a', pinned: 'x', file: 'b' },
		{ holder: 'b', pinned: 'y', file: 'a' }
	];
	assert.throws(() => fixups.resealPins(root, pins), { message: 'files pin each other: a, b' });
	assert.deepEqual([read('a'), read('b')], ['one', 'two']);
});

test('a derived pin takes its new value, and one not computed again stops the rename', (t) => {
	const { root, read } = plant(t, { 'new/pin.json': 'before, before', 'kept.json': 'same' });
	fixups.resealDerived(root, { 'old/pin.json': 'before' }, { 'old/pin.json': 'after' }, moved);
	assert.equal(read('new/pin.json'), 'after, after');
	assert.throws(() => fixups.resealDerived(root, { 'kept.json': 'same' }, {}, moved), {
		message: 'kept.json: its derived pin was not computed again.'
	});
	assert.equal(read('kept.json'), 'same');
});

test('a translation that was current stays current, a stale one waits for a person', (t) => {
	const english = '# Name\n\nRead old/a.\n\n## Use\n\nOpen old/b.\n';
	const mark = (text) => `<!-- translates: ${text} -->`;
	const zero = '0'.repeat(12);
	const draft = `# Nom\n\n${mark(zero)}\n\nLire.\n\n## Usage\n\n${mark(zero)}\n\nOuvrir.\n`;
	const partsOf = (text) => siteContent.readmeParts(text, 'README.md');
	const french = translation.stampReadme(partsOf(english), draft, 'README.fr.md');
	assert.notEqual(french, draft, 'the planted prints are written');
	const { root, read } = plant(t, {
		'old/README.md': english,
		'old/README.fr.md': french,
		'old/stale/README.md': english,
		'old/stale/README.fr.md': draft,
		'old/alone/README.md': english
	});
	const rewrites = ['README.md', 'stale/README.md', 'alone/README.md', 'a.lua'].map((name) => ({
		source: `old/${name}`
	}));
	assert.deepEqual(fixups.tiedTranslations(root, rewrites, moved), ['new']);
	fs.renameSync(path.join(root, 'old'), path.join(root, 'new'));
	const renamed = english.replaceAll('old/', 'new/');
	fs.writeFileSync(path.join(root, 'new/README.md'), renamed);
	fixups.restampTranslations(root, ['new']);
	assert.equal(
		read('new/README.fr.md'),
		translation.stampReadme(partsOf(renamed), french, 'README.fr.md')
	);
	assert.notEqual(read('new/README.fr.md'), french);
	assert.equal(read('new/stale/README.fr.md'), draft);
});

const MANIFEST = {
	schema: 1,
	roots: { app: 'programs/app' },
	anchors: { tree: '{app}/code/shared' }
};
const at = { root: '/checkout', manifest: MANIFEST };
const context = (data) => rules.moveContext({ anchor: 'tree', to: 'common', ...data }, at);
const line = (text, extra = {}) => ({ file: '{app}/*.lua', reason: 'why', line: text, ...extra });

test('a move that is over, unknown or badly named is refused', () => {
	assert.throws(() => context({ applied: 'abc' }), { message: 'tree was renamed by abc already.' });
	assert.throws(() => context({ anchor: 'gone' }), {
		message: 'gone is no path id of the manifest.'
	});
	for (const to of [undefined, '', 'a/b', '../x'])
		assert.throws(() => context({ to }), { message: `bad target name: ${to}` });
	assert.throws(() => context({ builds: ['{gone}/x'] }), { message: 'unknown path id "gone"' });
	for (const rule of [{ file: 'a' }, { file: 'a', reason: 'b' }, line('x', { mode: 'other' })])
		assert.throws(() => context({ keep: [rule] }), /^Error: keep rule without file, reason/);
	assert.equal(context({ anchor: 'app' }).oldName, 'app');
});

test('the checkout is renamed, the installed package and the code are not', () => {
	const move = context({
		installed: ['Resources/$'],
		builds: ['{app}/build'],
		describes: ['{app}/pack'],
		receipts: ['{app}/r.json'],
		keep: [line('KEEP')]
	});
	assert.deepEqual(move.builds, ['programs/app/build']);
	assert.deepEqual([...move.describing], ['programs/app/pack']);
	assert.deepEqual(move.receipts, ['programs/app/r.json']);
	const text = [
		'open("programs/app/shared/a")',
		'open("Resources/shared/a")',
		'open("x/shared/b") -- KEEP',
		'local shared = 1',
		'nothing here'
	].join('\n');
	const { text: now, kept } = rules.rewriteText(move, 'programs/app/a.lua', text);
	assert.deepEqual(now.split('\n'), [
		'open("programs/app/common/a")',
		'open("Resources/shared/a")',
		'open("x/shared/b") -- KEEP',
		'local shared = 1',
		'nothing here'
	]);
	assert.deepEqual(kept, [{ line: 4, kind: 'identifier', text: 'local shared = 1' }]);
	assert.deepEqual([move.installed[0].hits, move.keeps[0].hits], [1, 1]);
});

test('a file that describes a package renames only what is the checkout', () => {
	const source = 'a = "code/shared/x"\nb = "stage/shared/x"\nc = "../shared/x"\n';
	const written = (mode) => {
		const move = context({ keep: [{ file: '**', reason: 'why', mode }] });
		return [rules.rewriteText(move, 'a.py', source).text, move.keeps[0].hits];
	};
	const checkout = source.replace('code/shared', 'code/common');
	assert.deepEqual(written('package-tree'), [checkout, 2]);
	assert.deepEqual(written('package-tests'), [checkout.replace('../shared', '../common'), 1]);
	assert.deepEqual(written('as-written'), [source, 3]);
});
