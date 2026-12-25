// tools/test/ui-pages/support/markdown-page.cjs

/**
 * ==============================================================================
 * MODULE: Shared Markdown Renderer Loader
 * DESCRIPTION:
 * Runs the shared renderer (_shared/ui/markdown.js) alone against the recording
 * DOM of the changelog tests, and writes what it built as compact markup, for
 * the regression tests that compare a whole rendering.
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');
const repoPaths = require('../../../lib/repo-paths.cjs');
const { FakeNode, makeText } = require('../../support/changelog-page-dom.cjs');
const { withMutant } = require('../../support/mutant-sandbox.cjs');

const RENDERER = path.resolve(__dirname, '../../../..', repoPaths.rel('lab.ui'), 'markdown.js');

/** Writes a recorded node as markup: tags without attributes, text as it is. */
function markup(node) {
	if (node.nodeType === 3) return node.textContent;
	return `<${node.tagName}>${node.children.map(markup).join('')}</${node.tagName}>`;
}

/**
 * Builds the renderer.
 * @returns {function(string, object=): string} Renders a source, as compact markup.
 */
function loadMarkdown() {
	const document = {
		createElement: (tag) => new FakeNode(tag, 1),
		createTextNode: (value) => makeText(String(value))
	};
	const sandbox = withMutant({ window: {}, document, URL });
	vm.runInNewContext(fs.readFileSync(RENDERER, 'utf8'), sandbox, { filename: RENDERER });
	return (source, options = {}) => {
		const root = new FakeNode('div', 1);
		sandbox.window.renderMarkdownInto(root, source, options);
		return root.children.map(markup).join('');
	};
}

module.exports = { loadMarkdown };
