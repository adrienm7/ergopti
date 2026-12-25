// tools/test/svelte-site/fixes/site-platforms-counts.test.mjs

/**
 * ==============================================================================
 * MODULE: Platform Table Counts
 * DESCRIPTION:
 * Each inventory of the platforms section says in its title how many rows its
 * table lists (site-platforms-counts).
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import { elements, openSite, run } from '../../../mutation/modules/svelte-site/index.mjs';

await run('site platform table counts', async () => {
	const view = await openSite().mount('routes/ergoptia/Platforms.svelte', { macosApps: [] });
	const tables = await view.page.locator('details.table-wrap').all();
	assert.equal(tables.length, 5);
	for (const table of tables) {
		await table.locator('summary').click();
		await table.locator('tbody tr').first().waitFor();
		const title = await table.locator('summary').textContent();
		const [, count] = /\((\d+)\)/.exec(title);
		const rows = await table.locator('tbody > tr').count();
		assert.equal(Number(count), rows, title.trim());
	}
});
