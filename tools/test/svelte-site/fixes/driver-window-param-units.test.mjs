// tools/test/svelte-site/fixes/driver-window-param-units.test.mjs

/**
 * ==============================================================================
 * MODULE: Driver Window Parameter Units
 * DESCRIPTION:
 * A parameter count in thousands must reach the embedded model browser in
 * billions: "500K" was read as 500 billion.
 * ==============================================================================
 */

import assert from 'node:assert/strict';

import { load, run, test } from '../support/site-lib-loader.mjs';

const host = await load('js/driverWindowHost.js');

test('a count in thousands, millions or billions is read in billions', async () => {
	const totals = ['500K', '500 k', '350M', '7B', '7'];
	const catalog = [
		{
			label: 'P',
			families: [
				{ label: 'F', models: totals.map((total) => ({ name: total, parameters: { total } })) }
			]
		}
	];
	globalThis.fetch = async (url) => ({
		ok: true,
		json: async () => (url.endsWith('models.json') ? catalog : {})
	});
	let rows;
	await host.hostDriverWindow(
		{ injectModels: (payload) => (rows = payload.models) },
		'model_browser',
		{ asset: (file) => file }
	);
	assert.deepEqual(
		rows.map((row) => row.params_b),
		[0.0005, 0.0005, 0.35, 7, 7]
	);
});

await run('driver-window-param-units');
