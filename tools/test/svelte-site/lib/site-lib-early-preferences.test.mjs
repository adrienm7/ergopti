// tools/test/svelte-site/lib/site-lib-early-preferences.test.mjs

/**
 * ==============================================================================
 * MODULE: Site Library — Head Script And Visitor System
 * DESCRIPTION:
 * Runs the inline script of the pages' head against a fake document, navigator
 * and storage, and reads the visitor's system from real-shaped user agents.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import { createRequire } from 'node:module';
import vm from 'node:vm';

import { load, run, test } from '../support/site-lib-loader.mjs';

const { withMutant } = createRequire(import.meta.url)('../../support/mutant-sandbox.cjs');
const early = await load('js/earlyPreferences.js');
const visitor = await load('js/visitorSystem.js');

const WINDOWS = 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) Firefox/130.0';
const UBUNTU = 'Mozilla/5.0 (X11; Ubuntu; Linux x86_64) Firefox/130.0';

/** What a page answers of its main pointer. */
const screen = (pointer) => (query) => ({ matches: query === `(pointer: ${pointer})` });

/** The root element after the head's script ran. */
function boot({ agent = WINDOWS, stored = {}, refuse = false, touch = 0, pointer = 'fine' } = {}) {
	const attributes = {};
	const root = { dataset: {}, setAttribute: (name, value) => (attributes[name] = value) };
	const sandbox = withMutant({
		document: { documentElement: root },
		navigator: { userAgent: agent, maxTouchPoints: touch },
		window: { matchMedia: screen(pointer) },
		localStorage: {
			getItem(key) {
				if (refuse) throw new Error('refused');
				return Object.hasOwn(stored, key) ? stored[key] : null;
			}
		}
	});
	// The page runs the functions' own text; instrumented, that text calls
	// Stryker's helpers, which live in the module and not in the page.
	sandbox.stryMutAct_9fa48 = (id) => sandbox.__stryker__?.activeMutant === id;
	sandbox.stryCov_9fa48 = () => {};
	const element = early.earlyPreferencesScript();
	assert.ok(element.startsWith('<script>'));
	assert.ok(element.endsWith('</script>'));
	vm.runInContext(element.slice('<script>'.length, -'</script>'.length), vm.createContext(sandbox));
	return { data: { ...root.dataset }, attributes };
}

const BARE = { script: '', system: 'windows', distribution: '' };

test('the constants are the ones the settings script writes', () => {
	assert.equal(early.READING_STORAGE_KEY, 'ergopti-a11y-preferences');
	assert.equal(early.READING_ATTRIBUTE, 'data-a11y-');
});

test('nothing kept: only the script mark, the system and the distribution', () => {
	assert.deepEqual(boot(), { data: BARE, attributes: {} });
	assert.deepEqual(boot({ agent: UBUNTU }).data, {
		script: '',
		system: 'linux',
		distribution: 'ubuntu'
	});
});

test('a tablet that says it is on Linux is told by the finger, its main pointer', () => {
	const agent = 'Mozilla/5.0 (X11; Linux x86_64)';
	assert.equal(boot({ agent, touch: 5, pointer: 'coarse' }).data.system, 'android');
	assert.equal(boot({ agent, touch: 10 }).data.system, 'linux');
});

test('a kept light or dark theme is put on the root, any other is not', () => {
	for (const theme of ['light', 'dark'])
		assert.deepEqual(boot({ stored: { 'ergopti.studio.theme': theme } }).data, { ...BARE, theme });
	assert.deepEqual(boot({ stored: { 'ergopti.studio.theme': 'system' } }).data, BARE);
});

test('the reading settings become attributes', () => {
	const stored = { 'ergopti-a11y-preferences': '{"font":"legible","size":"2"}' };
	assert.deepEqual(boot({ stored }).attributes, {
		'data-a11y-font': 'legible',
		'data-a11y-size': '2'
	});
});

test("the visitor's own distribution wins over the browser's", () => {
	const stored = { 'ergopti-distribution': 'fedora' };
	assert.equal(boot({ agent: UBUNTU, stored }).data.distribution, 'fedora');
});

test('a browser that refuses storage, or a damaged entry, keeps the default look', () => {
	assert.deepEqual(boot({ refuse: true }), { data: BARE, attributes: {} });
	const stored = { 'ergopti-a11y-preferences': '{', 'ergopti.studio.theme': 'dark' };
	assert.deepEqual(boot({ stored }).data, { ...BARE, theme: 'dark' });
});

test('the answers and the storage key', () => {
	assert.deepEqual(visitor.VISITOR_SYSTEMS, [
		'windows',
		'macos',
		'linux',
		'android',
		'ios',
		'arm',
		'phone'
	]);
	assert.ok(Object.isFrozen(visitor.VISITOR_SYSTEMS));
	assert.equal(visitor.DISTRIBUTION_STORAGE_KEY, 'ergopti-distribution');
});

test('phones: the hint, or any mobile word in the agent', () => {
	const system = visitor.visitorSystem;
	assert.equal(system({ userAgent: WINDOWS, userAgentData: { mobile: true } }), 'phone');
	assert.equal(system({ userAgent: WINDOWS, userAgentData: { mobile: false } }), 'windows');
	assert.equal(system({ userAgent: 'Linux Android Mobile' }), 'android');
	assert.equal(system({ userAgent: 'Linux Mobile' }), 'phone');
	for (const word of ['iPhone', 'iPad', 'iPod'])
		assert.equal(system({ userAgent: `Linux ${word}` }), 'ios', word);
	assert.equal(system({ userAgent: 'x', userAgentData: { mobile: true, platform: 'iOS' } }), 'ios');
});

test('a Mac with a touch screen is an iPad', () => {
	const agent = 'Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7)';
	assert.equal(visitor.visitorSystem({ userAgent: agent }), 'macos');
	assert.equal(visitor.visitorSystem({ userAgent: agent, maxTouchPoints: 0 }), 'macos');
	assert.equal(visitor.visitorSystem({ userAgent: agent, maxTouchPoints: 1 }), 'macos');
	assert.equal(visitor.visitorSystem({ userAgent: agent, maxTouchPoints: 2 }), 'ios');
});

test('systems without a version give no answer, even when they say Linux', () => {
	for (const word of ['CrOS', 'Tizen', 'Web0S', 'SMART-TV', 'BSD'])
		assert.equal(visitor.visitorSystem({ userAgent: `X11; Linux; ${word}` }), '', word);
	assert.equal(visitor.visitorSystem({ userAgent: 'something else' }), '');
});

test('Linux on an ARM processor, named by the agent or the platform, has no file', () => {
	const system = (browser) => visitor.visitorSystem(browser, screen('fine'));
	assert.equal(system({ userAgent: 'X11; Linux x86_64' }), 'linux');
	assert.equal(system({ userAgent: 'X11; Linux x86_64', platform: 'Linux x86_64' }), 'linux');
	assert.equal(system({ userAgent: 'X11; Linux aarch64' }), 'arm');
	assert.equal(system({ userAgent: 'X11; Linux ARMv7' }), 'arm');
	assert.equal(system({ userAgent: 'X11; Linux', platform: 'Linux armv7l' }), 'arm');
	assert.equal(system({ userAgent: 'X11; Linux', platform: 'aarch64' }), 'arm');
});

test('Android under the name of Linux: a finger first, or the name Chrome gives it', () => {
	const agent = { userAgent: 'X11; Linux x86_64', platform: 'Linux armv81' };
	const of = (touch, pointer, platform = agent.platform) =>
		visitor.visitorSystem({ ...agent, platform, maxTouchPoints: touch }, screen(pointer));
	assert.equal(of(2, 'fine'), 'android');
	assert.equal(of(1, 'fine'), 'arm');
	assert.equal(of(2, 'coarse', 'Linux aarch64'), 'android');
	assert.equal(of(1, 'coarse', 'Linux x86_64'), 'linux');
	assert.equal(of(2, 'fine', 'Linux x86_64'), 'linux');
});

test('a distribution is named only by a Linux browser that says it', () => {
	const named = visitor.visitorDistribution;
	for (const name of ['Ubuntu', 'Fedora', 'Debian'])
		assert.equal(named({ userAgent: `X11; ${name}; Linux` }), name.toLowerCase());
	assert.equal(named({ userAgent: 'X11; Linux x86_64' }), '');
	assert.equal(named({ userAgent: 'Ubuntu on Windows' }), '');
});

await run('site-lib-early-preferences');

test('each device is known, whatever version of a page it asks for', () => {
	const linux = 'Mozilla/5.0 (X11; Linux x86_64) AppleWebKit/537.36 Chrome/143.0.0.0 Safari/537.36';
	const mac =
		'Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 Safari/605.1.15';
	const firefox = 'Mozilla/5.0 (X11; Linux x86_64; rv:145.0) Gecko/20100101 Firefox/145.0';
	const finger = { maxTouchPoints: 5 };
	const hints = (platform, mobile = false) => ({ userAgentData: { platform, mobile } });
	const cases = [
		[
			'an Android tablet',
			'android',
			{ userAgent: 'Linux; Android 14; SM-X710', ...finger },
			'coarse'
		],
		['… in computer mode', 'android', { userAgent: linux, ...finger }, 'coarse'],
		[
			'… in computer mode, with a mouse',
			'android',
			{ userAgent: linux, platform: 'Linux armv81', ...finger }
		],
		[
			'… in computer mode in Firefox, with a keyboard',
			'android',
			{ userAgent: firefox, platform: 'Linux aarch64', ...finger }
		],
		[
			'an ARM Linux laptop with a touch screen, in Firefox',
			'arm',
			{ userAgent: firefox.replace('x86_64', 'aarch64'), platform: 'Linux aarch64', ...finger }
		],
		[
			'a Linux laptop with a touch screen, in Firefox',
			'linux',
			{ userAgent: firefox, platform: 'Linux x86_64', ...finger }
		],
		[
			'an ARM Linux computer in Firefox, whose processor its text denies, without a touch screen',
			'arm',
			{ userAgent: firefox, platform: 'Linux aarch64', maxTouchPoints: 0 }
		],
		['… that its hints name', 'android', { userAgent: linux, ...hints('Android') }],
		[
			'a Linux laptop with a touch screen',
			'linux',
			{ userAgent: linux, platform: 'Linux x86_64', ...finger, ...hints('Linux') }
		],
		[
			'a Linux computer',
			'linux',
			{ userAgent: linux, platform: 'Linux x86_64', maxTouchPoints: 0 }
		],
		['an iPad', 'ios', { userAgent: 'iPad; CPU OS 17_5 like Mac OS X', ...finger }, 'coarse'],
		['… in computer mode', 'ios', { userAgent: mac, platform: 'MacIntel', ...finger }, 'coarse'],
		['a Mac', 'macos', { userAgent: mac, platform: 'MacIntel', maxTouchPoints: 0 }],
		[
			'a Windows laptop with a touch screen',
			'windows',
			{ userAgent: WINDOWS, maxTouchPoints: 10 },
			'coarse'
		]
	];
	for (const [name, system, browser, pointer = 'fine'] of cases)
		assert.equal(visitor.visitorSystem(browser, screen(pointer)), system, name);
});
