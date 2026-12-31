// tools/test/mutation/tools/build/phone-pictures.test.js

/**
 * ==============================================================================
 * MODULE: Pictures Of The Phone Keyboard Tests
 * DESCRIPTION:
 * Runs make-pictures.cjs and store-pictures.cjs ({ergoptia.android}/tools) with
 * scripted programs: which pictures reach the site and the store, and what stops them.
 *
 * ROOT CAUSE ENCODED:
 * The site shows each scene in a light and a dark look. A run that drew half of
 * them must stop before it empties the folder of the pictures already there.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import test from 'node:test';
import { setTimeout as wait } from 'node:timers/promises';

import sharp from 'sharp';

import repoPaths from '../../../../lib/repo-paths.cjs';
import { fakeProcess, load } from '../lib/load-source.js';
import { sandbox, toolOf } from './lib/phone-tools.js';

const SITE = 'site_img/phone';
/** One picture with a text in its field, one without, and two languages: every step, at a small part of the time. */
const STORE = JSON.parse(
	fs.readFileSync(repoPaths.abs('ergoptia.android', 'data', 'store-pictures.json'), 'utf8')
);
const FEW = {
	pictures: [true, false].map((full) =>
		STORE.pictures.find(({ written }) => Boolean(written) === full)
	),
	banner: Object.fromEntries(Object.entries(STORE.banner).slice(0, 2))
};

/** Waits for a tool that nothing returns: it has ended once it said something. */
async function ended(done) {
	for (let i = 0; i < 2000; i++) {
		if (done()) return;
		await wait(5);
	}
	throw new Error('the tool said nothing');
}

const CLASSES_DRAWN = ['Scenes', 'Themes'].map((name) => `tests/pictures/${name}.java`);

/** make-pictures.cjs, whose java draws these files. */
async function pictures(t, names) {
	const box = sandbox(t);
	const point = await sharp({
		create: { width: 2, height: 2, channels: 3, background: '#0a0b0c' }
	})
		.png()
		.toBuffer();
	box.plant(`${SITE}/gone-light.png`, 'old');
	box.plant('out/shots/site-gone-light.png', 'old');
	const calls = [];
	const run = (program, args) => {
		calls.push([program, ...args]);
		if (program === 'java') for (const name of names) box.plant(`out/shots/${name}`, point);
	};
	let wrong;
	const { console: said } = load(toolOf('android', 'make-pictures.cjs'), {
		fakes: {
			...{ fs, '#paths': box.paths },
			'./libraries.cjs': {
				files: (use) => [`${use}.jar`],
				// The real one tells the error and sets the exit code.
				runTool: (main) => {
					try {
						main();
					} catch (error) {
						wrong = error;
					}
				}
			},
			'./run-tool.cjs': { OUT: box.at('out'), run },
			'./run-tests.cjs': {
				...{
					CLASSES: 'classes',
					PLACES: ['-Dwords'],
					asJar: (file) => file,
					PICTURES: CLASSES_DRAWN
				},
				...{ classpath: (...entries) => entries.flat().join(':'), sdkFolder: () => 'sdk' },
				describeApp: (folder) => calls.push(['describe', folder])
			}
		}
	});
	await ended(() => wrong || said.out.length > 0);
	return { box, calls, said, error: wrong, shown: fs.readdirSync(box.at(SITE)).sort() };
}

test('each scene goes to the site in both looks, in place of all that was there', async (t) => {
	const drawn = ['site-page-light.png', 'site-page-dark.png', 'other.png'];
	const { box, calls, said, shown, error } = await pictures(t, drawn);
	assert.equal(error, undefined);
	assert.deepEqual(shown, ['page-dark.png', 'page-light.png']);
	assert.equal((await sharp(box.at(SITE, 'page-dark.png')).metadata()).width, 2);
	const bytes = shown.reduce((all, name) => all + fs.statSync(box.at(SITE, name)).size, 0);
	assert.deepEqual(said.out, [`2 pictures in ${SITE}, ${bytes} bytes`]);
	assert.deepEqual(
		calls.map(([program]) => program),
		['node', 'describe', 'javac', 'java']
	);
	assert.equal(calls[0][2], '--test-key');
	assert.ok(calls[3].includes('-Drobolectric.dependency.dir=sdk'));
	assert.deepEqual(calls[3].slice(-2), ['keyboard.Scenes', 'keyboard.Themes']);
	const compiled = calls[2].slice(-4).map((file) => path.basename(file, '.java'));
	assert.deepEqual(compiled, ['Bench', 'BigBench', 'Scenes', 'Themes']);
});

test('a scene without one of its looks, or no scene, leaves the site as it was', async (t) => {
	const half = await pictures(t, ['site-page-light.png', 'site-list-dark.png']);
	assert.equal(half.error.message, 'One look is missing: site-list, site-page');
	assert.deepEqual(half.shown, ['gone-light.png']);
	const none = await pictures(t, ['other.png']);
	assert.equal(none.error.message, 'tests/pictures drew nothing for the site');
	assert.deepEqual(none.shown, ['gone-light.png']);
});

/** store-pictures.cjs, which writes in a sandbox and reads the pictures of the checkout. */
async function store(t, writeFileSync) {
	const box = sandbox(t);
	box.plant('data/store-pictures.json', FEW);
	const abs = (id, ...parts) =>
		['out', 'data'].includes(parts[0]) ? box.at(...parts) : repoPaths.abs(id, ...parts);
	const loaded = load(toolOf('android', 'store-pictures.cjs'), {
		main: true,
		process: fakeProcess(),
		fakes: {
			fs: { ...fs, writeFileSync: writeFileSync ?? fs.writeFileSync },
			'#paths': { abs }
		}
	});
	const { console: said, process } = loaded;
	await ended(() => said.lines.length > 0);
	return { box, said, process, exports: loaded.exports };
}

test('the store gets an icon, a banner and every picture in each language', async (t) => {
	const { box, said, exports, process } = await store(t);
	const { ICON, BANNER, PHONE } = exports;
	const languages = Object.keys(FEW.banner);
	assert.equal(process.exitCode, undefined);
	assert.deepEqual(said.out, ['2 pictures, an icon and a banner in 2 languages']);
	assert.deepEqual(fs.readdirSync(box.at('out', 'store')).sort(), languages.sort());
	const size = async (language, name) => {
		const { width, height } = await sharp(box.at('out', 'store', language, name)).metadata();
		return { width, height };
	};
	for (const language of languages) {
		assert.deepEqual(await size(language, 'icon.png'), { width: ICON, height: ICON });
		assert.deepEqual(await size(language, 'banner.png'), BANNER);
		for (const name of ['phone-1.png', 'phone-2.png'])
			assert.deepEqual(await size(language, name), PHONE);
	}
});

test('pictures of the store that cannot be written end in error', async (t) => {
	const { said, process } = await store(t, () => {
		throw new Error('disk full');
	});
	assert.equal(process.exitCode, 1);
	assert.match(said.err[0], /disk full/);
	assert.deepEqual(said.out, []);
});
