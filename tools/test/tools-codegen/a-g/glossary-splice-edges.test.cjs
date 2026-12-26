// tools/test/tools-codegen/a-g/glossary-splice-edges.test.cjs

/**
 * ==============================================================================
 * MODULE: Glossary Splice Edge Tests
 * DESCRIPTION:
 * Markers and intro rules at the very first character of a document, and the
 * blank line that opens the generated block.
 * ==============================================================================
 */

'use strict';

const { expand: repoPath } = require('#paths');
const test = require('node:test');
const assert = require('node:assert/strict');
const { REPO } = require('../helpers/script-tree.cjs');

const glossary = require(`${REPO}/${repoPath('{tools.codegen}')}/repository/codegen-glossary.cjs`);
const { BEGIN, END } = glossary;

test('a block opening the document is replaced', () => {
	assert.equal(glossary.splice(`${BEGIN}\nstale\n${END}\ntail\n`, 'NEW'), 'NEW\ntail\n');
});

test('a single marker opening the document is refused', () => {
	for (const marker of [BEGIN, END])
		assert.throws(
			() => glossary.splice(`${marker}\n---\nbody\n`, 'B'),
			/unbalanced generated markers/,
			marker
		);
});

test('an intro rule opening the document receives the block after it', () => {
	assert.equal(glossary.splice('\n---\nbody\n', 'B'), '\n---\n\nB\n\n---\nbody\n');
});

test('the block opens with its marker, a blank line and the heading', () => {
	const block = glossary.renderBlock({ products: {}, terms: [] }, { products: {} });
	assert.deepEqual(block.split('\n').slice(0, 3), [BEGIN, '', '## Products and domain terms']);
});
