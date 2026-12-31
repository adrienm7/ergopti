// tools/test/mutation/tools/build/phone_emoji_sources.test.js

/**
 * ==============================================================================
 * MODULE: Emojis Of The Phones Made Tests
 * DESCRIPTION:
 * Runs make-emoji.mjs, make-emoji-fonts.mjs and make-pictures.cjs ({ergoptia.android}/tools)
 * with strict programs: what is downloaded and how, what each drawing is asked to be,
 * and which emoji a skin tone belongs to.
 *
 * ROOT CAUSE ENCODED:
 * These files are made by hand once a year and shipped as they are. A skin tone filed
 * under another person, or a font drawn again from small points, is only seen by users.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import crypto from 'node:crypto';
import fs from 'node:fs';
import path from 'node:path';
import test from 'node:test';

import repoPaths from '../../../../lib/repo-paths.cjs';
import { load } from '../lib/load-source.js';
import { runModule, sandbox, toolOf } from './lib/phone-tools.js';
import { askedOf, watchedSharp } from './lib/watched_sharp.js';

const DATA = path.join('packages', 'features/touch-keyboard/catalog/common/emoji');
const CURL = ['--fail', '--silent', '--show-error', '--location', '--output'];
const LANGUAGES = ['fr', 'en', 'de', 'es', 'it', 'pt', 'nl'];
/** What the packages beside the annotations say: they compose the names of flags and keycaps alone. */
const COMPOSED = {
	misc: ['main/fr/characterLabels.json', { main: { fr: { characterLabels: {} } } }],
	localenames: [
		'main/fr/territories.json',
		{ main: { fr: { localeDisplayNames: { territories: {} } } } }
	],
	subdivisions: [
		'subdivisions/fr/fr.json',
		{ subdivisions: { localeDisplayNames: { subdivisions: {} } } }
	]
};
const line = (points, sign, name) => `${points} ; fully-qualified     # ${sign} E1.0 ${name}`;

/** The data of the emojis, made from this list; `annotations` are those of every language. */
async function emojis(t, list, annotations) {
	const box = sandbox(t);
	const said = { asked: [], folders: [] };
	const execFileSync = (program, args) => {
		said.asked.push([program, ...args]);
		if (program === 'curl') return void fs.writeFileSync(args.at(-2), list);
		const [, , , folder] = args;
		assert.ok(fs.statSync(folder).isDirectory(), 'tar writes in a folder that exists');
		said.folders.push(path.basename(path.dirname(folder)));
		const kind = path.basename(folder);
		if (COMPOSED[kind]) {
			const [file, value] = COMPOSED[kind];
			box.plant(path.relative(box.at(), path.join(folder, 'package', file)), value);
			return undefined;
		}
		for (const language of LANGUAGES) {
			const to = path.join(folder, 'package', kind, language);
			fs.mkdirSync(to, { recursive: true });
			const text = JSON.stringify({ [kind]: { annotations } });
			fs.writeFileSync(path.join(to, 'annotations.json'), text);
		}
		return undefined;
	};
	fs.mkdirSync(box.at(DATA), { recursive: true });
	box.plant('i18n.package/locales/fr.json', {});
	const pins = fs.readFileSync(
		repoPaths.abs('ergoptia.android', 'tools', 'make-emoji.mjs'),
		'utf8'
	);
	const digests = [...pins.matchAll(/hash: 'sha512-([^']+)'/g)].map(([, digest]) => digest);
	const createHash = () => ({
		update: () => ({
			digest: (encoding) => {
				assert.equal(encoding, 'base64', 'the digests are pinned in this encoding');
				return digests.shift();
			}
		})
	});
	const { error } = await runModule(t, toolOf('android', 'make-emoji.mjs'), {
		fakes: {
			'node:child_process': { execFileSync },
			'node:crypto': { default: { createHash } },
			'node:os': { default: { tmpdir: () => box.at() } },
			'#paths': { default: box.paths }
		}
	});
	assert.equal(error, undefined);
	const read = (name) => box.read(`${DATA}/${name}`).split('\n');
	return { ...said, box, list: read('list.txt'), words: read('words.txt') };
}
const named = (...names) => ({ default: names, tts: [names[0]] });
const PEOPLE = {
	'🧑‍🦰': named('red hair', 'tête rousse'),
	'🧑‍🦲': named('bald', 'sans cheveux')
};

test('a skin tone goes with its own person, among those that begin alike', async (t) => {
	const { list, words } = await emojis(
		t,
		[
			'# group: People',
			line('1F9D1 200D 1F9B0', '🧑‍🦰', 'person: red hair'),
			line('1F9D1 200D 1F9B2', '🧑‍🦲', 'person: bald'),
			line('1F9D1 1F3FB 200D 1F9B0', '🧑🏻‍🦰', 'person: light skin tone, red hair'),
			line('1F9D1 1F3FF 200D 1F9B2', '🧑🏿‍🦲', 'person: dark skin tone, bald')
		].join('\n'),
		PEOPLE
	);
	assert.deepEqual(list.slice(2), ['🧑‍🦰\tred hair\t🧑🏻‍🦰', '🧑‍🦲\tbald\t🧑🏿‍🦲', '']);
	// An accent in a word does not cut it.
	assert.deepEqual(words, ['red hair|tete rousse', 'bald|sans cheveux', '']);
});

test('the sources are followed where they moved, and an error page is none', async (t) => {
	const { asked, folders } = await emojis(
		t,
		`# group: People\n${line('1F9D1 200D 1F9B2', '🧑‍🦲', 'person: bald')}`,
		PEOPLE
	);
	const curls = asked.filter(([program]) => program === 'curl');
	assert.equal(curls.length, 1 + 2 + Object.keys(COMPOSED).length, 'the list and each package');
	for (const [, ...args] of curls) {
		assert.deepEqual(args.slice(0, 5), CURL);
		assert.equal(path.basename(args[5]), path.basename(args[6]), 'under its own name');
	}
	for (const folder of folders)
		assert.match(folder, /^ergopti-emoji-/, 'a folder left tells whose');
});

const sha512 = (text) => `sha512-${crypto.createHash('sha512').update(text).digest('base64')}`;
const source = (name) => ({ url: `https://host.example/${name}`, hash: sha512(name) });
const SHOWN = ['1f600', '1f60d', '1f44d', '2764', '1f431', '1f389'];
const svg = (side) =>
	`<svg xmlns="http://www.w3.org/2000/svg" width="${side}" height="${side}"><rect width="${side}" height="${side}" fill="#f00"/></svg>`;
/** The sets: one published, one of two fonts, one of an archive in lines. */
const SETS = [
	{ id: 'ready', name: 'Ready', published: source('ready.ttf') },
	{ id: 'fonts', name: 'Fonts', fonts: [source('a.ttf'), source('b.ttf')] },
	{ id: 'lines', name: 'Lines', license: 'OFL', archive: source('l.tgz') }
];
/** What the archive holds: seven drawings, with a skin tone, of three sizes in lines. */
const DRAWN = {
	...Object.fromEntries(SHOWN.map((name) => [`${name}.svg`, svg(name === '1f600' ? 40 : 400)])),
	'1f44d-1f3fc.svg': svg(192)
};

/** The fonts made in a folder that does not exist yet. */
async function fonts(t) {
	const box = sandbox(t);
	box.plant(`${DATA}/list.txt`, '# People\n👍\tthumb\t👍🏼 👍🏽\n❤️\theart\n');
	box.plant(`${DATA}/styles.json`, { sets: [] });
	const { sharp, images } = watchedSharp();
	const [calls, lists, folders] = [[], [], new Set()];
	const drawn = {};
	const python = ([command, ...args]) => {
		if (command === 'coverage') {
			lists.push(fs.readFileSync(args[0], 'utf8'));
			return '4\n';
		}
		if (command === 'extract')
			for (const name of SHOWN) fs.writeFileSync(path.join(args[0], `${name}.png`), POINT);
		if (command === 'complete') fs.writeFileSync(args[1], fs.readFileSync(args[0]));
		if (command === 'assemble') {
			drawn[path.basename(args[0])] = fs.readdirSync(args[0]).sort();
			fs.writeFileSync(args[1], Buffer.alloc(1_250_000));
		}
		return '';
	};
	const execFileSync = (program, args, options) => {
		calls.push({ program, args, options });
		if (program === 'python3') return python(args.slice(1));
		if (program === 'curl') {
			folders.add(path.basename(path.dirname(args.at(-2))));
			fs.writeFileSync(args.at(-2), path.basename(args.at(-1)));
		} else {
			assert.ok(fs.statSync(args.at(-1)).isDirectory(), 'tar writes in a folder that exists');
			for (const [name, text] of Object.entries(DRAWN))
				fs.writeFileSync(path.join(args.at(-1), name), text);
		}
		return '';
	};
	const { error, out } = await runModule(t, toolOf('android', 'make-emoji-fonts.mjs'), {
		argv: [box.at('new', 'fonts')],
		fakes: {
			'node:child_process': { execFileSync },
			'node:os': { default: { tmpdir: () => box.at(), availableParallelism: () => 3 } },
			'#paths': { default: box.paths },
			sharp: { default: sharp },
			'./emoji-font-sources.mjs': { SETS }
		}
	});
	assert.equal(error, undefined, error?.stack);
	return { box, out, images, calls, lists, folders: [...folders], drawn };
}
/** A picture of one point, small enough to write here. */
const POINT = Buffer.from(
	'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==',
	'base64'
);

test('each font is made of its own sources, by the tool beside this one', async (t) => {
	const { calls, box, lists, folders } = await fonts(t);
	const tool = repoPaths.abs('ergoptia.android', 'tools', 'emoji_font.py');
	const python = calls.filter(({ program }) => program === 'python3');
	for (const { args, options } of python) {
		assert.equal(args[0], tool);
		assert.deepEqual(options, { encoding: 'utf8' });
	}
	const [folder] = folders;
	assert.match(folder, /^emoji-fonts-/);
	const curls = calls.filter(({ program }) => program === 'curl');
	for (const { args } of curls) assert.deepEqual(args.slice(0, 5), CURL);
	const [ready, a, b, archive] = curls.map(({ args }) => args.at(-2));
	const at = (name) => box.at(folder, name);
	const target = (id) => box.at('new', 'fonts', `emojis-${id}.ttf`);
	const by = (command) =>
		python.filter(({ args }) => args[1] === command).map(({ args }) => args.slice(2));
	assert.deepEqual(by('complete'), [[ready, target('ready')]]);
	assert.deepEqual(by('extract'), [
		[at('ready-drawn'), at('sequences.txt'), target('ready')],
		[at('fonts-from'), at('sequences.txt'), a, b]
	]);
	const [tar] = calls.filter(({ program }) => program === 'tar');
	assert.deepEqual(tar.args, ['-xzf', archive, '-C', at('lines-from')]);
	assert.deepEqual(lists[0].split('\n'), ['1f44d', '1f44d-1f3fc', '1f44d-1f3fd', '2764']);
});

test('every drawing is made, a tone under its own name unless the set exchanges them', async (t) => {
	const { drawn, out, box } = await fonts(t);
	// Seven drawings for three hands: the last one goes alone.
	assert.deepEqual(
		drawn['lines-drawn'],
		Object.keys(DRAWN)
			.map((name) => name.replace('.svg', '.png'))
			.sort()
	);
	assert.equal(out[2], 'Lines: 1.3 MB, 100 % of the emojis');
	assert.deepEqual(
		box.json(`${DATA}/styles.json`).sets.map(({ share }) => share),
		[100, 100, 100]
	);
});

test('a drawing in lines is enlarged before it becomes points, one of points is not', async (t) => {
	const { images } = await fonts(t);
	const densities = {};
	for (const { input, options, steps } of images)
		if (steps.some(([name]) => name === 'resize') && String(input).includes('-from'))
			densities[path.basename(String(input))] = options.density;
	assert.deepEqual(densities, {
		// Twice the side of a drawing, which is 96 points: 192 of 40 at 72 for each inch.
		...{ '1f600.svg': 345.6, '1f44d-1f3fc.svg': 72 },
		...Object.fromEntries(
			SHOWN.slice(1)
				.map((name) => [`${name}.svg`, 72])
				.concat(SHOWN.map((name) => [`${name}.png`, undefined]))
		)
	});
	assert.deepEqual(askedOf(images, 'trim'), [], 'no margin is taken from a set that has none');
	const pngs = askedOf(images, 'png').filter(([asked]) => asked);
	assert.equal(pngs.length, SHOWN.length + Object.keys(DRAWN).length);
	for (const [asked] of pngs)
		assert.deepEqual(asked, { palette: true, quality: 90, effort: 8, compressionLevel: 9 });
	assert.deepEqual(askedOf(images, 'webp'), [
		[{ quality: 50, alphaQuality: 40, effort: 6, smartSubsample: true }]
	]);
});

/** make-pictures.cjs, whose Java leaves these files. */
async function pictures(t, names, { fresh = false } = {}) {
	const box = sandbox(t);
	if (!fresh) box.plant('site_img/phone/gone.png', 'old');
	box.plant('out/picture-classes/Old.class', 'old');
	const { sharp, images } = watchedSharp();
	const calls = [];
	const run = (program, args) => {
		calls.push([program, ...args]);
		if (program === 'java')
			for (const name of names) fs.writeFileSync(box.at('out', 'shots', name), POINT);
	};
	let done;
	const ended = new Promise((resolve) => (done = resolve));
	const said = [];
	const tell = (text) => {
		said.push(text);
		done();
	};
	load(toolOf('android', 'make-pictures.cjs'), {
		console: { log: tell },
		fakes: {
			...{ fs, sharp, '#paths': box.paths },
			'./libraries.cjs': {
				files: (use) => [`${use}.jar`],
				runTool: (main) => {
					try {
						main();
					} catch (error) {
						tell(error.message);
					}
				}
			},
			'./run-tool.cjs': { OUT: box.at('out'), run },
			'./run-tests.cjs': {
				...{ CLASSES: 'classes', WORDS: '-Dwords', PICTURES: ['tests/pictures/Scenes.java'] },
				asJar: (file) => `jar of ${file}`,
				...{ classpath: (...entries) => entries.flat().join(':'), sdkFolder: () => 'sdk' },
				describeApp: () => {
					assert.ok(!fs.existsSync(box.at('out', 'picture-classes')), 'no class of before');
				}
			}
		}
	});
	await ended;
	return { box, calls, images, said };
}

test('the pictures of the site are drawn by their own class over this build', async (t) => {
	for (const fresh of [false, true]) {
		const { box, calls, images, said } = await pictures(
			t,
			['site-a-light.png', 'site-a-dark.png'],
			{
				fresh
			}
		);
		assert.match(said[0], /^2 pictures in site_img\/phone, \d+ bytes$/);
		const here = box.at('out', 'picture-classes');
		assert.deepEqual(calls, [
			['node', repoPaths.abs('ergoptia.android', 'tools', 'build-apk.cjs'), '--test-key'],
			[
				...['javac', '-nowarn', '-encoding', 'UTF-8', '-d', here],
				...['-classpath', 'jar of test.jar:api.jar:classes'],
				...['tests/unit/Bench.java', 'tests/unit/BigBench.java', 'tests/pictures/Scenes.java']
			],
			[
				...['java', '-Drobolectric.offline=true', '-Drobolectric.dependency.dir=sdk', '-Dwords'],
				...['-cp', `${here}:classes:jar of test.jar:api.jar`],
				...['org.junit.runner.JUnitCore', 'keyboard.Scenes']
			]
		]);
		assert.deepEqual(
			askedOf(images, 'png'),
			Array(2).fill([{ palette: true, colours: 128, effort: 10, compressionLevel: 9 }])
		);
	}
});

test('one scene in one look alone is enough to stop', async (t) => {
	const { said } = await pictures(t, ['site-a-light.png']);
	assert.deepEqual(said, ['One look is missing: site-a']);
});
