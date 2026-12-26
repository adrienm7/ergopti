// tools/test/svelte-site/server/site-routes-data.test.mjs

/**
 * ==============================================================================
 * MODULE: Site Build Data Readers
 * DESCRIPTION:
 * The AI catalogue, the build kind, the app's languages and the packages of a
 * language, read from doubles of the files the app ships.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import { resolve } from 'node:path';
import { test } from 'node:test';
import { loadSite } from '../support/site-routes-loader.mjs';

/** The driver-files reader over virtual JSON files keyed by their path. */
function driverFiles(files, locales = {}) {
	return {
		repoPaths: { abs: (...parts) => resolve('/repo', ...parts) },
		readJson: (path) => {
			assert.ok(Object.hasOwn(files, path), `unexpected read of ${path}`);
			return structuredClone(files[path]);
		},
		readLocale: (code) => locales[code]
	};
}

/** The shared tree as the path double names it: by its id. */
const SHARED = 'ergoptia.shared';
const AI = `/repo/${SHARED}/ai/data`;

/** The AI module over a catalogue and provider list. */
async function ai(models, providers = {}) {
	const mod = await loadSite('lib/server/ai-catalogue.server.js', {
		'./driver-files.server.js': driverFiles(
			{
				[`${AI}/models.json`]: models,
				[`${AI}/api_providers.json`]: providers,
				[`${AI}/profiles.json`]: [{ id: 'a', batch: 1 }, { id: 'b' }],
				[`${AI}/defaults.json`]: {
					llm_debounce_ms: 1,
					llm_num_predictions: 2,
					llm_context_length: 3,
					llm_ollama_port: 4,
					extra: 0
				},
				[`${AI}/mlx_server.json`]: { port: 5, host: 'x' }
			},
			{
				fr: { 'llm.profile.a.label': 'Un' },
				en: { 'llm.profile.a.label': 'One' }
			}
		)
	});
	return mod;
}

const provider = (label, ...families) => ({
	label,
	families: families.map(([name, ...totals]) => ({
		label: name,
		models: totals.map((total) => ({ parameters: { total } }))
	}))
});

test('each provider is summed up and sorted by its number of models', async () => {
	const { aiData, aiModelCount } = await ai(
		[
			{ label: 'Bare' },
			provider('Small', ['s1', '350 M', 'unknown']),
			{
				label: 'Big',
				families: [
					{ label: 'f1', models: [{ parameters: { total: '30.53B' } }, {}, { parameters: {} }] },
					{ label: 'f2', models: [{ parameters: { total: '1.2b' } }] },
					{ label: 'f3' }
				]
			}
		],
		{}
	);
	const data = aiData();
	assert.deepEqual(data.aiProviders, [
		{ name: 'Big', modelCount: 4, familyCount: 3, families: 'f1, f2, f3', range: '1.2 B → 31 B' },
		{ name: 'Small', modelCount: 2, familyCount: 1, families: 's1', range: '350 M → 350 M' },
		{ name: 'Bare', modelCount: 0, familyCount: 0, families: '', range: null }
	]);
	assert.equal(data.aiTotalProviders, 3);
	assert.equal(data.aiTotalModels, 6);
	assert.equal(data.aiTotalFamilies, 4);
	assert.deepEqual(data.aiParamRange, { min: '350 M', max: '31 B' });
	assert.equal(aiModelCount(), 6);
});

test('parameter counts are read in their unit and printed by their size', async () => {
	for (const [total, printed] of [
		['500K', '1 M'],
		['2500 k', '3 M'],
		['350M', '350 M'],
		['350  m', '350 M'],
		['999M', '999 M'],
		['7', '7 B'],
		['7B', '7 B'],
		['1B', '1 B'],
		['1.25', '1.3 B'],
		['9.5 B', '9.5 B'],
		['10.04B', '10 B'],
		['10.5B', '11 B'],
		['30B', '30 B'],
		['about 3.5 billion', '3.5 B'],
		['1500M', '1.5 B']
	]) {
		const { aiData } = await ai([provider('p', ['f', total])]);
		assert.deepEqual(aiData().aiParamRange, { min: printed, max: printed }, total);
		assert.equal(aiData().aiProviders[0].range, `${printed} → ${printed}`, total);
	}
	for (const total of [null, undefined, '', 'many', 'B']) {
		const { aiData } = await ai([provider('p', ['f', total, '2B'])]);
		assert.equal(aiData().aiProviders[0].range, '2 B → 2 B', String(total));
		assert.deepEqual(aiData().aiParamRange, { min: '2 B', max: '2 B' }, String(total));
	}
});

test('the range spans every provider, whatever the order of the models', async () => {
	const { aiData } = await ai([
		provider('a', ['f', '5B', '8B', '2B', '3B']),
		provider('b', ['g', '3B'])
	]);
	assert.deepEqual(aiData().aiParamRange, { min: '2 B', max: '8 B' });
	assert.equal(aiData().aiProviders[0].range, '2 B → 8 B');
});

test('online providers come in the driver order, profiles with both labels, and the defaults', async () => {
	const { aiData } = await ai([], {
		provider_order: ['two', 'gone', 'one'],
		providers: {
			one: { label: 'One', default_model: 'm1' },
			two: { label: 'Two' }
		}
	});
	const data = aiData();
	assert.deepEqual(data.apiProviders, [
		{ id: 'two', label: 'Two', defaultModel: '' },
		{ id: 'one', label: 'One', defaultModel: 'm1' }
	]);
	assert.deepEqual(data.aiProfiles, [
		{ id: 'a', label: 'Un', labelEn: 'One', batch: true },
		{ id: 'b', label: 'b', labelEn: 'b', batch: false }
	]);
	assert.deepEqual(data.llmDefaults, {
		debounceMs: 1,
		numPredictions: 2,
		contextLength: 3,
		ollamaPort: 4,
		mlxPort: 5
	});
	assert.deepEqual((await ai([], {})).aiData().apiProviders, []);
	assert.deepEqual((await ai([], { provider_order: ['x'] })).aiData().apiProviders, []);
});

test('a build under a base path is a copy', async () => {
	const saved = process.env.BASE_PATH;
	try {
		delete process.env.BASE_PATH;
		const site = await loadSite('lib/server/build.server.js');
		assert.deepEqual([site.BASE, site.IS_COPY], ['', false]);
		process.env.BASE_PATH = '/dev';
		const copy = await loadSite('lib/server/build.server.js');
		assert.deepEqual([copy.BASE, copy.IS_COPY], ['/dev', true]);
	} finally {
		if (saved === undefined) delete process.env.BASE_PATH;
		else process.env.BASE_PATH = saved;
	}
});

test('the languages of the app are named in the app order', async () => {
	const root = `/repo/${SHARED}/core/i18n/data`;
	const { appLanguages } = await loadSite('lib/server/languages.server.js', {
		'./driver-files.server.js': driverFiles({
			[`${root}/locale_names.json`]: { locales: { a: { name: 'Aa' }, b: { name: 'Bb' } } },
			[`${root}/locale_order.json`]: { order: ['b', 'a'] }
		})
	});
	assert.deepEqual(appLanguages(), [
		{ code: 'b', name: 'Bb' },
		{ code: 'a', name: 'Aa' }
	]);
});

test('the packages are given in the language of the page', async () => {
	const packages = [
		{
			name: 'p',
			description: 'In English : yes',
			readme: { sections: ['en section'] },
			translations: { fr: { description: 'En français : oui', sections: ['section fr'] } }
		}
	];
	const { packagesIn } = await loadSite('lib/server/packages.server.js', {
		'./data.server.js': { content: { packages } }
	});
	for (const lang of [undefined, 'en'])
		assert.deepEqual(packagesIn(lang), [{ ...packages[0], sections: ['en section'] }]);
	assert.deepEqual(packagesIn('fr'), [
		{ ...packages[0], description: 'En français\u00a0: oui', sections: ['section fr'] }
	]);
});
