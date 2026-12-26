// tools/test/tools-codegen/t-z/video-captions.test.cjs

/**
 * ==============================================================================
 * MODULE: Film Captions Generator Behaviour Tests
 * DESCRIPTION:
 * Checks the cue timing and timestamps directly, then runs the command over a
 * fixture film in a disposable tree for its files, check mode and refusals.
 * ==============================================================================
 */

'use strict';

const { expand: repoPath } = require('#paths');
const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const { REPO, repoPaths, withTree, runScript, read, put } = require('../helpers/script-tree.cjs');

const SCRIPT = `${repoPath('{tools.codegen}')}/site/codegen-video-captions.cjs`;
const { cues, timestamp } = require(path.join(REPO, SCRIPT));
const products = require(path.join(REPO, `${repoPath('{tools.lib}')}/product/products.cjs`));

const TIMELINE = repoPaths.rel('video', 'catalog', 'common', 'timeline.json');
const captionsOf = (folder) =>
	repoPaths.rel('video', 'catalog', 'languages', folder, 'captions.json');
const VTT = (code) => path.posix.join(repoPaths.rel('site_media'), 'film', `captions.${code}.vtt`);
const TRANSCRIPT = path.posix.join(
	repoPaths.rel('site'),
	'content/data/_generated/film-captions.json'
);
const OUTPUTS = [VTT('en'), VTT('fr'), TRANSCRIPT];

// ==========================================
// ==========================================
// ======= 1/ Timing =======================
// ==========================================
// ==========================================

test('a frame is written as hours, minutes, seconds and milliseconds', () => {
	for (const [frame, fps, expected] of [
		[0, 30, '00:00:00.000'],
		[1, 30, '00:00:00.033'],
		[2, 30, '00:00:00.067'],
		[1799, 30, '00:00:59.967'],
		[1800, 30, '00:01:00.000'],
		[108000, 30, '01:00:00.000'],
		[108000 + 1800 * 61 + 45, 30, '02:01:01.500'],
		[36000000, 1000, '10:00:00.000']
	])
		assert.equal(timestamp(frame, fps), expected, String(frame));
});

test('each film scene ends where the next starts, one transition early; the last runs out', () => {
	const timeline = {
		fps: 10,
		transitionFrames: 4,
		scenes: [
			{ id: 'a', seconds: 2 },
			{ id: 'skipped', seconds: 9, film: false },
			{ id: 'b', seconds: 1.26, film: true },
			{ id: 'c', seconds: 3 }
		]
	};
	assert.deepEqual(cues(timeline), [
		{ id: 'a', start: 0, end: 16 },
		{ id: 'b', start: 16, end: 25 },
		{ id: 'c', start: 25, end: 55 }
	]);
});

// ==========================================
// ==========================================
// ======= 2/ Command ======================
// ==========================================
// ==========================================

const timeline = {
	fps: 30,
	transitionFrames: 15,
	scenes: [
		{ id: 'intro', seconds: 2 },
		{ id: 'still', seconds: 5, film: false },
		{ id: 'end', seconds: 61 }
	]
};
const english = { intro: 'Meet {@app}.', end: 'Bye' };
const french = { end: 'Salut', intro: 'Voici {@app}.' };

const tree = (en = english, fr = french) => ({
	copy: [SCRIPT, `${repoPath('{tools.lib}')}/product/products.cjs`, 'manifest/products.json'],
	files: {
		[TIMELINE]: JSON.stringify(timeline),
		[captionsOf('english')]: JSON.stringify({ captions: en }),
		[captionsOf('french')]: JSON.stringify({ captions: fr })
	}
});

const app = products.name('app', 'display');
const vtt = (first, second) =>
	`WEBVTT\n\n00:00:00.000 --> 00:00:01.500\n${first}\n\n00:00:01.500 --> 00:01:02.500\n${second}\n`;

test('the run writes a WebVTT file per language and the transcript in film order', () => {
	withTree(tree(), (root) => {
		const run = runScript(root, SCRIPT);
		assert.equal(run.status, 0, run.stderr);
		assert.equal(run.stdout, 'film captions: wrote 3 file(s)\n');
		assert.equal(read(root, VTT('en')), vtt(`Meet ${app}.`, 'Bye'));
		assert.equal(read(root, VTT('fr')), vtt(`Voici ${app}.`, 'Salut'));
		assert.equal(
			read(root, TRANSCRIPT),
			`${JSON.stringify({ en: [`Meet ${app}.`, 'Bye'], fr: [`Voici ${app}.`, 'Salut'] }, null, '\t')}\n`
		);
	});
});

test('--check writes nothing and lists the stale or missing files', () => {
	withTree(tree(), (root) => {
		const missing = runScript(root, SCRIPT, ['--check']);
		assert.equal(missing.status, 1);
		assert.equal(missing.stderr, `Stale film captions: ${OUTPUTS.join(', ')}; run npm run gen.\n`);
		for (const rel of OUTPUTS) assert.ok(!fs.existsSync(path.join(root, rel)), rel);

		runScript(root, SCRIPT);
		const current = runScript(root, SCRIPT, ['--check']);
		assert.equal(current.status, 0, current.stderr);
		assert.equal(current.stdout, 'film captions: up to date\n');

		put(root, VTT('fr'), 'WEBVTT\n');
		const stale = runScript(root, SCRIPT, ['--check']);
		assert.equal(stale.status, 1);
		assert.equal(stale.stderr, `Stale film captions: ${VTT('fr')}; run npm run gen.\n`);
		assert.equal(stale.stdout, '');
		assert.equal(read(root, VTT('fr')), 'WEBVTT\n');
	});
});

for (const [name, en, fr, message] of [
	[
		'a film scene without caption',
		{ end: 'Bye' },
		french,
		'english captions: missing intro; for no film scene none'
	],
	[
		'two blank or non-text captions',
		english,
		{ intro: '  ', end: 3 },
		'french captions: missing intro, end; for no film scene none'
	],
	[
		'captions for no film scene',
		{ ...english, still: 'x', gone: 'y' },
		french,
		'english captions: missing none; for no film scene still, gone'
	],
	[
		'an unknown product placeholder',
		english,
		{ ...french, end: '{@nope}' },
		'Unknown product placeholder {@nope}.'
	]
]) {
	test(`${name} stops the run and writes nothing`, () => {
		withTree(tree(en, fr), (root) => {
			const run = runScript(root, SCRIPT);
			assert.notEqual(run.status, 0);
			assert.ok(run.stderr.includes(message), run.stderr);
			for (const rel of OUTPUTS) assert.ok(!fs.existsSync(path.join(root, rel)), rel);
		});
	});
}

test('requiring the module reads and writes nothing', () => {
	withTree(
		{ copy: [SCRIPT, `${repoPath('{tools.lib}')}/product/products.cjs`, 'manifest/products.json'] },
		(root) => {
			put(root, 'load.cjs', `require('./${SCRIPT}');\n`);
			const run = runScript(root, 'load.cjs');
			assert.equal(run.status, 0, run.stderr);
			assert.equal(run.stdout, '');
		}
	);
});
