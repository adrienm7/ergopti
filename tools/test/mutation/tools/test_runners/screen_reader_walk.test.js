// tools/test/mutation/tools/test_runners/screen_reader_walk.test.js

/**
 * ==============================================================================
 * MODULE: The Screen Reader Walk Of One Page
 * DESCRIPTION:
 * How far each walk goes, what it compares, and which live-region texts a page
 * owes to its reader: a text shown while its region was rendered, and no other.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import { EventEmitter } from 'node:events';
import path from 'node:path';
import test from 'node:test';
import { REPO, tool } from '../lib/load-source.js';
import { smallDocument, smallPage, smallReader, walk } from './lib/walked_pages.js';

const SNAPSHOT = ['- main:', '  - heading "One" [level=1]', '  - heading "Two" [level=2]'].join(
	'\n'
);
const button = (name) => ({ role: 'button', name });

test('a page said as it is written has no problem', async () => {
	const reader = smallReader();
	reader.says = {
		heading: [['One', 'heading 1'], ['Two', 'heading 2'], ['no more headings']],
		landmark: [['main content'], ['no more landmarks']],
		tab: [['Save', 'button'], ['Close', 'button'], ['nothing']]
	};
	const page = smallPage({ snapshot: SNAPSHOT, controls: [button('Save'), button('Close')] });
	const { walkTarget } = walk({ reader });
	const { spoken, problems, outline, heard } = await walkTarget(reader, page, {});
	assert.deepEqual(problems, { headings: [], landmarks: [], controls: [], live: [] });
	assert.equal(spoken, 5 + 2 + 5);
	assert.deepEqual([outline.headings.length, outline.landmarks.length], [2, 1]);
	assert.deepEqual(heard, {
		headings: ['One, heading 1', 'Two, heading 2'],
		landmarks: ['main content'],
		controls: ['button Save ← Save | button', 'button Close ← Close | button'],
		live: [],
		ends: { headings: 'no more headings', landmarks: 'no more landmarks' }
	});
	assert.deepEqual(reader.asked, [
		'top',
		'heading',
		'heading',
		'heading',
		'top',
		'landmark',
		'landmark',
		'top',
		'tab',
		'tab',
		'tab'
	]);
});

test('what the reader leaves out or says wrong is a problem of its check', async () => {
	const reader = smallReader();
	reader.says = { heading: [['One', 'heading 1']], landmark: [], tab: [['Save'], ['x', 'button']] };
	const page = smallPage({ snapshot: SNAPSHOT, controls: [button('Save'), button('Close')] });
	const { problems, heard } = await walk({ reader }).walkTarget(reader, page, {});
	assert.deepEqual(problems, {
		headings: ['not announced in order: heading level 2 « Two »'],
		landmarks: ['not announced in order: main'],
		controls: ['button Save: no role word for button', 'button Close: not its name « Close »'],
		live: []
	});
	assert.deepEqual(heard.ends, { headings: 'silence', landmarks: 'silence' });
});

test('a reader without a landmark command is not asked for one', async () => {
	const reader = smallReader({ landmarks: false });
	const { problems, heard } = await walk({ reader }).walkTarget(
		reader,
		smallPage({ snapshot: SNAPSHOT }),
		{}
	);
	assert.deepEqual(
		[problems.landmarks, heard.landmarks, 'landmarks' in heard.ends],
		[[], [], false]
	);
	assert.ok(!reader.asked.includes('landmark'));
});

test('a walk goes twice as far as the page and its frames hold, and four more', async () => {
	let said = 0;
	const reader = smallReader();
	reader.says = { heading: () => [`${said++}`], landmark: () => [`${said++}`] };
	const frame = '- navigation "a"\n- heading "x" [level=1]\n- heading "y" [level=1]\n- region "z"';
	await walk({ reader }).walkTarget(
		reader,
		smallPage({ snapshot: SNAPSHOT, frames: [frame, frame] }),
		{}
	);
	const count = (name) => reader.asked.filter((one) => one === name).length;
	assert.deepEqual([count('heading'), count('landmark')], [2 * (2 + 4) + 4, 2 * (1 + 4) + 4]);
});

test('twelve Tab stops are heard, a control met again once', async () => {
	const reader = smallReader();
	reader.says = { tab: () => ['wrong'] };
	const controls = Array.from({ length: 20 }, (_, at) => button(at < 3 ? 'same' : `b${at}`));
	const { problems, heard } = await walk({ reader }).walkTarget(
		reader,
		smallPage({ controls }),
		{}
	);
	assert.equal(reader.asked.filter((one) => one === 'tab').length, 12);
	assert.equal(heard.controls.length, 10);
	assert.equal(problems.controls.length, 10);
	const link = await walk({ reader }).walkTarget(
		reader,
		smallPage({ controls: [button('x'), { role: 'link', name: 'x' }] }),
		{}
	);
	assert.equal(link.heard.controls.length, 2, 'another role is another control');
});

/** Runs a live state whose steps change a document. */
async function live(steps, { name = 'orca', says = [], prepare = () => {} } = {}) {
	const dom = smallDocument();
	const regions = prepare(dom) ?? {};
	const reader = smallReader({ name });
	reader.says = { live: () => says };
	const page = smallPage({ dom });
	const { liveTarget } = walk({ reader, dom });
	const result = await liveTarget(reader, page, {
		enter: async (on, speech) => steps(dom, regions, { on, speech, page })
	});
	return { ...result, dom };
}

test('a text a shown region receives is owed, and one said is no problem', async () => {
	const steps = (dom, { status }, { on, speech, page }) => {
		assert.equal(on, page);
		assert.equal(typeof speech.settle, 'function');
		const [observer] = dom.observers;
		assert.deepEqual(observer.watched, [
			'the body',
			{ subtree: true, childList: true, characterData: true, attributes: true }
		]);
		dom.change([status, { textContent: ' Two  results\n' }]);
	};
	const prepare = (dom) => ({ status: dom.region('s', { role: 'status', text: '' }) });
	const said = await live(steps, { prepare, says: ['before', 'Two', 'results'] });
	assert.deepEqual(
		[said.texts, said.said, said.problems],
		[['Two results'], ['before', 'Two', 'results'], []]
	);
	assert.equal(said.dom.observers.size, 0, 'the watch ends with the state');
	const selector =
		'[aria-live]:not([aria-live="off"]), [role="status"], [role="alert"], [role="log"], output';
	assert.ok(said.dom.selectors.length >= 2 && said.dom.selectors.every((one) => one === selector));
	const silent = await live(steps, { prepare });
	assert.deepEqual(silent.problems, ['live region not said: « Two results »']);
});

test('only the last text of a region is owed', async () => {
	const { texts } = await live(
		(dom, { status }) => {
			dom.change([status, { textContent: 'one' }]);
			dom.change([status, { textContent: 'two' }]);
		},
		{ prepare: (dom) => ({ status: dom.region('s') }) }
	);
	assert.deepEqual(texts, ['two']);
});

for (const [what, first, edits] of [
	['whose text did not change', { text: 'kept' }, [{ shown: true }]],
	['that was emptied', { text: 'old' }, [{ textContent: ' ' }]],
	['filled while hidden, then shown', { shown: false }, [{ textContent: 'x' }, { shown: true }]],
	['filled while inert, then freed', { inert: true }, [{ textContent: 'x' }, { inert: false }]]
])
	test(`a region ${what} owes nothing`, async () => {
		const { texts, problems } = await live(
			(dom, { status }) => edits.forEach((edit) => dom.change([status, edit])),
			{ name: 'dry', prepare: (dom) => ({ status: dom.region('s', first) }) }
		);
		assert.deepEqual([texts, problems], [[], []]);
	});

const appears = (role) => (dom, regions) =>
	dom.change([regions.late, { textContent: 'Saved', shown: true, role }]);

test('a polite region shown with its text is a problem of the page, told by the tree walk', async () => {
	const prepare = (role) => (dom) => ({ late: dom.region('l', { role, shown: false }) });
	const says = ['Saved'];
	const polite = await live(appears(), { name: 'dry', prepare: prepare('status'), says });
	assert.deepEqual(polite.problems, ['live region shown with its text: « Saved »']);
	const alert = await live(appears(), { name: 'dry', prepare: prepare('alert'), says });
	assert.deepEqual(alert.problems, [], 'an alert is said by its own event');
	const real = await live(appears(), { name: 'nvda', prepare: prepare('status'), says });
	assert.deepEqual([real.texts, real.problems], [['Saved'], []]);
	const created = await live(
		(dom) => dom.change([dom.region('new', { role: 'status' }), { textContent: 'New' }]),
		{ name: 'dry', says: ['New'] }
	);
	assert.deepEqual(created.problems, ['live region shown with its text: « New »']);
	const kept = await live((dom, { status }) => dom.change([status, { textContent: 'Next' }]), {
		...{ name: 'dry', says: ['Next'] },
		prepare: (dom) => ({ status: dom.region('s', { role: 'status', text: 'x' }) })
	});
	assert.deepEqual(kept.problems, []);
});

/** Runs the Windows probe, whose process ends as told. */
async function native({ code = 0, says = ['Autocorrection, ça va'], fails, stderr = '' }) {
	const calls = [];
	const reader = smallReader();
	reader.says = { live: () => says };
	const { nativeLiveRegion } = walk({
		reader,
		spawn(...given) {
			calls.push(given);
			const child = new EventEmitter();
			child.stderr = new EventEmitter();
			setImmediate(() => {
				if (fails) return child.emit('error', fails);
				if (stderr) child.stderr.emit('data', stderr);
				return child.emit('exit', code);
			});
			return child;
		}
	});
	return { problems: await nativeLiveRegion(reader, 'C:/ahk.exe'), calls };
}

test('the live region of the Windows driver is asked for through its own probe', async () => {
	const { problems, calls } = await native({});
	const probe = path.join(REPO, tool('test', 'screen-reader', 'windows-live-region.ahk'));
	assert.deepEqual(calls, [
		[
			'C:/ahk.exe',
			['/ErrorStdOut', probe, 'Autocorrection, ça va'],
			{ stdio: ['ignore', 'ignore', 'pipe'] }
		]
	]);
	assert.deepEqual(problems, []);
	assert.deepEqual((await native({ says: ['other'] })).problems, [
		'live region not said: « Autocorrection, ça va »'
	]);
	assert.deepEqual((await native({ code: 4 })).problems, [
		'Windows reports no screen reader running: the driver would announce nothing'
	]);
	await assert.rejects(native({ code: 2, stderr: 'why' }), {
		message: 'The live-region probe failed (exit 2): why'
	});
	await assert.rejects(native({ fails: new Error('ENOENT') }), /ENOENT/);
});

test('a window opens on the fake host, at its size, and reaches no other address', async () => {
	const manifest = { apps: { menu: { width: 300, height: 200 } } };
	const world = walk({ manifest, platform: 'win32' });
	const filled = [];
	const host = () => 'answer';
	const target = {
		id: 'menu',
		bridge: 'b',
		host,
		ready: '#ready',
		seed: { script: 'seed', arg: 5 },
		fill: async (page) => filled.push(page)
	};
	const { context, page } = await world.openWindow(world.browser, 'http://o', target);
	assert.deepEqual(
		[context.options, context.timeout],
		[{ viewport: { width: 300, height: 200 }, reducedMotion: 'reduce' }, 30000]
	);
	assert.deepEqual(page.scripts, [
		['the fake host', { bridge: 'b', family: 'windows', locale: 'en', host: host.toString() }],
		['seed', 5]
	]);
	assert.match(page.went[0], /^http:\/\/o\/\w+\/common\/ui\/menu\/index\.html$/);
	assert.deepEqual([filled, page.waited], [[page], [['#ready', { state: 'visible' }]]]);
	const [[outside, refuse]] = context.routed;
	assert.deepEqual(
		['http://o/x', 'http://other/x', 'http://o2/x'].map((href) => outside({ href })),
		[false, true, true]
	);
	const aborted = [];
	refuse({ abort: () => aborted.push(1) });
	assert.equal(aborted.length, 1);
	const plain = walk({ manifest });
	const opened = await plain.openWindow(plain.browser, 'http://o', {
		id: 'menu',
		size: { width: 1, height: 2 },
		ready: 'x'
	});
	assert.deepEqual(opened.context.options.viewport, { width: 1, height: 2 });
	assert.deepEqual(opened.page.scripts, [
		['the fake host', { bridge: undefined, family: 'webkit', locale: 'en', host: null }]
	]);
});

test('a page opens alone on its own origin', async () => {
	const world = walk();
	const { context, page } = await world.openPage(world.browser, 'http://127.0.0.1:9/a/', 'main');
	assert.deepEqual(
		[context.options, context.timeout],
		[{ viewport: { width: 1280, height: 900 }, reducedMotion: 'reduce' }, 30000]
	);
	assert.deepEqual(
		[page.went, page.waited],
		[['http://127.0.0.1:9/a/', { waitUntil: 'load' }], [['main', { state: 'visible' }]]]
	);
	const [[outside, refuse]] = context.routed;
	assert.deepEqual(
		['http://127.0.0.1:9/b', 'http://127.0.0.1:91/b'].map((href) => outside({ href })),
		[false, true]
	);
	let aborted = 0;
	refuse({ abort: () => (aborted += 1) });
	assert.equal(aborted, 1);
});
