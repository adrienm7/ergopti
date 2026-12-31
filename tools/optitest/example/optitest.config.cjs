// optitest.config.cjs

'use strict';

module.exports = {
	base: 'origin/dev',
	record: 'checks/record.json',
	durations: 'checks/durations.json',
	groups: { quick: { first: true } },
	checks: [
		{ id: 'prices', run: ['node', 'checks/prices.cjs'] },
		{ id: 'words', run: ['node', 'checks/words.cjs'] },
		{ id: 'style', run: ['node', 'checks/style.cjs'], group: 'quick' }
	],
	rules: [{ files: /[.]css$/, run: ['quick'], why: 'the look of the shop changed' }]
};
