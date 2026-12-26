// tools/lib/digest-follow.cjs

/**
 * ==============================================================================
 * MODULE: Digest Follower
 * DESCRIPTION:
 * Carries the SHA-256 digests a tree records of its own files through a
 * mechanical rewrite: where a file pins another by its digest, the pin becomes
 * the digest of the rewritten text, and so on up the chain of pins.
 *
 * FEATURES & RATIONALE:
 * 1. A review pin or a build pin says « this exact source was accepted ». A
 *    rewrite that only changes a name keeps what was accepted, and a stale pin
 *    would stop the generators and the builds.
 * 2. A digest is taken of the bytes, or of the text without its byte-order mark
 *    and with LF line ends: the tree pins both ways.
 * 3. Two files that pin each other have no fixed point, so the pass count is
 *    bounded and a cycle fails.
 * ==============================================================================
 */

'use strict';

const { createHash } = require('node:crypto');

const DIGEST = /(?<![0-9A-Fa-f])(?:[0-9a-f]{64}|[0-9A-F]{64})(?![0-9A-Fa-f])/g;
const sha256 = (text) => createHash('sha256').update(text).digest('hex');
const normalized = (text) => text.replace(/^\uFEFF/, '').replace(/\r\n/g, '\n');

/**
 * Updates the pins of a set of rewritten files, in place.
 * @param {Map<string, string>} texts The new text of each rewritten file.
 * @param {Map<string, string>} originals The text of every file that may be
 *   rewritten or hold a pin, before the rewrite.
 * @throws {Error} When the pins never settle.
 */
function followDigests(texts, originals) {
	const holders = [...originals].filter(([, text]) => text.search(DIGEST) !== -1);
	// A pin is read from the original text, so each pass needs only the newest one.
	const unpinned = new Map(holders.map(([rel, text]) => [rel, texts.get(rel) ?? text]));
	for (let pass = 0; pass <= holders.length; pass++) {
		const next = new Map();
		for (const [rel, text] of texts) {
			const before = originals.get(rel);
			next.set(sha256(before), sha256(text));
			next.set(sha256(normalized(before)), sha256(normalized(text)));
		}
		let settled = true;
		for (const [rel, text] of unpinned) {
			const pinned = text.replace(DIGEST, (digest) => {
				const now = next.get(digest.toLowerCase());
				if (!now) return digest;
				return digest === digest.toLowerCase() ? now : now.toUpperCase();
			});
			if (pinned === (texts.get(rel) ?? originals.get(rel))) continue;
			texts.set(rel, pinned);
			settled = false;
		}
		if (settled) return;
	}
	throw new Error('The files pin each other by digest: no rewrite settles them.');
}

module.exports = { followDigests };
