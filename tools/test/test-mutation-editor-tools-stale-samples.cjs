// tools/test/test-mutation-editor-tools-stale-samples.cjs

/**
 * ==============================================================================
 * MODULE: Editor — The Samples of « Transform text » Follow the Open Hotstring
 * DESCRIPTION:
 * Runs the real editor page. With the variables panel open and the caret in a
 * variable, opening another hotstring shows each function's own example again,
 * not the sample of the text that was in the field before.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { openEditor, payload, section, entry } = require('./lib/mutation-editor-tools-page.cjs');

const template = entry('tpl', '{clipboard} x', { template: true });
const page = openEditor(payload([section('one', [template, entry('abc', 'hello')])]));

page.run('showEditEntry(0, 0)');
page.wait(1000);
const line = page.$('[data-transform="upper"]');
const example = line.textContent;
page.$('#tpl-panel').open = true;
const range = page.document.createRange();
range.setStart(page.$('#e-out').firstChild, 3);
range.collapse(true);
const selection = page.context.getSelection();
selection.removeAllRanges();
selection.addRange(range);
page.document.dispatchEvent(new page.context.Event('selectionchange'));
assert.notEqual(line.textContent, example, 'the caret is in a variable');

page.run('showEditEntry(0, 1)');
page.wait(1000);
assert.equal(page.$('[data-transform="upper"]').textContent, example);

console.log('hotstring editor shows the samples of the open hotstring');
