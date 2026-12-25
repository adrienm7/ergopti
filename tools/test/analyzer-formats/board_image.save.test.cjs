// tools/test/analyzer-formats/board_image.save.test.cjs

/**
 * ==============================================================================
 * MODULE: Board Image Tests
 * DESCRIPTION:
 * What board/board_image.js promises: the file name it writes, where a saved
 * board goes (the app host or a browser download), what it refuses, and what
 * its two buttons show.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { load } = require('./load.cjs');
const { createDocument } = require('./dom.cjs');

const png = Uint8Array.of(137, 80, 78, 71);
const keyboard = {
	exportSvg: () => '<svg>é</svg>',
	exportPng: async () => new Blob([png])
};
const options = { words: ['My', 'board'] };

/** The board image script over a document, URLs, timers and console of its own. */
function setup() {
	const document = createDocument();
	const events = [];
	const timers = [];
	const URL = {
		createObjectURL(blob) {
			events.push(['create', blob]);
			return 'blob:1';
		},
		revokeObjectURL: (url) => events.push(['revoke', url])
	};
	const errors = [];
	const window = {
		LAYOUT_ANALYSIS_INFO: {
			t: (key, values) => (values ? `${key} ${JSON.stringify(values)}` : key)
		}
	};
	const image = load('board/board_image.js', 'LAYOUT_BOARD_IMAGE', {
		window,
		document,
		URL,
		setTimeout: (run, delay) => timers.push({ run, delay }),
		console: { error: (error) => errors.push(error) }
	});
	return { document, events, timers, errors, window, image };
}

/** The file name written from the words given. */
function assertFileNames(image) {
	// ==============================
	// ======= 1/ File name =========
	// ==============================

	for (const [words, expected] of [
		[['Ergopti +', 'heatmap'], 'ergopti-heatmap.png'],
		[['Bépo', 'Français'], 'bepo-francais.png'],
		[['  (AZERTY)  '], 'azerty.png'],
		[['ﬁ'], 'fi.png'],
		[['日本'], 'keyboard.png'],
		[[], 'keyboard.png'],
		[['a'.repeat(70)], `${'a'.repeat(60)}.png`],
		// A cut right after a word leaves no dangling dash.
		[['a'.repeat(59), 'bb'], `${'a'.repeat(59)}.png`]
	])
		assert.equal(image.fileName(words, 'png'), expected, String(words));
	assert.equal(image.fileName(['x'], 'svg'), 'x.svg');
	assert.deepStrictEqual(image.FORMATS, { png: 'image/png', svg: 'image/svg+xml' });
}

/** On the site, a browser download. */
async function assertDownload({ document, events, timers, image }) {
	// ==============================
	// ======= 2/ Saving ============
	// ==============================

	// The site: a browser download of those bytes.
	document.body.addEventListener('click', (event) => {
		const link = event.target;
		events.push(['click', link.localName, link.href, link.download, document.body.contains(link)]);
	});
	assert.deepStrictEqual(await image.save(keyboard, 'svg', options), {
		name: 'my-board.svg',
		path: null
	});
	assert.deepStrictEqual(
		events.map((event) => event[0]),
		['create', 'click']
	);
	const [[, blob], click] = events;
	assert.equal(blob.type, 'image/svg+xml');
	assert.equal(await blob.text(), '<svg>é</svg>');
	assert.deepStrictEqual(click, ['click', 'a', 'blob:1', 'my-board.svg', true]);
	assert.equal(document.body.children.length, 0, 'the link is taken away');
	// The object URL outlives the click and is freed right after.
	assert.equal(timers.length, 1);
	assert.equal(timers[0].delay, 0);
	timers[0].run();
	assert.deepStrictEqual(events.at(-1), ['revoke', 'blob:1']);
}

/** In the app the host writes; bad formats and boards are refused. */
async function assertHostSave({ events, window, image }) {
	// The app: the host writes the file and says where.
	const written = [];
	window.LAYOUT_ANALYSIS_HOST = {
		saveBinary: async (...args) => {
			written.push(args);
			return '/Downloads/my-board.png';
		}
	};
	events.length = 0;
	assert.deepStrictEqual(await image.save(keyboard, 'png', options), {
		name: 'my-board.png',
		path: '/Downloads/my-board.png'
	});
	assert.deepStrictEqual(written, [['my-board.png', png, 'image/png']]);
	assert.deepStrictEqual(events, [], 'the host saves, the browser does not');

	await assert.rejects(image.save(keyboard, 'gif', options), {
		message: 'board_image: unknown format gif'
	});
	for (const bad of [null, undefined, {}, { exportSvg: 'x' }])
		await assert.rejects(image.save(bad, 'svg', options), {
			message: 'board_image: the board is not drawn'
		});
}

/** The two buttons and what they show. */
async function assertButtons({ window, errors, image }) {
	// ==============================
	// ======= 3/ Buttons ===========
	// ==============================

	let release;
	let current = keyboard;
	window.LAYOUT_ANALYSIS_HOST = {
		saveBinary: () => new Promise((resolve) => (release = resolve))
	};
	const group = image.buttons({ id: 'cmp', keyboard: () => current, options: () => options });
	assert.equal(group.localName, 'div');
	assert.equal(group.className, 'la-image-buttons');
	assert.equal(group.getAttribute('role'), 'group');
	assert.equal(group.getAttribute('aria-label'), 'layout_analysis.image.label');
	const [label, pngButton, svgButton, status] = group.children;
	assert.equal(group.children.length, 4);
	assert.deepStrictEqual(
		[label.localName, label.className, label.textContent, label.getAttribute('aria-hidden')],
		['span', 'la-image-label', 'layout_analysis.image.label', 'true']
	);
	for (const [button, format] of [
		[pngButton, 'png'],
		[svgButton, 'svg']
	])
		assert.deepStrictEqual(
			[button.localName, button.type, button.className, button.id, button.textContent],
			['button', 'button', 'la-image-save', `cmp-${format}`, `layout_analysis.image.${format}`]
		);
	assert.deepStrictEqual([status.localName, status.className], ['output', 'la-image-status']);

	const settle = () => new Promise((resolve) => setImmediate(resolve));
	svgButton.click();
	assert.equal(svgButton.disabled, true, 'one save at a time');
	await settle();
	release('/tmp/a.svg');
	await settle();
	assert.equal(status.textContent, 'layout_analysis.image.saved_at {"path":"/tmp/a.svg"}');
	assert.equal(svgButton.disabled, false);

	delete window.LAYOUT_ANALYSIS_HOST;
	pngButton.click();
	await new Promise((resolve) => setTimeout(resolve, 10));
	assert.equal(status.textContent, 'layout_analysis.image.saved {"name":"my-board.png"}');

	current = null;
	svgButton.click();
	await settle();
	assert.equal(
		status.textContent,
		'layout_analysis.image.failed {"reason":"common.reason.unexpected"}'
	);
	assert.equal(svgButton.disabled, false, 'a failed save can be tried again');
	assert.equal(errors.length, 1);
	assert.equal(errors[0].message, 'board_image: the board is not drawn');
}

module.exports = async () => {
	const page = setup();
	assertFileNames(page.image);
	await assertDownload(page);
	await assertHostSave(page);
	await assertButtons(page);
};
