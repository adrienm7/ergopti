// tools/test/test-mutation-host-bridge-behaviour.cjs

/**
 * ==============================================================================
 * MODULE: Host Bridge Behaviour
 * DESCRIPTION:
 * Exact behaviour of _shared/ui/host_bridge.js: the capability lookup, the
 * Linux document protocol, the posts to each host, the response decoder, the
 * visibility poller and the context menu guard, run in a VM with a recording
 * window and document.
 *
 * FEATURES & RATIONALE:
 * 1. Randomness and timers are injected, so nonces and intervals are exact.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');

const { shared } = require('../lib/paths.cjs');
const { withMutant } = require('./support/mutant-sandbox.cjs');

const SOURCE = path.join(shared('ui'), 'host_bridge.js');
const CODE = fs.readFileSync(SOURCE, 'utf8');
const LINUX_NAMES = ['changelog_bridge', 'dl_bridge', 'model_browser_bridge', 'hsPersonalInfo'];
// The nonce of the injected random bytes 0, 1, … 17.
const NONCE = '000102030405060708090a0b0c0d0e0f1011';
const TOKEN = 'AZaz09+/AZaz09+/AZaz09+/';
const TOKEN_2 = 'B'.repeat(24);

const tests = [];
const test = (name, fn) => tests.push([name, fn]);
const plain = (value) => JSON.parse(JSON.stringify(value));

/** Loads the script with the given window globals and document. */
function load(windowGlobals = {}, documentStub) {
	const errors = [];
	const window = { ...windowGlobals };
	const sandbox = {
		window,
		console: { error: (...args) => errors.push(args) },
		TextDecoder,
		atob
	};
	if (documentStub !== undefined) sandbox.document = documentStub;
	const context = vm.createContext(withMutant(sandbox));
	vm.runInContext(CODE, context, { filename: SOURCE });
	return { api: context, window, errors };
}

/** A Linux WebKit host page with recording handlers. */
function linux(extra = {}) {
	const posts = [];
	let draws = 0;
	const handler = (name) => ({ postMessage: (message) => posts.push([name, plain(message)]) });
	const messageHandlers = {};
	for (const name of [...LINUX_NAMES, 'other_bridge']) messageHandlers[name] = handler(name);
	const made = load({
		__ergopti_host_capabilities: { document_bridge: true },
		crypto: {
			getRandomValues(bytes) {
				draws += 1;
				for (let i = 0; i < bytes.length; i += 1) bytes[i] = i;
			}
		},
		webkit: { messageHandlers },
		...extra
	});
	return { ...made, posts, draws: () => draws };
}

test('a capability is only one the host declared as true in an object', () => {
	const has = (capabilities, name = 'document_bridge') =>
		load({ __ergopti_host_capabilities: capabilities }).api.hostHasCapability(name);
	assert.equal(has({ document_bridge: true }), true);
	assert.equal(has({ other: true }, 'other'), true);
	assert.equal(has({ document_bridge: 1 }), false);
	assert.equal(has({ document_bridge: 'true' }), false);
	assert.equal(has({}), false);
	assert.equal(has(undefined), false);
	assert.equal(has(null), false);
	assert.equal(has(Object.assign(() => {}, { document_bridge: true })), false);
});

test('only the listed pages of a document_bridge host get a nonce, drawn once', () => {
	for (const name of LINUX_NAMES) {
		const { api, draws } = linux();
		assert.equal(api.getLinuxDocumentNonce(name), NONCE, name);
		assert.equal(api.getLinuxDocumentNonce(name), NONCE);
		assert.equal(draws(), 1);
	}
	assert.equal(linux().api.getLinuxDocumentNonce('other_bridge'), null);
	assert.equal(linux().api.getLinuxDocumentNonce(''), null);
	const without = linux({ __ergopti_host_capabilities: {} });
	assert.equal(without.api.getLinuxDocumentNonce('dl_bridge'), null);
	assert.equal(without.draws(), 0);
});

test('no nonce without a working random source', () => {
	for (const crypto of [
		undefined,
		{},
		{
			getRandomValues() {
				throw new Error('refused');
			}
		}
	])
		assert.equal(linux({ crypto }).api.getLinuxDocumentNonce('dl_bridge'), null);
});

test('a valid challenge is acknowledged exactly', () => {
	const { api, posts } = linux();
	assert.equal(api.initializeLinuxDocumentBridge('dl_bridge', 1, TOKEN, NONCE), true);
	assert.deepEqual(posts, [
		['dl_bridge', { __ergopti_document_ack: { generation: 1, token: TOKEN, page_nonce: NONCE } }]
	]);
});

test('a malformed challenge is refused and nothing is sent', () => {
	const { api, posts } = linux();
	for (const [generation, token, nonce] of [
		[0, TOKEN, NONCE],
		[-1, TOKEN, NONCE],
		[1.5, TOKEN, NONCE],
		['1', TOKEN, NONCE],
		[Number.MAX_SAFE_INTEGER + 1, TOKEN, NONCE],
		[1, undefined, NONCE],
		[1, [TOKEN], NONCE],
		[1, 'A'.repeat(23), NONCE],
		[1, 'A'.repeat(25), NONCE],
		[1, `${'A'.repeat(23)}=`, NONCE],
		[1, `=${TOKEN}`, NONCE],
		[1, `${TOKEN}=`, NONCE],
		[1, TOKEN, undefined],
		[1, TOKEN, 'f'.repeat(36)],
		[1, TOKEN, NONCE.slice(1)]
	])
		assert.equal(
			api.initializeLinuxDocumentBridge('dl_bridge', generation, token, nonce),
			false,
			`${generation} ${token} ${nonce}`
		);
	assert.equal(api.initializeLinuxDocumentBridge('other_bridge', 1, TOKEN, NONCE), false);
	assert.deepEqual(posts, []);
});

test('only a newer generation replaces the binding', () => {
	const { api, posts } = linux();
	assert.equal(api.initializeLinuxDocumentBridge('dl_bridge', 2, TOKEN, NONCE), true);
	for (const generation of [1, 2])
		assert.equal(api.initializeLinuxDocumentBridge('dl_bridge', generation, TOKEN_2, NONCE), false);
	assert.equal(posts.length, 1);
	assert.equal(api.confirmLinuxDocumentBridge('dl_bridge', 2, TOKEN, NONCE), true);
});

test('a challenge without a usable handler is refused', () => {
	for (const webkit of [
		undefined,
		{},
		{ messageHandlers: {} },
		{ messageHandlers: { dl_bridge: {} } }
	]) {
		const { api } = linux({ webkit });
		assert.equal(api.initializeLinuxDocumentBridge('dl_bridge', 1, TOKEN, NONCE), false);
	}
});

test('confirmation needs the exact binding, once, and sends ready', () => {
	const { api, posts } = linux();
	api.initializeLinuxDocumentBridge('dl_bridge', 3, TOKEN, NONCE);
	posts.length = 0;
	for (const [name, generation, token, nonce] of [
		['hsPersonalInfo', 3, TOKEN, NONCE],
		['dl_bridge', 2, TOKEN, NONCE],
		['dl_bridge', 3, TOKEN_2, NONCE],
		['dl_bridge', 3, TOKEN, 'f'.repeat(36)]
	])
		assert.equal(api.confirmLinuxDocumentBridge(name, generation, token, nonce), false);
	assert.deepEqual(posts, []);
	assert.equal(api.confirmLinuxDocumentBridge('dl_bridge', 3, TOKEN, NONCE), true);
	assert.equal(api.confirmLinuxDocumentBridge('dl_bridge', 3, TOKEN, NONCE), false);
	assert.deepEqual(posts, [
		[
			'dl_bridge',
			{
				__ergopti_document: { generation: 3, token: TOKEN, page_nonce: NONCE },
				payload: 'ready'
			}
		]
	]);
});

test('a page posts nothing before its document is admitted, then posts with its owner', () => {
	for (const name of LINUX_NAMES) {
		const { api, posts, errors } = linux();
		const post = api.makeHostBridge(name);
		assert.equal(post('early'), false);
		api.getLinuxDocumentNonce(name);
		assert.equal(post('early'), false);
		api.initializeLinuxDocumentBridge(name, 1, TOKEN, NONCE);
		assert.equal(post('early'), false);
		api.confirmLinuxDocumentBridge(name, 1, TOKEN, NONCE);
		posts.length = 0;
		assert.equal(post({ a: 1 }), true);
		assert.deepEqual(posts, [
			[
				name,
				{
					__ergopti_document: { generation: 1, token: TOKEN, page_nonce: NONCE },
					payload: { a: 1 }
				}
			]
		]);
		// A newer challenge withdraws the admission until it is confirmed.
		api.initializeLinuxDocumentBridge(name, 2, TOKEN_2, NONCE);
		assert.equal(post('late'), false);
		assert.equal(api.confirmLinuxDocumentBridge(name, 2, TOKEN_2, NONCE), true);
		assert.deepEqual(errors, []);
	}
});

test('an owned effect runs only for the current binding', () => {
	const { api } = linux();
	let runs = 0;
	const effect = () => (runs += 1);
	assert.equal(api.runLinuxOwnedDocumentEffect('dl_bridge', 1, TOKEN, NONCE, effect), false);
	api.initializeLinuxDocumentBridge('dl_bridge', 1, TOKEN, NONCE);
	assert.equal(api.runLinuxOwnedDocumentEffect('dl_bridge', 2, TOKEN, NONCE, effect), false);
	assert.equal(api.runLinuxOwnedDocumentEffect('dl_bridge', 1, TOKEN_2, NONCE, effect), false);
	assert.equal(api.runLinuxOwnedDocumentEffect('dl_bridge', 1, TOKEN, NONCE, 'x'), false);
	assert.equal(runs, 0);
	assert.equal(api.runLinuxOwnedDocumentEffect('dl_bridge', 1, TOKEN, NONCE, effect), true);
	assert.equal(runs, 1);
});

test('WebView2 gets a string, once, and WebKit is left alone', () => {
	const sent = [];
	const mac = [];
	const { api, errors } = load({
		chrome: { webview: { postMessage: (message) => sent.push(message) } },
		webkit: { messageHandlers: { x: { postMessage: (message) => mac.push(message) } } }
	});
	const post = api.makeHostBridge('x');
	assert.equal(post('ready'), undefined);
	post({ a: [1] });
	assert.deepEqual(sent, ['ready', '{"a":[1]}']);
	assert.deepEqual(mac, []);
	assert.deepEqual(errors, []);
});

test('without a usable WebView2, WebKit gets the raw payload', () => {
	for (const chrome of [undefined, {}, { webview: {} }, { webview: { postMessage: 1 } }]) {
		const mac = [];
		const { api, errors } = load({
			chrome,
			webkit: { messageHandlers: { dl_bridge: { postMessage: (m) => mac.push(m) } } }
		});
		const payload = { a: 1 };
		assert.equal(api.makeHostBridge('dl_bridge')(payload), undefined);
		assert.equal(mac.length, 1);
		assert.equal(mac[0], payload);
		assert.deepEqual(errors, []);
	}
	// A document_bridge host keeps the plain contract for the other pages.
	const { api, posts } = linux();
	api.makeHostBridge('other_bridge')('hello');
	assert.deepEqual(posts, [['other_bridge', 'hello']]);
});

test('without any host the post does nothing', () => {
	for (const webkit of [undefined, {}, { messageHandlers: {} }]) {
		const { api, errors } = load({ webkit });
		assert.equal(api.makeHostBridge('x')('a'), undefined);
		assert.deepEqual(errors, []);
	}
});

test('a refusing host is logged and does not throw', () => {
	const refusal = new Error('gone');
	const { api, errors } = load({
		webkit: {
			messageHandlers: {
				x: {
					postMessage() {
						throw refusal;
					}
				}
			}
		}
	});
	api.makeHostBridge('x')('a');
	assert.deepEqual(errors, [['[x] postMessage failed:', refusal]]);
});

test('a response is decoded from base64 UTF-8 or from a URI component', () => {
	const { api, errors } = load();
	const value = { text: 'é € %', list: [1] };
	const json = JSON.stringify(value);
	const base64 = Buffer.from(json, 'utf8').toString('base64');
	assert.deepEqual(plain(api.decodeHostBridgeResponse(true, base64)), value);
	assert.deepEqual(plain(api.decodeHostBridgeResponse(false, encodeURIComponent(json))), value);
	assert.deepEqual(errors, []);
	assert.equal(api.decodeHostBridgeResponse(false, '%7B'), null);
	assert.equal(errors.length, 1);
	assert.equal(errors[0][0], '[host bridge] failed to decode native response:');
	assert.equal(errors[0][1].name, 'SyntaxError');
});

/** A document and window recording listeners and intervals. */
function polled(visibility, runImmediately) {
	const documentListeners = {};
	const windowListeners = {};
	const set = [];
	const cleared = [];
	const document = {
		visibilityState: visibility,
		addEventListener: (type, listener) => (documentListeners[type] = listener)
	};
	const { api } = load(
		{
			addEventListener: (type, listener) => (windowListeners[type] = listener),
			setInterval: (callback, delay) => {
				set.push([callback, delay]);
				return set.length;
			},
			clearInterval: (id) => cleared.push(id)
		},
		document
	);
	let calls = 0;
	const callback = () => (calls += 1);
	const poller = api.createVisibilityPoller(callback, 250, runImmediately);
	return {
		poller,
		set,
		cleared,
		callback,
		calls: () => calls,
		turn: (state) => {
			document.visibilityState = state;
			documentListeners.visibilitychange();
		},
		page: (type) => windowListeners[type]()
	};
}

test('a visible page is read at once and polled by one interval', () => {
	const p = polled('visible', undefined);
	assert.equal(p.calls(), 1);
	assert.deepEqual(p.set, [[p.callback, 250]]);
	p.turn('visible');
	p.page('pageshow');
	assert.equal(p.calls(), 1);
	assert.equal(p.set.length, 1);
	p.turn('hidden');
	assert.deepEqual(p.cleared, [1]);
	p.turn('hidden');
	p.page('pagehide');
	p.poller.stop();
	assert.deepEqual(p.cleared, [1]);
	p.turn('visible');
	assert.equal(p.calls(), 2);
	p.page('pagehide');
	assert.deepEqual(p.cleared, [1, 2]);
	p.page('pageshow');
	assert.equal(p.calls(), 3);
	p.poller.stop();
	assert.deepEqual(p.cleared, [1, 2, 3]);
});

test('without the immediate run, only later starts catch up', () => {
	const p = polled('visible', false);
	assert.equal(p.calls(), 0);
	assert.equal(p.set.length, 1);
	p.turn('hidden');
	p.turn('visible');
	assert.equal(p.calls(), 1);
});

test('a hidden page starts nothing until it shows', () => {
	for (const [immediately, calls] of [
		[true, 1],
		[false, 0]
	]) {
		const p = polled('hidden', immediately);
		p.page('pageshow');
		assert.equal(p.calls(), 0);
		assert.equal(p.set.length, 0);
		p.turn('visible');
		assert.equal(p.calls(), calls);
		assert.equal(p.set.length, 1);
	}
});

/** A node answering closest() for tag and [attribute="value"] selectors. */
function node(tag, attributes = {}) {
	return {
		closest(selector) {
			const hit = selector.split(',').some((part) => {
				const simple = part.trim();
				const match = simple.match(/^\[([a-z]+)="([^"]*)"\]$/);
				return match ? attributes[match[1]] === match[2] : simple === tag;
			});
			return hit ? this : null;
		}
	};
}

test('the native menu opens in text fields only', () => {
	const { api } = load();
	const allowed = api.contextMenuAllowedOn;
	assert.equal(allowed(node('input')), true);
	assert.equal(allowed(node('textarea')), true);
	assert.equal(allowed(node('div', { contenteditable: '' })), true);
	assert.equal(allowed(node('div', { contenteditable: 'true' })), true);
	assert.equal(allowed(node('div', { contenteditable: 'false' })), false);
	assert.equal(allowed(node('button')), false);
	assert.equal(allowed(null), false);
	assert.equal(allowed(undefined), false);
	assert.equal(allowed({}), false);
	assert.equal(allowed({ closest: 'no' }), false);
});

test('loading closes the menu elsewhere, in the capture phase', () => {
	const added = [];
	load({}, { addEventListener: (...args) => added.push(args) });
	assert.equal(added.length, 1);
	const [type, listener, capture] = added[0];
	assert.equal(type, 'contextmenu');
	assert.equal(capture, true);
	let prevented = 0;
	const preventDefault = () => (prevented += 1);
	listener({ target: node('input'), preventDefault });
	assert.equal(prevented, 0);
	listener({ target: node('div'), preventDefault });
	assert.equal(prevented, 1);
});

test('the script loads without a usable document', () => {
	for (const documentStub of [undefined, {}, { addEventListener: 'no' }]) {
		const { api } = load({}, documentStub);
		assert.equal(typeof api.makeHostBridge, 'function');
	}
});

let failed = 0;
for (const [name, fn] of tests) {
	try {
		fn();
		console.log(`ok - ${name}`);
	} catch (error) {
		failed += 1;
		console.error(`not ok - ${name}\n${error.stack}`);
	}
}
if (failed) {
	console.error(`FAIL test-mutation-host-bridge-behaviour (${failed} of ${tests.length})`);
	process.exit(1);
}
console.log(`PASS test-mutation-host-bridge-behaviour (${tests.length} tests)`);
