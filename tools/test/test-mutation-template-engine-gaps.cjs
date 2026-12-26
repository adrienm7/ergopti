// tools/test/test-mutation-template-engine-gaps.cjs

/**
 * ==============================================================================
 * MODULE: Template Engine — A Class Followed By More Pattern
 * DESCRIPTION:
 * Renders `{clipboard|regex:…}` with a character class followed by other atoms:
 * what follows the closing bracket is matched, none of it skipped.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { loadTemplatePage } = require('./lib/hotstring-template-scripts.cjs');

const page = loadTemplatePage();
const engine = page.Template.create(page.registry);

/** What the pattern finds in a copied text. */
function found(pattern, text) {
	const compiled = engine.compile(`{clipboard|regex:${pattern}|default:none}`, { os: 'linux' });
	assert.ok(compiled.ok, pattern);
	const rendered = engine.render(compiled, { os: 'linux', provider: () => text });
	return rendered.ops.map((op) => op.text).join('');
}

assert.equal(found('[ab]c', 'xxacbx'), 'ac');
assert.equal(found('[ab]cd', 'acd'), 'acd');
assert.equal(found('[ab]cd', 'ad'), 'none');

console.log('a class is followed by the rest of its pattern');
