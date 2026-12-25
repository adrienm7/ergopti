// tools/test/svelte-site/fixes/site-live-wpm-loop.test.mjs

/**
 * ==============================================================================
 * MODULE: Live Speed Demo Loop
 * DESCRIPTION:
 * The demo's editor only ever holds the beginning of its message: a new loop
 * starts from an empty field and keeps its first characters
 * (site-live-wpm-loop).
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import { openSite, run } from '../../../mutation/modules/svelte-site/index.mjs';
import siteNames from '../support/site-names.cjs';

const { APP_ROUTE } = siteNames;

const MESSAGE =
	'Bonjour Madame, je vous écris pour par exemple convenir d’un rendez-vous ' +
	'la semaine prochaine, si vos disponibilités le permettent.';
const TICK_MS = 130;

await run('site live speed loop', async () => {
	const view = await openSite().mount(
		`routes/${APP_ROUTE}/LiveWpm.svelte`,
		{},
		{ clock: '2026-01-01T00:00:00Z' }
	);
	const field = view.page.locator('.le-text');
	const seen = [];
	// Two whole loops, one tick at a time.
	for (let tick = 0; tick < 200; tick += 1) {
		await view.page.clock.runFor(TICK_MS);
		seen.push(await field.textContent());
	}
	for (const text of seen) assert.ok(MESSAGE.startsWith(text), `not the message: « ${text} »`);
	const whole = seen.indexOf(MESSAGE);
	assert.ok(whole >= 0, 'the whole message is shown');
	const restart = seen.findIndex((text, at) => at > whole && text !== MESSAGE);
	assert.equal(seen[restart], 'B', 'the next loop starts from an empty field');
	assert.ok((restart - whole) * TICK_MS >= 950, 'the whole message stays while its tag is lit');
});
