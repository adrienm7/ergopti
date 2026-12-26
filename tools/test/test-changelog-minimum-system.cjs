// tools/test/test-changelog-minimum-system.cjs

/**
 * ==============================================================================
 * TEST: The Versions Page Greys a Release This Computer Cannot Run
 * DESCRIPTION:
 * Runs the shared Versions page (_shared/ui/changelog/) on a recording DOM as a
 * Mac on macOS 11, over an API list and over the public feed: a release that
 * states a newer system is greyed with what it needs and posts nothing, and the
 * newest one this Mac can run still installs. Every release used to carry the
 * button, whatever system it needs (2026-12-22).
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const { fillCatalogue } = require('../lib/product/products.cjs');
const { shared } = require('../lib/paths.cjs');
const { runPage } = require('./support/changelog-page-dom.cjs');

const EN = fillCatalogue(
	JSON.parse(fs.readFileSync(shared('core/i18n/data/locales/en.json'), 'utf8'))
);
const TOO_NEW = { tag: 'v1.4.1-dev.142', minimum: '12.3' };
const RUNS = { tag: 'v1.4.1-dev.141', minimum: '11.0' };
const RELEASES = [TOO_NEW, RUNS];
const LINK = 'https://github.com/adrienm7/ergopti/releases/tag/';
const NEEDS = EN['update_check.needs_system']
	.replace('{tag}', TOO_NEW.tag)
	.replace('{requirement}', `macOS ${TOO_NEW.minimum}`);

const API = RELEASES.map(({ tag, minimum }) => ({
	tag_name: tag,
	published_at: '2026-12-22T10:00:00Z',
	prerelease: true,
	html_url: LINK + tag,
	body: `## Ergopti\n\nMinimum system: macOS ${minimum}\n`
}));
const FEED = `<feed>${RELEASES.map(
	({ tag, minimum }) =>
		`<entry><updated>2026-12-22T10:00:00Z</updated><link rel="alternate" href="${LINK}${tag}"/>` +
		`<title>${tag}</title><content type="html">&lt;p&gt;Minimum system: macOS ${minimum}&lt;/p&gt;</content></entry>`
).join('')}</feed>`;

/** Opens the page on a Mac of one version and lists the releases of one source. */
function open(version, fromFeed) {
	const page = runPage({
		_i18n_strings: EN,
		__ergopti_host_capabilities: { document_bridge: true },
		__subscribed_channel: 'dev',
		__installed_version: '1.4.1-dev.140',
		__feed_install_handoff: true,
		__running_system: { name: 'macOS', version }
	});
	if (fromFeed) page.sandbox.injectReleasesFeed(FEED, 'dev');
	else page.sandbox.injectReleases(API, 'dev');
	return {
		button: page.document.getElementById('btn-install'),
		note: page.document.getElementById('install-note'),
		select: ({ tag }) => page.sandbox.selectRelease(RELEASES.findIndex((r) => r.tag === tag)),
		request: () => page.sandbox.requestInstall(),
		posted: () =>
			page.posted
				.map((message) => message.payload)
				.filter((payload) => payload && /^install_/.test(payload.action))
				.map((payload) => `${payload.action} ${payload.tag}`)
	};
}

for (const [fromFeed, action] of [
	[false, 'install_release'],
	[true, 'install_through_updater']
]) {
	const source = fromFeed ? 'feed' : 'API';
	const old = open('11.7.10', fromFeed);
	old.select(TOO_NEW);
	assert.equal(old.button.disabled, true, `${source}: greyed`);
	assert.equal(old.button.title, NEEDS);
	assert.equal(old.note.textContent, NEEDS, `${source}: the note names the system it needs`);
	old.button.dispatch('click');
	old.request();
	assert.deepEqual(old.posted(), [], `${source}: a greyed release posts nothing`);
	old.select(RUNS);
	assert.equal(old.button.disabled, false);
	old.button.dispatch('click');
	assert.deepEqual(old.posted(), [`${action} ${RUNS.tag}`], `${source}: what it runs installs`);

	const current = open('12.3', fromFeed);
	current.select(TOO_NEW);
	assert.equal(current.button.disabled, false, `${source}: a Mac at the floor is offered it`);
	current.button.dispatch('click');
	assert.deepEqual(current.posted(), [`${action} ${TOO_NEW.tag}`]);
}

console.log('[OK] the Versions page greys a release this computer cannot run, and only that one.');
