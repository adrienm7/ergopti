// tools/test/mutation/tools/social-preview/render.test.js

/**
 * ==============================================================================
 * MODULE: Social Preview Renderer Mutation Suite
 * DESCRIPTION:
 * The renderer with a fake browser, fake page builder and fake file system:
 * how the picture is opened, measured, refused and written. Nothing is read
 * from or written to the repository.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import process from 'node:process';
import test from 'node:test';
import vm from 'node:vm';

import { SOURCES } from './lib/fakes.js';

const FILE = path.join(SOURCES, 'render.cjs');
const SIZE = { width: 3, height: 2 };
const PICTURE = {
	language: 'xx',
	file: '/fake/picture.png',
	source: 'the/source.png',
	size: SIZE,
	maxBytes: 8
};
const SECOND = { language: 'yy', file: '/fake/second.png', source: 'the/second.png' };
const MISFITS = path.join(SOURCES, 'misfits.js');

/**
 * Loads the renderer over fakes.
 * @param {{main?: boolean, chromium?: object, drawn?: Buffer | null, fail?: Error}} [options]
 * @returns {{api: object, log: unknown[][], exit: Promise<number>}}
 */
function load({ main = false, chromium, drawn = null, fail } = {}) {
	const log = [];
	let done;
	const exit = new Promise((resolve) => (done = resolve));
	const fakeFs = {
		existsSync: (file) => {
			log.push(['exists', file]);
			return drawn !== null;
		},
		readFileSync: (file) => {
			log.push(['read', file]);
			return drawn;
		},
		writeFileSync: (file, data) => log.push(['write', file, data.toString()])
	};
	const modules = {
		'node:fs': fakeFs,
		'node:path': path,
		'#paths': { abs: (...parts) => parts.join('/') },
		[['tools', 'site-seo', 'seo.config.json'].join('/')]: { repository: 'https://forge.test/r' },
		'./page.cjs': {
			SIZE,
			pageHtml: async (language) => {
				if (fail) throw fail;
				log.push(['html', language]);
				return '<html>';
			},
			sourceDigest: (html) => `digest of ${html}`
		},
		'./pictures.cjs': { withDigest: (png, digest) => Buffer.from(`${png}|${digest.slice(0, 1)}`) },
		'./published.cjs': {
			PICTURE,
			PICTURES: [PICTURE, SECOND],
			writePages: () => log.push(['pages'])
		},
		playwright: { chromium }
	};
	const fakeRequire = (name) => {
		assert.ok(name in modules, name);
		return modules[name];
	};
	const fakeModule = { exports: {} };
	fakeRequire.main = main ? fakeModule : undefined;
	const run = vm.compileFunction(
		fs.readFileSync(FILE, 'utf8'),
		['require', 'module', 'exports', '__dirname', 'console', 'process'],
		{ filename: FILE }
	);
	run(
		fakeRequire,
		fakeModule,
		fakeModule.exports,
		SOURCES,
		{
			log: (line) => {
				log.push(['log', line]);
			},
			error: (line) => log.push(['error', line])
		},
		{
			env: process.env,
			exit: (code) => done(code)
		}
	);
	return { api: fakeModule.exports, log, exit };
}

/**
 * A browser whose page runs its callbacks here.
 * @param {{misfits?: string[], shot?: string, faces?: number[]}} [plan]
 * @returns {{browser: object, log: unknown[][]}}
 */
function fakeBrowser({ misfits = [], shot = 'png', faces = [1, 1] } = {}) {
	const log = [];
	const run = async (callback, argument) => {
		const saved = [globalThis.document, globalThis.window];
		const asked = [...faces];
		globalThis.document = {
			fonts: {
				load: async (font) => {
					log.push(['font', font]);
					return new Array(asked.shift()).fill(0);
				},
				get ready() {
					log.push(['ready']);
					return Promise.resolve();
				}
			},
			images: new Set([{ decode: async () => log.push(['decode']) }])
		};
		globalThis.window = {
			SocialPreviewMisfits: {
				find: (margin) => {
					log.push(['margin', margin]);
					return misfits;
				}
			}
		};
		try {
			return await callback(argument);
		} finally {
			[globalThis.document, globalThis.window] = saved;
		}
	};
	const page = {
		setContent: async (html, options) => log.push(['content', html, options]),
		evaluate: run,
		addScriptTag: async (options) => log.push(['script', options]),
		screenshot: async (options) => {
			log.push(['shot', options]);
			return shot;
		},
		close: async () => log.push(['closePage'])
	};
	const browser = {
		newPage: async (options) => {
			log.push(['page', options]);
			return page;
		},
		close: async () => log.push(['closeBrowser'])
	};
	return { browser, log, page };
}

test('the browser draws every letter at its own width', async () => {
	const { api, log } = load();
	assert.deepEqual(Object.keys(api), ['findMisfits', 'launchPreview', 'openPreview', 'render']);
	const given = [];
	const browser = await api.launchPreview({
		launch: async (options) => {
			given.push(options);
			return 'browser';
		}
	});
	assert.equal(browser, 'browser');
	assert.deepEqual(given, [{ args: ['--font-render-hinting=none'] }]);
	// Loaded as a module, nothing runs
	assert.deepEqual(log, []);
});

test('a preview opens offline, waits for fonts and images, then measures', async () => {
	const { api } = load();
	const fake = fakeBrowser({ misfits: ['one'] });
	const page = await api.openPreview(fake.browser, '<h>');
	assert.equal(page, fake.page);
	assert.deepEqual(fake.log, [
		['page', { viewport: SIZE, deviceScaleFactor: 1, offline: true }],
		['content', '<h>', { waitUntil: 'load' }],
		['font', "800 1rem 'Inter Variable'"],
		['font', "italic 800 1rem 'Inter Variable'"],
		['ready'],
		['decode'],
		['script', { path: MISFITS }]
	]);
	assert.deepEqual(await api.findMisfits(page), ['one']);
	assert.deepEqual(fake.log.at(-1), ['margin', 0.05]);
});

test('a font that did not load is refused', async () => {
	const { api } = load();
	for (const faces of [
		[0, 1],
		[1, 0]
	])
		await assert.rejects(api.openPreview(fakeBrowser({ faces }).browser, ''), {
			message: 'a font of the picture did not load'
		});
});

test('render takes the picture, carries the digest and closes the page', async () => {
	const { api } = load();
	// Eight bytes: the most its reader accepts
	const fake = fakeBrowser({ shot: 'pngpng' });
	assert.equal((await api.render(fake.browser)).toString(), 'pngpng|d');
	assert.deepEqual(fake.log.slice(-3), [
		['margin', 0.05],
		['shot', { type: 'png' }],
		['closePage']
	]);
});

test('a picture that does not fit or weighs too much is refused', async () => {
	const { api } = load();
	const misfit = fakeBrowser({ misfits: ['a', 'b'] });
	await assert.rejects(api.render(misfit.browser), {
		message: 'the picture does not fit:\n  a\n  b'
	});
	assert.deepEqual(misfit.log.at(-1), ['closePage']);
	const heavy = fakeBrowser({ shot: 'pngpngp' });
	await assert.rejects(api.render(heavy.browser), {
		message: 'the picture weighs 9 bytes, more than 8'
	});
	assert.deepEqual(heavy.log.at(-1), ['closePage']);
});

const OK = ['log', '[OK] the/source.png: 3 x 2, 5 bytes.'];
const SECOND_OK = ['log', '[OK] the/second.png: 3 x 2, 5 bytes.'];
const UPLOAD = [
	'log',
	`[TO DO] The picture changed. Once it is merged, upload it to GitHub by hand:
  file: /fake/picture.png
  page: https://forge.test/r/settings (General, Social preview, Edit)`
];

/** Runs the script's own entry and waits for the browser to close. */
async function runMain(drawn) {
	const fake = fakeBrowser();
	let closed;
	const end = new Promise((resolve) => (closed = resolve));
	fake.browser.close = async () => closed();
	const launched = [];
	const chromium = {
		launch: async (options) => {
			launched.push(options);
			return fake.browser;
		}
	};
	const { log } = load({ main: true, chromium, drawn });
	await end;
	assert.deepEqual(launched, [{ args: ['--font-render-hinting=none'] }]);
	return log;
}

test('run as a script, a first picture is written with its pages and the upload reminder', async () => {
	assert.deepEqual(await runMain(null), [
		['html', 'xx'],
		['html', 'yy'],
		['exists', PICTURE.file],
		['write', PICTURE.file, 'png|d'],
		OK,
		['write', SECOND.file, 'png|d'],
		SECOND_OK,
		['pages'],
		UPLOAD
	]);
});

test('an unchanged picture asks for no upload, a changed one does', async () => {
	const same = await runMain(Buffer.from('png|d'));
	assert.deepEqual(same.slice(-2), [SECOND_OK, ['pages']]);
	assert.ok(same.some(([did, file]) => did === 'read' && file === PICTURE.file));
	const other = await runMain(Buffer.from('old'));
	assert.deepEqual(other.slice(-2), [['pages'], UPLOAD]);
});

test('a failure prints its message and exits 1', async () => {
	const fake = fakeBrowser();
	const chromium = { launch: async () => fake.browser };
	const { log, exit } = load({ main: true, chromium, fail: new Error('broken') });
	assert.equal(await exit, 1);
	assert.deepEqual(log, [['error', 'broken']]);
	assert.deepEqual(fake.log, [['closeBrowser']]);
});
