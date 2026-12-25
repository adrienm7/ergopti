// packages/services/ai/tests/common/integration/catalog.test.js

/**
 * ==============================================================================
 * MODULE: Model Catalogue Tests
 * DESCRIPTION:
 * The entry npm receives describes every provider, server and model of the
 * catalogue completely, and its filters keep what fits.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { test } = require('node:test');
const { listLocalServers, listModels, listProviders } = require('../../../src/common/index.js');

test('every provider and server has a name and an address', () => {
	for (const list of [listProviders(), listLocalServers()]) {
		assert.ok(list.length > 10);
		for (const { id, label, baseUrl } of list)
			assert.ok(label && (baseUrl === null || /^https?:/.test(baseUrl)), id);
	}
	const open = listProviders().filter(({ baseUrl }) => baseUrl === null);
	assert.deepEqual(
		open.map(({ id }) => id),
		['openai_compat'],
		'only the user can say where a compatible server is'
	);
	assert.ok(listProviders().every(({ format }) => format));
});

test('every model says who made it, what it needs and where it is', () => {
	const models = listModels();
	assert.ok(models.length > 20);
	for (const { name, maker, family, type, memory, urls } of models) {
		assert.ok(name && maker && family && type && urls, name);
		for (const { downloadGb, ramGb } of Object.values(memory))
			assert.ok(downloadGb > 0 && ramGb > 0, name);
	}
});

test('a filter keeps what the engine runs in that memory', () => {
	const small = listModels({ engine: 'ollama', maxRamGb: 4 });
	assert.ok(small.length > 0 && small.length < listModels({ engine: 'ollama' }).length);
	assert.ok(small.every(({ memory }) => memory.ollama.ramGb <= 4));
	assert.deepEqual(listModels({ maxRamGb: 0 }), []);
});
