// tools/test/svelte-site/components/component-pledge.test.mjs

/**
 * ==============================================================================
 * MODULE: Pledge Test
 * DESCRIPTION:
 * « No ads, no subscription, no account, no tracking » is never said alone: the
 * home page, the page of the app and that of the phone keyboard give, beside it,
 * the source code and the parts of the site that tell what is kept and sent.
 * ==============================================================================
 */

import { run } from '../../../mutation/modules/svelte-site/index.mjs';
import { assert, elements, languagePage, texts } from '../support/component-page.mjs';

const CODE = 'https://code.test/tree';

await run('pledge', async () => {
	for (const language of ['en', 'fr']) {
		const page = await languagePage(language);
		const { t, navigation } = page;
		const privacy = `${navigation.ROUTES.app}#privacy`;
		const out = await page.html('lib/components/site/Pledge.svelte', {
			text: 'What stays.',
			code: CODE,
			proofs: [{ route: privacy, label: 'Kept' }]
		});
		assert.deepEqual(texts(out, 'p'), [`${t('pledge.never')} ${t('pledge.ever')}`, 'What stays.']);
		assert.deepEqual(
			elements(out, 'a').map((a) => [a.attributes.href, a.text]),
			[
				[CODE, t('pledge.code')],
				[language === 'en' ? privacy : `/fr${privacy}`, 'Kept']
			]
		);
	}
});
