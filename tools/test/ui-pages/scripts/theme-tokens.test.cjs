// tools/test/ui-pages/scripts/theme-tokens.test.cjs

/**
 * ==============================================================================
 * MODULE: Theme Tokens Behaviour Test
 * DESCRIPTION:
 * Runs the real theme_tokens.js: reading, caching and re-reading on appearance changes.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const vm = require('node:vm');
const { shared } = require('../../../lib/paths.cjs');
const { withMutant } = require('../../support/mutant-sandbox.cjs');

const source = fs.readFileSync(shared('ui/theme_tokens.js'), 'utf8');

const values = { '--theme-ink': '  #111 \n', '--theme-toString': 'red', '--theme-blank': '   ' };
const reads = [];
const queries = [];
const listeners = [];
const root = { tag: 'html' };
const context = vm.createContext(
	withMutant({
		document: { documentElement: root },
		getComputedStyle: (element) => {
			assert.equal(element, root);
			return {
				getPropertyValue: (name) => {
					reads.push(name);
					return values[name] ?? '';
				}
			};
		},
		window: {
			matchMedia: (query) => {
				queries.push(query);
				return { addEventListener: (type, fn) => listeners.push({ type, fn }) };
			}
		}
	})
);
vm.runInContext(source, context);
const tokens = context.ThemeTokens;

assert.equal(tokens.color('ink'), '#111');
assert.equal(tokens.color('ink'), '#111');
assert.deepEqual(reads, ['--theme-ink'], 'the second read comes from the cache');
assert.equal(tokens.color('toString'), 'red', 'an inherited name is not a cached one');

for (const name of ['absent', 'blank']) {
	assert.throws(() => tokens.color(name), { message: `theme token missing: --theme-${name}` });
}
values['--theme-absent'] = 'blue';
assert.equal(tokens.color('absent'), 'blue', 'a missing token is not cached');

const redraws = [];
tokens.onAppearanceChange((dark) => redraws.push([dark, tokens.color('ink')]));
assert.deepEqual(queries, ['(prefers-color-scheme: dark)']);
assert.deepEqual(
	listeners.map((entry) => entry.type),
	['change']
);
assert.deepEqual(redraws, [], 'nothing is redrawn before a change');

values['--theme-ink'] = '#eee';
assert.equal(tokens.color('ink'), '#111', 'kept until the appearance changes');
listeners[0].fn({ matches: true });
values['--theme-ink'] = '#222';
listeners[0].fn({ matches: false });
assert.deepEqual(redraws, [
	[true, '#eee'],
	[false, '#222']
]);

console.log('[OK] theme_tokens: trimming, cache, missing tokens and appearance changes.');
