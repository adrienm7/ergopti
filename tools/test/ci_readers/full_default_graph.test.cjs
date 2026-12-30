// tools/test/ci_readers/full_default_graph.test.cjs

/**
 * ==============================================================================
 * MODULE: Full CI Graph Tests
 * DESCRIPTION:
 * ci-full-default.cjs reads the whole pipeline of this checkout, refusing any other graph of
 * workflows, and answers the lookups of the contract tests from it.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const test = require('node:test');
const Full = require('../ci-full-default.cjs');
const Raw = require('../ci-pipeline.cjs');

const files = Raw.files();
const [entry] = files;
const refused = (message) => ({ message: `[ci-full-default] ${message}` });

test('the lookups answer as the pipeline does', () => {
	assert.deepEqual(Full.files(), files);
	assert.deepEqual(Full.rawFiles(), files);
	assert.equal(Full.text(), Raw.text());
	assert.equal(Full.file(entry.rel), entry.text);
	assert.deepEqual(Full.jobs(entry.rel), Raw.jobs(entry.rel));
	assert.deepEqual(Full.locate('validate'), Raw.locate('validate'));
	assert.equal(Full.job('test-ahk'), Raw.job('test-ahk'));
	assert.deepEqual(Full.calls(), Raw.calls());
	assert.equal(Full.textWithout('validate'), Raw.textWithout('validate'));
	assert.deepEqual(Full.findStep('Run AHK test suite'), Raw.findStep('Run AHK test suite'));
	assert.equal(Full.field, Raw.field);
	assert.deepEqual(Full.open(Raw.ROOT).files(), files);
	Full.files()[0].text = '';
	Full.rawFiles()[0].text = '';
	assert.equal(Full.files()[0].text, entry.text);
});

test('a lookup that finds nothing, or two, is refused', () => {
	assert.throws(() => Full.file('x.yml'), refused('unknown file x.yml'));
	assert.throws(() => Full.locate('none'), refused('ambiguous/missing raw job none'));
	assert.throws(() => Full.findStep('none'), refused('ambiguous/missing step none'));
	assert.throws(() => Full.findStep(''), refused('ambiguous/missing step '));
});

test('the graph is a list of named texts, each once', () => {
	assert.throws(() => Full.validateRaw({}), refused('workflow files must be an array'));
	for (const bad of [null, { rel: 7, text: '' }, { rel: 'x' }, { ...entry }])
		assert.throws(
			() => Full.validateRaw([...files, bad]),
			refused('invalid or duplicate workflow identity')
		);
	assert.throws(() => Full.validateRaw(files.slice(0, -1)), refused('exact workflow call graph'));
	assert.throws(
		() => Full.validateRaw([...files, { rel: 'x.yml', text: 'jobs:' }]),
		refused('exact workflow call graph')
	);
	const renamed = files.map((file, at) => (at === 1 ? { ...file, rel: 'x.yml' } : file));
	assert.throws(() => Full.validateRaw(renamed), refused('exact workflow call graph'));
});

test('the retired fast route is refused, but a comment may name it', () => {
	const added = (line) =>
		files.map((file) => (file === entry ? { ...file, text: `${file.text}\n${line}\n` } : file));
	for (const word of ['fast_prerelease', 'ERGOPTI_FAST_PRERELEASE', '--fast-action'])
		assert.throws(
			() => Full.validateRaw(added(`x: ${word}`)),
			refused(`${entry.rel} retired fast route`)
		);
	Full.validateRaw(added('  # once --fast-action'));
});

test('a job more or less than the inventory is refused', () => {
	const more = files.map((file) =>
		file === entry
			? { ...file, text: `${file.text.trimEnd()}\n\n  another:\n    runs-on: x\n` }
			: file
	);
	assert.throws(() => Full.validateRaw(more), refused('complete mandatory job inventory'));
	const renamed = files.map((file) =>
		file === entry ? { ...file, text: file.text.replace(/^ {2}ios:$/m, '  iosx:') } : file
	);
	assert.throws(() => Full.validateRaw(renamed), refused(`ambiguous/missing job ${entry.rel}/ios`));
});
