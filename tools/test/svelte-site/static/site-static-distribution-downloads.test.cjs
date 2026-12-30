// tools/test/svelte-site/static/site-static-distribution-downloads.test.cjs

/**
 * ==============================================================================
 * MODULE: Site Linux Distribution And Download Sizes Test
 * DESCRIPTION:
 * Behavior of the page scripts distribution.js and downloads.js.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { Element, plain, settle, run, check } = require('../support/site-static-page.cjs');

/** Run distribution.js with a given root state and processor hints. */
async function distribution({ dataset = {}, userAgentData, refuse = false } = {}) {
	const root = new Element('html', { dataset: { ...dataset } });
	const list = new Element('select', { value: 'untouched', selectedOptions: [] });
	const status = new Element('p', { dataset: { shown: 'Shown for %.' }, text: 'before' });
	const document = new Element('document', { documentElement: root })
		.on('.distribution select', list)
		.on('.distribution + [role=status]', status);
	const stored = [];
	const store = (call) => {
		if (refuse) throw new Error('refused');
		stored.push(call);
	};
	const script = run('distribution.js', {
		document,
		navigator: { userAgentData },
		localStorage: {
			setItem: (...args) => store(['set', ...args]),
			removeItem: (...args) => store(['remove', ...args])
		}
	});
	await script.done;
	return { root, list, status, stored };
}

/** Processor hints answering `value`, noting what was asked. */
const hinting = (value, asked = []) => ({
	async getHighEntropyValues(names) {
		asked.push(plain(names));
		return value;
	}
});

/** Run downloads.js against a release answer. */
async function downloads(respond, files) {
	const list = new Element('ul', {
		dataset: { release: 'https://api.test/latest', locale: 'en-US' }
	});
	const buttons = files.map(
		(value) => new Element('a', { dataset: { files: value }, href: 'fallback', text: 'Get' })
	);
	for (const button of buttons) {
		button.children = ['Get'];
	}
	const document = new Element('document', {
		createElement: (tag) => new Element(tag)
	})
		.on('[data-release]', list)
		.on('[data-files]', ...buttons);
	const requests = [];
	const script = run('downloads.js', {
		document,
		fetch: async (url, options) => {
			requests.push([url, plain(options)]);
			return respond();
		}
	});
	await script.done;
	return { buttons, requests };
}

const asset = (name, size) => ({ name, size, browser_download_url: `https://dl.test/${name}` });

/** The distribution chosen and the processor. */
async function checksDistribution() {
	// The list is set to the distribution the head's script kept, else to none.
	assert.equal((await distribution({ dataset: { distribution: 'fedora' } })).list.value, 'fedora');
	const fresh = await distribution();
	assert.equal(fresh.list.value, '');
	assert.equal(fresh.root.dataset.system, undefined);

	fresh.list.value = 'arch';
	fresh.list.selectedOptions = [{ textContent: 'Arch Linux' }];
	await fresh.list.emit('change');
	assert.equal(fresh.root.dataset.distribution, 'arch');
	assert.equal(fresh.status.textContent, 'Shown for Arch Linux.');
	assert.deepEqual(plain(fresh.stored), [['set', 'ergopti-distribution', 'arch']]);
	fresh.list.value = '';
	await fresh.list.emit('change');
	assert.equal(fresh.root.dataset.distribution, '');
	assert.equal(fresh.status.textContent, '');
	assert.deepEqual(plain(fresh.stored[1]), ['remove', 'ergopti-distribution']);

	const refused = await distribution({ refuse: true });
	refused.list.value = 'nix';
	refused.list.selectedOptions = [{ textContent: 'NixOS' }];
	await refused.list.emit('change');
	assert.equal(refused.status.textContent, 'Shown for NixOS.');

	const linux = { system: 'linux' };
	const system = async (options) => (await distribution(options)).root.dataset.system;
	const asked = [];
	const arm = hinting({ architecture: 'arm' }, asked);
	assert.equal(await system({ dataset: linux, userAgentData: arm }), 'arm');
	assert.deepEqual(asked, [['architecture']]);
	const x86 = hinting({ architecture: 'x86' });
	assert.equal(await system({ dataset: linux, userAgentData: x86 }), 'linux');
	const suffix = hinting({ architecture: 'xarm' });
	assert.equal(await system({ dataset: linux, userAgentData: suffix }), 'linux');
	assert.equal(await system({ dataset: { system: 'mac' }, userAgentData: arm }), 'mac');
	assert.equal(await system({ dataset: linux, userAgentData: hinting({}) }), 'linux');
	assert.equal(await system({ dataset: linux, userAgentData: hinting(undefined) }), 'linux');
	assert.equal(await system({ dataset: linux, userAgentData: {} }), 'linux');
	assert.equal(await system({ dataset: linux }), 'linux');
}

/** The sizes and addresses of the download buttons. */
async function checksDownloadSizes() {
	// Download sizes.
	const assets = [
		asset('App-old.dmg', 2e6),
		asset('App.pkg', 1e6),
		asset('small.zip', 999999),
		asset('tiny.txt', 1500),
		asset('big.exe', 1549000)
	];
	const found = await downloads(
		() => ({ ok: true, json: async () => ({ assets }) }),
		['.pkg .dmg', '.msi .dmg', '.zip', '.txt', '.exe', '.deb']
	);
	assert.deepEqual(found.requests, [
		['https://api.test/latest', { headers: { accept: 'application/vnd.github+json' } }]
	]);
	const shown = found.buttons.map((button) => [
		button.href,
		button.children.length === 1 ? null : button.children[2].textContent
	]);
	assert.deepEqual(shown, [
		['https://dl.test/App.pkg', '1 MB'],
		['https://dl.test/App-old.dmg', '2 MB'],
		['https://dl.test/small.zip', '1,000 kB'],
		['https://dl.test/tiny.txt', '2 kB'],
		['https://dl.test/big.exe', '1.5 MB'],
		['fallback', null]
	]);
	const [button] = found.buttons;
	assert.equal(button.children[0], 'Get');
	assert.equal(button.children[1], ' ');
	assert.equal(button.children[2].tagName, 'SPAN');
	assert.equal(button.children[2].className, 'size');

	// A button whose file the release lacks leaves the ones after it their own.
	const lacking = await downloads(
		() => ({ ok: true, json: async () => ({ assets }) }),
		['.deb', '.pkg']
	);
	assert.deepEqual(
		lacking.buttons.map((each) => each.href),
		['fallback', 'https://dl.test/App.pkg']
	);

	// A name is matched by its end, not its start.
	const ends = await downloads(
		() => ({ ok: true, json: async () => ({ assets: [asset('a.zip.sig', 10)] }) }),
		['.zip', 'a.zip']
	);
	assert.deepEqual(
		ends.buttons.map((each) => each.href),
		['fallback', 'fallback']
	);

	for (const respond of [
		() => ({ ok: false, json: async () => ({ assets }) }),
		() => {
			throw new Error('offline');
		}
	]) {
		const silent = await downloads(respond, ['.pkg']);
		assert.equal(silent.buttons[0].href, 'fallback');
		assert.equal(silent.buttons[0].children.length, 1);
	}
	await settle();
}

/** The releases list asked for a file the stable release does not carry. */
const NEWEST = 'https://api.test/releases';

/** Run downloads.js over a stable release and a releases list, each with one optional button. */
async function optional(stable, releases, ...after) {
	const list = new Element('p', {
		dataset: { release: 'https://api.test/latest', locale: 'en-US' }
	});
	const button = new Element('a', {
		dataset: { files: '.apk', releases: NEWEST, found: 'Download', missing: 'None yet' },
		href: 'fallback',
		text: 'See files',
		removeAttribute(name) {
			delete this[name];
		}
	});
	const document = new Element('document', { createElement: (tag) => new Element(tag) })
		.on('[data-release]', list)
		.on('[data-files]', button, ...after);
	const requests = [];
	const script = run('downloads.js', {
		document,
		fetch: async (url, options) => {
			requests.push([url, plain(options)]);
			const found = url === NEWEST ? releases : stable;
			return { ok: found !== null, json: async () => found };
		}
	});
	await script.done;
	return { button, urls: requests.map(([url]) => url), requests };
}

/** The button's own words, then what was appended to them. */
const said = (button) => [
	button.text,
	...button.children.map((child) => (typeof child === 'string' ? child : child.textContent))
];

/** A file not every release carries: the stable one first, else the newest that has it. */
async function checksOptionalFile() {
	const release = (...assets) => ({ assets });
	const stable = release(asset('a.apk', 3e6));
	const here = await optional(stable, []);
	assert.deepEqual(here.urls, ['https://api.test/latest']);
	assert.equal(here.button.href, 'https://dl.test/a.apk');
	assert.deepEqual(said(here.button), ['Download', ' ', '3 MB']);

	const lacking = release(asset('other.exe', 1));
	const older = await optional(lacking, [
		release(asset('x.zip', 1)),
		release(asset('new.apk', 2e6)),
		release(asset('old.apk', 1e6))
	]);
	assert.deepEqual(older.urls, ['https://api.test/latest', NEWEST]);
	assert.deepEqual(older.requests[1][1], { headers: { accept: 'application/vnd.github+json' } });
	assert.equal(older.button.href, 'https://dl.test/new.apk');
	assert.deepEqual(said(older.button), ['Download', ' ', '2 MB']);

	// A release that holds only the fonts of the emojis, the newest there is, gives no application.
	const fonts = await optional(lacking, [
		release(asset('emojis-noto3d.ttf', 17e6), asset('styles-license.txt', 6e3)),
		release(asset('app.apk', 2e6))
	]);
	assert.equal(fonts.button.href, 'https://dl.test/app.apk');

	const none = await optional(lacking, [release(), release(asset('x.zip', 1))]);
	assert.equal(none.button.textContent, 'None yet');
	assert.equal('href' in none.button, false);

	// The site itself names no list: it offers stable files alone, and asks for nothing more.
	const button = new Element('a', {
		dataset: { files: '.ipa', found: 'Download', missing: 'None yet' },
		href: 'fallback',
		removeAttribute(name) {
			delete this[name];
		}
	});
	const alone = await optional(stable, [], button);
	assert.deepEqual(alone.urls, ['https://api.test/latest']);
	assert.deepEqual([button.textContent, 'href' in button], ['None yet', false]);

	// The second form of a file shows once a release has it, and stays unseen until then.
	const second = () =>
		new Element('a', { dataset: { files: '-offline.apk', releases: NEWEST, pending: '' } });
	const [shown, unseen] = [second(), second()];
	await optional(lacking, [release(asset('a-offline.apk', 5e6))], shown);
	assert.equal('pending' in shown.dataset, false);
	assert.equal(shown.href, 'https://dl.test/a-offline.apk');
	await optional(lacking, [stable], unseen);
	assert.equal('pending' in unseen.dataset, true);

	// A refused list of releases leaves that button alone, and the ones after it are still filled.
	const next = new Element('a', { dataset: { files: '.exe' }, href: 'fallback' });
	const refused = await optional(lacking, null, next);
	assert.equal(next.href, 'https://dl.test/other.exe');
	assert.equal(refused.button.textContent, 'See files');
	assert.equal(refused.button.href, 'fallback');
}

check(async () => {
	await checksOptionalFile();
	await checksDistribution();
	await checksDownloadSizes();
});
