// tools/test/analyzer-comparer/state-fast-ids.cjs

/**
 * ==============================================================================
 * MODULE: Remembered Ids for the State Tests
 * DESCRIPTION:
 * The small DOM finds an id by walking the whole page, which makes each mount
 * of the Comparer several times longer. This remembers the ids of one walk and
 * answers an element again only while it is still in the page under that id.
 * ==============================================================================
 */

'use strict';

const dom = require('../lib/comparer-dom.cjs');

const found = new WeakMap();

dom.Document.prototype.getElementById = function (id) {
	let ids = found.get(this);
	const known = ids && ids.get(id);
	if (known && known.isConnected && known.getAttribute('id') === id) return known;
	// One walk remembers every id of the page, the first of each as the DOM answers.
	found.set(this, (ids = new Map()));
	for (const element of this.descendants()) {
		const name = element.getAttribute('id');
		if (name !== null && !ids.has(name)) ids.set(name, element);
	}
	return ids.get(id) || null;
};
