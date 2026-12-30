// packages/services/ai/tests/common/integration/catalog_choices.test.js

/**
 * ==============================================================================
 * MODULE: Model Catalogue Choices Tests
 * DESCRIPTION:
 * What the entry gives is what the catalogue says, in its order: the address and
 * the model of each provider, the memory of each model, and the models that fit.
 *
 * ROOT CAUSE ENCODED:
 * A model offered to a computer without the memory for it downloads for an hour,
 * then does not start.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { test } = require('node:test');
const { listLocalServers, listModels, listProviders } = require('../../../src/common/index.js');
const providers = require('../../../catalog/common/api_providers.json');
const servers = require('../../../catalog/common/local_servers.json');
const makers = require('../../../catalog/common/models.json');

test('a provider keeps its place, its address, its dialect and its model', () => {
	assert.deepEqual(
		listProviders().map(({ id }) => id),
		providers.provider_order
	);
	for (const { id, label, baseUrl, defaultModel, format } of listProviders()) {
		const said = providers.providers[id];
		assert.deepEqual([label, format], [said.label, said.format]);
		assert.equal(baseUrl, said.base_url ? said.base_url : null, id);
		assert.equal(defaultModel, said.default_model ? said.default_model : null, id);
	}
	assert.ok(listProviders().some(({ defaultModel }) => defaultModel === null));
	assert.ok(listProviders().some(({ defaultModel }) => defaultModel));
});

test('a local server keeps its place and its address', () => {
	assert.deepEqual(
		listLocalServers(),
		servers.server_order.map((id) => ({
			id,
			label: servers.servers[id].label,
			baseUrl: servers.servers[id].base_url
		}))
	);
});

/** Every model of the catalogue with an engine to run it, by name. */
const catalogued = makers.flatMap((maker) =>
	maker.families.flatMap((family) =>
		family.models.map((model) => ({ maker: maker.label, family: family.label, model }))
	)
);

test('a model says its maker, its family and what each engine asks for', () => {
	const runnable = catalogued.filter(({ model }) =>
		Object.values(model.hardware_requirements ?? {}).some(Boolean)
	);
	assert.deepEqual(
		listModels(),
		runnable.map(({ maker, family, model }) => ({
			name: model.name,
			maker,
			family,
			type: model.type,
			memory: Object.fromEntries(
				Object.entries(model.hardware_requirements).map(([engine, needs]) => [
					engine,
					{ downloadGb: needs.download_gb, ramGb: needs.ram_gb }
				])
			),
			urls: model.urls
		}))
	);
});

test('a model fits in exactly the memory it needs, on the engine asked for', () => {
	for (const engine of ['ollama', 'mlx']) {
		const model = listModels({ engine })[0];
		const { ramGb } = model.memory[engine];
		const names = (maxRamGb) => listModels({ engine, maxRamGb }).map(({ name }) => name);
		assert.ok(names(ramGb).includes(model.name), engine);
		assert.ok(!names(ramGb - 0.01).includes(model.name), engine);
		assert.ok(listModels({ engine }).every(({ memory }) => memory[engine]));
	}
	const smallest = Math.min(
		...listModels().flatMap(({ memory }) => Object.values(memory).map(({ ramGb }) => ramGb))
	);
	assert.ok(listModels({ maxRamGb: smallest }).length > 0, 'one engine that fits is enough');
	assert.deepEqual(listModels({ maxRamGb: smallest - 0.01 }), []);
});

test('a model one engine alone runs is offered for it alone, one without a need for none', (t) => {
	const model = (name, hardware_requirements) => ({
		name,
		type: 'chat',
		hardware_requirements,
		urls: {}
	});
	makers.push({
		label: 'Planted',
		families: [
			{
				label: 'Planted',
				models: [model('alone', { ollama: { download_gb: 1, ram_gb: 2 } }), model('unknown')]
			}
		]
	});
	t.after(() => makers.pop());
	const planted = (filter) =>
		listModels(filter)
			.filter(({ maker }) => maker === 'Planted')
			.map(({ name }) => name);
	assert.deepEqual(planted(), ['alone']);
	assert.deepEqual(planted({ engine: 'ollama' }), ['alone']);
	assert.deepEqual(planted({ engine: 'mlx' }), []);
});
