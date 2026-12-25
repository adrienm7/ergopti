// tools/test/mutation/lib/changelog-feed.js

/**
 * ==============================================================================
 * MODULE: Changelog Page Load Fixtures
 * DESCRIPTION:
 * The releases feed and the error overlay, shared by the loading and Linux host
 * tests.
 * ==============================================================================
 */

const INDEX = 'https://github.com/adrienm7/ergopti/releases';

/** The text of the error overlay, or null while it is hidden. */
function error(page) {
	return page.display('error-overlay') === 'flex' ? page.text('error-text') : null;
}

/**
 * A feed entry of one release.
 * @param {string} tag Release tag.
 * @returns {string}
 */
function entry(tag) {
	return (
		`<entry><link rel="alternate" href="${INDEX}/tag/${tag}"/>` +
		'<updated>2026-03-05T12:30:00Z</updated><content type="html">&lt;p&gt;hi&lt;/p&gt;</content></entry>'
	);
}

const FEED = `<feed>${['v2.0.1-dev.1', 'v2.0.0', 'nightly'].map(entry).join('')}</feed>`;

export { INDEX, error, FEED };
