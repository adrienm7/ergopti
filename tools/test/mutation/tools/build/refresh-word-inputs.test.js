// tools/test/mutation/tools/build/refresh-word-inputs.test.js

/**
 * ==============================================================================
 * MODULE: Word Inputs Refresh Tests
 * DESCRIPTION:
 * refresh-word-inputs.cjs over a planted context_sources.json and origins the
 * test serves: a moved origin gets a new copy and a new record, an unchanged one
 * keeps its record, and a failure rewrites nothing.
 *
 * ROOT CAUSE ENCODED:
 * The German and Dutch noun lists come from a branch that moves and a file
 * replaced each week; the build reads our copy of them, which a release must be
 * able to refresh in one command, its pins those of the text it copied.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import crypto from 'node:crypto';
import fs from 'node:fs';
import { createRequire } from 'node:module';
import path from 'node:path';
import test from 'node:test';
import zlib from 'node:zlib';

import refresher from '../../../../build/refresh-word-inputs.cjs';
import repoPaths from '../../../../lib/repo-paths.cjs';

const { tmpTree } = createRequire(import.meta.url)('./lib/tmp-tree.cjs');

const sha256 = (text) => crypto.createHash('sha256').update(text).digest('hex');
const OLD = 'Haus,das\n';
const ORIGIN = 'https://origin.invalid/nouns.csv';
const released = (tag, asset) =>
	repoPaths.manifest.release_download.replace('{tag}', tag).replace('{asset}', asset);
const RETRIEVED =
	'2026-12-30, from its origin, a branch that moves; copied unchanged into the release word-inputs-2026-12';

/** A sources document with one language whose nouns are copied from an origin. */
const planted = () => ({
	description: 'planted',
	languages: [
		{
			language: 'de',
			inputs: [
				{
					file: 'corpus.txt',
					url: 'https://fixed.invalid/corpus.txt',
					bytes: 1,
					sha256: sha256('x')
				}
			],
			nouns: {
				file: `german-nouns-${sha256(OLD).slice(0, 8)}.csv`,
				url: released('word-inputs-2026-12', 'old.csv.gz'),
				origin: ORIGIN,
				bytes: OLD.length,
				sha256: sha256(OLD),
				licence: 'CC BY-SA 4.0',
				retrieved: RETRIEVED,
				reader: 'german-nouns'
			}
		}
	]
});

/** A world: its sources file, the folder of the copies, and the origins served. */
function world(t, served) {
	const dir = tmpTree(t, 'refresh-inputs-', {
		'sources.json': `${JSON.stringify(planted(), null, '\t')}\n`
	});
	const asked = [];
	const fetchFn = async (url) => {
		asked.push(url);
		return url in served ? new Response(served[url]) : new Response('gone', { status: 404 });
	};
	const run = (options = {}) =>
		refresher.refresh({
			sources: path.join(dir, 'sources.json'),
			folder: path.join(dir, 'copies'),
			tag: 'word-inputs-2027-01',
			today: '2027-01-01',
			fetchFn,
			...options
		});
	const sources = () => fs.readFileSync(path.join(dir, 'sources.json'), 'utf8');
	return { dir, asked, run, sources };
}

test('a moved origin is copied again, named by its digest, and its record pins the new text', async (t) => {
	const text = 'Haus,das\nFrau,die\n';
	const w = world(t, { [ORIGIN]: text });
	const assets = await w.run();
	const name = `german-nouns-${sha256(text).slice(0, 8)}.csv`;
	assert.deepEqual(assets, [path.join(w.dir, 'copies', `${name}.gz`)]);
	assert.equal(
		zlib.gunzipSync(fs.readFileSync(assets[0])).toString('utf8'),
		text,
		'the asset is the text, compressed'
	);
	assert.equal(
		fs.readFileSync(path.join(w.dir, 'copies', name), 'utf8'),
		text,
		'kept as the build reads it'
	);
	const nouns = JSON.parse(w.sources()).languages[0].nouns;
	assert.deepEqual(nouns, {
		...planted().languages[0].nouns,
		file: name,
		url: released('word-inputs-2027-01', `${name}.gz`),
		bytes: Buffer.byteLength(text),
		sha256: sha256(text),
		retrieved: RETRIEVED.replace('2026-12-30', '2027-01-01').replace(
			'word-inputs-2026-12',
			'word-inputs-2027-01'
		)
	});
	assert.deepEqual(
		w.asked,
		[ORIGIN],
		'only the origin is fetched: the inputs of fixed addresses stay'
	);
});

test('an origin that did not change keeps its record, and nothing is to publish', async (t) => {
	const w = world(t, { [ORIGIN]: OLD });
	const before = w.sources();
	assert.deepEqual(await w.run(), []);
	assert.equal(w.sources(), before);
});

test('an origin that fails, or a wrong tag or day, rewrites nothing', async (t) => {
	const w = world(t, {});
	const before = w.sources();
	await assert.rejects(w.run(), new RegExp(`${ORIGIN}: HTTP 404`));
	await assert.rejects(
		w.run({ tag: 'inputs-2027' }),
		/inputs-2027: not the tag of a release of word inputs/
	);
	await assert.rejects(w.run({ today: 'today' }), /today: not a day/);
	assert.equal(w.sources(), before);
});

test('the command line needs a folder and the day, and the tag is the month of the day', () => {
	assert.throws(() => refresher.options([]), /usage: --into <folder> --day YYYY-MM-DD/);
	assert.throws(
		() => refresher.options(['--into', 'x']),
		/usage: --into <folder> --day YYYY-MM-DD/
	);
	assert.throws(() => refresher.options(['--into']), /--into needs a value/);
	const day = ['--into', 'x', '--day', '2027-01-01'];
	assert.equal(refresher.options(day).tag, 'word-inputs-2027-01');
	assert.equal(
		refresher.options([...day, '--tag', 'word-inputs-2027-02']).tag,
		'word-inputs-2027-02'
	);
});
