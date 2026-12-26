// tools/test/test-mutation-changelog-release-notes.cjs

/**
 * ==============================================================================
 * MODULE: Release Notes Pane Unit Tests
 * DESCRIPTION:
 * The update prompt's notes pane (_shared/ui/release_notes/): what it draws
 * from the body the host seeded, what it posts for a clicked link, and what it
 * does with a seed it cannot use or a document still loading.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const test = require('node:test');
const vm = require('node:vm');
const repoPaths = require('../lib/repo-paths.cjs');
const { FakeNode, makeText, byTag, pageScripts } = require('./support/changelog-page-dom.cjs');
const { installHostCapabilities } = require('./support/host-capabilities.cjs');

const SHARED_UI = path.resolve(__dirname, '..', '..', repoPaths.rel('lab.ui'));
const PAGE = path.join(SHARED_UI, 'release_notes');
const STUBBED = new Set(['host_bridge.js', 'i18n.js']);
const SEEDED = { owner: 'someone', repo: 'project', session: 'session-7' };

// ==========================================
// ==========================================
// ======= 1/ Page Harness ==================
// ==========================================
// ==========================================

/** The elements index.html declares by id, with their hidden state. */
function declaredElements() {
	const html = fs.readFileSync(path.join(PAGE, 'index.html'), 'utf8');
	const elements = new Map();
	for (const match of html.matchAll(/<(\w+)([^>]*)\bid="([^"]+)"([^>]*)>/g)) {
		const node = new FakeNode(match[1], 1);
		node.hidden = /\bhidden\b/.test(match[2] + match[4]);
		elements.set(match[3], node);
	}
	return elements;
}

/**
 * Loads the pane as its index.html does.
 * @param {*} seed - What the host puts in window.__release_notes.
 * @param {string} [readyState] - The document's state while the scripts run.
 */
function loadPane(seed, readyState = 'complete') {
	const elements = declaredElements();
	const posted = [];
	const listeners = {};
	const document = {
		documentElement: { setAttribute() {}, removeAttribute() {}, getAttribute: () => null },
		readyState,
		getElementById: (id) => elements.get(id) || null,
		querySelectorAll: () => [],
		createElement: (tag) => new FakeNode(String(tag).toLowerCase(), 1),
		createTextNode: (value) => makeText(String(value)),
		addEventListener(type, handler) {
			(listeners[type] = listeners[type] || []).push(handler);
		}
	};
	const sandbox = {
		URL,
		document,
		__release_notes: seed,
		makeHostBridge: (name) => (payload) => posted.push({ name, payload: { ...payload } }),
		addEventListener() {},
		setTimeout: () => 1,
		clearTimeout() {}
	};
	sandbox.window = sandbox;
	vm.createContext(sandbox);
	installHostCapabilities(sandbox);
	for (const src of pageScripts('release_notes')) {
		const file = path.resolve(PAGE, src);
		if (STUBBED.has(path.basename(file))) continue;
		vm.runInContext(fs.readFileSync(file, 'utf8'), sandbox, { filename: file });
	}
	return {
		sandbox,
		posted,
		notes: elements.get('release-notes'),
		empty: elements.get('empty-notes'),
		fire: (type) => (listeners[type] || []).forEach((handler) => handler())
	};
}

/** A release body in the CI layout, around one changelog text. */
function body(changelog) {
	return [
		'<!-- ergopti:section=downloads -->',
		'## Downloads',
		'Fetch the archive',
		'<!-- /ergopti:section -->',
		'<!-- ergopti:section=changelog -->',
		'## Changelog',
		changelog,
		'<!-- /ergopti:section -->'
	].join('\n');
}

// ==========================================
// ==========================================
// ======= 2/ What The Pane Shows ===========
// ==========================================
// ==========================================

test('only the changelog is drawn, its headings read under the window title', () => {
	const page = loadPane({ ...SEEDED, body: body('### Added\nA new thing') });
	assert.equal(page.notes.textContent, 'AddedA new thing');
	assert.equal(page.empty.hidden, true);
	assert.deepEqual(
		byTag(page.notes, 'h2').map((node) => node.textContent),
		['Added']
	);
	assert.equal(byTag(page.notes, 'h3').length, 0);
});

test('a body without a changelog shows the empty line and nothing else', () => {
	const page = loadPane({ ...SEEDED, body: body('Something first') });
	assert.equal(page.notes.textContent, 'Something first');
	page.sandbox.renderReleaseNotes(page.notes, page.empty, { ...SEEDED, body: '' }, () => {});
	assert.equal(page.notes.textContent, '');
	assert.equal(page.notes.children.length, 0);
	assert.equal(page.empty.hidden, false);
});

test('a clicked repository link is posted with the session, other links are not links', () => {
	const host = vm.runInContext(
		'ERGOPTI_IDENTIFIERS.hosts.github',
		loadPane({ ...SEEDED, body: '' }).sandbox
	);
	const inside = `https://${host}/someone/project/pull/4`;
	const page = loadPane({
		...SEEDED,
		body: body(`[inside](${inside}) and [outside](https://example.org/x)`)
	});
	const links = byTag(page.notes, 'a');
	assert.deepEqual(
		links.map((node) => node.textContent),
		['inside']
	);
	links[0].dispatch('click', { preventDefault() {} });
	assert.deepEqual(page.posted, [
		{
			name: 'release_notes_bridge',
			payload: { action: 'open_url', url: inside, session: 'session-7' }
		}
	]);
});

// ==========================================
// ==========================================
// ======= 3/ Seed And Loading ==============
// ==========================================
// ==========================================

test('a seed without a text body is refused by name', () => {
	for (const seed of [undefined, null, 'notes', {}, { body: 4 }]) {
		assert.throws(
			() => loadPane(seed),
			{ message: 'release notes pane: the host seeded no window.__release_notes body' },
			JSON.stringify(seed)
		);
	}
});

test('a document still loading is drawn once it is ready, not before', () => {
	const page = loadPane({ ...SEEDED, body: body('Later') }, 'loading');
	assert.equal(page.notes.textContent, '');
	page.fire('DOMContentLoaded');
	assert.equal(page.notes.textContent, 'Later');
});
