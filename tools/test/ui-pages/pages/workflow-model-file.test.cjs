// tools/test/ui-pages/pages/workflow-model-file.test.cjs

/**
 * ==============================================================================
 * MODULE: Workflow Model File Tests
 * DESCRIPTION:
 * What the workflow model accepts and refuses around the steps: the file, the
 * identity of each workflow, its embedded images, and the catalogue and context
 * a check cannot run without.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { test } = require('node:test');
const {
	CATALOGUE,
	TIMINGS,
	VOCABULARY,
	loadModel,
	plain,
	workflow
} = require('../support/mutation-user-workflows-page.cjs');

const Model = loadModel();
const CONTEXT = { vocabulary: VOCABULARY, timings: TIMINGS };
const PNG = CATALOGUE.png_base64_prefix;

/** The catalogue with some of its limits replaced. */
const limited = (limits) => ({ ...CATALOGUE, limits: { ...CATALOGUE.limits, ...limits } });

/** @param {object} result A check's result. @returns {string|null} Its refusal. */
function read(result) {
	const answer = plain(result);
	assert.deepEqual(Object.keys(answer), answer.ok ? ['ok'] : ['ok', 'reason', 'path']);
	return answer.ok ? null : `${answer.reason} ${answer.path}`;
}

/** The refusal of a file, or null when it is accepted. */
const file = (doc, limits = {}) => read(Model.validateFile(doc, limited(limits), CONTEXT));

/** The refusal of one workflow with some fields replaced (undefined removes one). */
function refusal(extra, limits = {}) {
	const value = Object.fromEntries(
		Object.entries(workflow([], extra)).filter(([, field]) => field !== undefined)
	);
	return read(Model.validateWorkflow(value, limited(limits), CONTEXT));
}

test('a file is an object of this version with a list of workflows', () => {
	const cases = [
		[{ schema_version: 1, workflows: [] }, null],
		[{ schema_version: 1, workflows: [workflow()] }, null],
		[null, 'not_object '],
		[5, 'not_object '],
		['doc', 'not_object '],
		[[], 'not_object '],
		[{ schema_version: 1, workflows: [], z: 1, b: 1 }, 'unknown_key /b'],
		[{ workflows: [] }, 'schema_version /schema_version'],
		[{ schema_version: 2, workflows: [] }, 'schema_version /schema_version'],
		[{ schema_version: '1', workflows: [] }, 'schema_version /schema_version'],
		[{ schema_version: 1 }, 'missing_field /workflows'],
		[{ schema_version: 1, workflows: {} }, 'bad_type /workflows']
	];
	for (const [doc, expected] of cases) assert.equal(file(doc), expected, JSON.stringify(doc));
});

test('the workflows of a file are bounded, checked in place, and distinct', () => {
	const doc = (...workflows) => ({ schema_version: 1, workflows });
	const [a, b, c] = ['a', 'b', 'c'].map((id) => workflow([], { id }));
	const limits = { workflows_max: 2 };
	assert.equal(file(doc(a, b), limits), null);
	assert.equal(file(doc(a, b, c), limits), 'too_many_workflows /workflows');
	assert.equal(file(doc(a, b, null)), 'not_object /workflows/2');
	assert.equal(file(doc(a, { ...b, steps: [{}] })), 'missing_field /workflows/1/steps/0/kind');
	assert.equal(file(doc(a, b, a)), 'duplicate_id /workflows/2/id');
});

test('a workflow is an object with its closed set of keys', () => {
	for (const value of [null, 5, 'wf', []])
		assert.equal(read(Model.validateWorkflow(value, CATALOGUE, CONTEXT)), 'not_object ');
	assert.equal(refusal({}), null);
	assert.equal(refusal({ zeta: 1, extra: 1 }), 'unknown_key /extra');
	for (const name of ['id', 'name', 'origin', 'steps'])
		assert.equal(refusal({ [name]: undefined }), `missing_field /${name}`);
});

test('a workflow has an identifier, a short name and a known origin', () => {
	const limits = { name_bytes: 5 };
	assert.equal(refusal({ id: 5 }), 'bad_type /id');
	assert.equal(refusal({ id: 'a b' }), 'bad_identifier /id');
	assert.equal(refusal({ name: 'Alpha' }, limits), null);
	assert.equal(refusal({ name: 'Alphas' }, limits), 'too_long /name');
	assert.equal(refusal({ name: '' }), 'bad_text /name');
	assert.equal(refusal({ name: 'a\nb' }), 'bad_text /name');
	assert.equal(refusal({ name: 5 }), 'bad_type /name');
	assert.equal(refusal({ origin: 'local' }), null);
	assert.equal(refusal({ origin: 'import' }), null);
	assert.equal(refusal({ origin: 'store' }), 'bad_enum /origin');
	assert.equal(refusal({ origin: 5 }), 'bad_type /origin');
});

test('the images are named PNG files in whole base64 groups', () => {
	const one = (data, limits) => refusal({ images: { pic: data } }, limits);
	assert.equal(refusal({ images: {} }), null);
	assert.equal(refusal({ images: [] }), 'not_object /images');
	assert.equal(refusal({ images: null }), 'not_object /images');
	assert.equal(refusal({ images: { 'a/b': PNG + 'A' } }), 'bad_identifier /images/a~1b');
	assert.equal(one(5), 'bad_type /images/pic');
	for (const data of [PNG + 'A', PNG + '=', PNG + 'AAA==', PNG + '+/9zZ'])
		assert.equal(one(data), null, data);
	for (const data of [
		'',
		PNG,
		PNG + 'AA',
		PNG + '!',
		PNG + '!AAA' + 'A',
		PNG + 'AA===',
		PNG + 'A=AAA',
		'AAAA',
		'AAAAA' + PNG
	]) {
		assert.equal(one(data), 'bad_image /images/pic', data);
	}
	assert.equal(one(PNG + 'A', { image_base64_bytes: 12 }), null);
	assert.equal(one(PNG + 'A', { image_base64_bytes: 11 }), 'too_long /images/pic');
});

test('the images are bounded, and the first bad name in order is told', () => {
	const limits = { images_max: 2 };
	const image = PNG + 'A';
	assert.equal(refusal({ images: { a: image, b: image } }, limits), null);
	assert.equal(
		refusal({ images: { a: image, b: image, c: image } }, limits),
		'too_many_images /images'
	);
	assert.equal(refusal({ images: { z: 1, m: 2, a: image } }), 'bad_type /images/m');
});

test('a check needs the decoded catalogue, the vocabulary and the timings', () => {
	const catalogueError = {
		message: 'workflow_model: the catalogue is not the decoded steps.json'
	};
	const contextError = {
		message: 'workflow_model: a check needs the send_keys vocabulary and the timings'
	};
	const check = (catalogue, context) => () =>
		Model.validateFile({ schema_version: 1, workflows: [] }, catalogue, context);
	for (const catalogue of [
		null,
		'steps',
		{ ...CATALOGUE, kinds: undefined },
		{ ...CATALOGUE, limits: [] }
	]) {
		assert.throws(check(catalogue, CONTEXT), catalogueError);
	}
	for (const context of [
		null,
		undefined,
		{ timings: TIMINGS },
		{ vocabulary: VOCABULARY },
		{ vocabulary: VOCABULARY, timings: 600000 }
	]) {
		assert.throws(check(CATALOGUE, context), contextError);
	}
	assert.doesNotThrow(check(CATALOGUE, CONTEXT));
});
