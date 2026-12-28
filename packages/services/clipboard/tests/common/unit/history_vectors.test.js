// packages/services/clipboard/tests/common/unit/history_vectors.test.js

/**
 * ==============================================================================
 * MODULE: Shared Clipboard History Vectors
 * DESCRIPTION:
 * Checks history_vectors.json, which every copy of the clipboard rules and the
 * shared core replay: a mark names a decision that exists, a story only asks
 * what it copied, and a limit it changes is one of the settings.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { test } = require('node:test');
const vectors = require('./history_vectors.json');

const COPIES = new Set(['android', 'ios', 'npm']);
const STEPS = new Set([
	'copy',
	'picture',
	'pin',
	'sort',
	'rank',
	'remove',
	'clear',
	'restore',
	'tidy',
	'settings',
	'search',
	'apps',
	'groups'
]);
const KINDS = new Set(['text', 'link', 'mail', 'color', 'code', 'phone', 'date', 'amount']);
const decisions = new Set(vectors.decisions.map(({ id }) => id));

/** The decisions a case is marked with, each checked. */
function marks(c, where) {
	for (const [copy, id] of Object.entries(c.differs ?? {})) {
		assert.ok(COPIES.has(copy), `${where}: unknown copy ${copy}`);
		assert.ok(decisions.has(id), `${where}: unknown decision ${id}`);
	}
	return Object.values(c.differs ?? {});
}

test('every decision is written once, says why, and marks a case unless every copy follows it', () => {
	assert.equal(decisions.size, vectors.decisions.length);
	for (const { id, rule, was } of vectors.decisions)
		assert.ok(rule.length > 20 && was.length > 10, id);
	const used = new Set([
		...vectors.kinds.flatMap((c) => marks(c, c.text)),
		...vectors.stories.flatMap((s) => [
			...marks(s, s.name),
			...s.steps.flatMap((step) => marks(step, s.name))
		])
	]);
	// Only copies that have the feature follow these: no copy answers otherwise.
	assert.deepEqual(
		[...decisions].filter((id) => !used.has(id)),
		['locked', 'links']
	);
});

test('kinds, parts and links are answered in the words of the rules', () => {
	for (const { text, kind } of vectors.kinds) assert.ok(KINDS.has(kind), JSON.stringify(text));
	for (const { text, parts } of vectors.parts)
		for (const part of parts) {
			assert.ok(KINDS.has(part.kind), text);
			assert.ok(text.includes(part.text), `${text}: ${part.text}`);
		}
	for (const { text, clean } of vectors.links) assert.ok(clean.length <= text.length, text);
});

test('a story only asks for what it copied, and changes known settings', () => {
	const settings = new Set(Object.keys(vectors.settings));
	assert.ok(vectors.stories.length >= 12);
	for (const { name, settings: own = {}, steps } of vectors.stories) {
		for (const key of Object.keys(own)) assert.ok(settings.has(key), `${name}: ${key}`);
		const copied = new Set();
		for (const step of steps) {
			assert.ok(STEPS.has(step.do), `${name}: ${step.do}`);
			if (step.do === 'copy') copied.add(step.text);
			if (step.do === 'picture') copied.add(`[${step.name}]`);
			if (step.do === 'settings')
				for (const key of Object.keys(step.settings))
					assert.ok(settings.has(key), `${name}: ${key}`);
			for (const text of [...(step.kept ?? []), ...(step.found ?? [])])
				assert.ok(copied.has(text.replace(/^\*/, '')), `${name}: ${text} was never copied`);
		}
	}
});
