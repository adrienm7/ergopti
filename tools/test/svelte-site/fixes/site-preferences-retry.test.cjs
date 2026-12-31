// tools/test/svelte-site/fixes/site-preferences-retry.test.cjs

/**
 * ==============================================================================
 * MODULE: Reading Settings Retry
 * DESCRIPTION:
 * A settings script that failed to load is asked for again at the next use,
 * instead of the dialog failing until the page is reloaded
 * (site-preferences-retry).
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { Element, settle, run, check } = require('../support/site-static-page.cjs');

check(async () => {
	const asked = [];
	const themes = new Element('fieldset', { dataset: { theme: 'theme' } });
	themes.on('input', { value: 'auto' });
	themes.querySelector = () => ({ value: 'auto' });
	const status = new Element('p');
	const button = new Element('button');
	const dialog = new Element('dialog', {
		dataset: { owner: '/a11y.js', prefix: 'data-a11y-', refused: 'refused', missing: 'missing' },
		showModal() {}
	})
		.on('form', new Element('form', { elements: [] }))
		.on('[role=status]', status);
	const languages = new Element('details', { open: false });
	const window = {};
	const head = {
		append: (script) => {
			asked.push(script);
			const first = asked.length === 1;
			script.remove = () => {};
			setImmediate(() => {
				if (first) return script.onerror();
				window.ErgoptiA11yPrefs = { read: () => ({}), save: () => true };
				script.onload();
			});
		}
	};
	const document = new Element('document', {
		documentElement: new Element('html', { getAttributeNames: () => [] }),
		head,
		createElement: (tag) => new Element(tag)
	})
		.on('.themes', themes)
		.on('.settings', dialog)
		.on('.settings-button', button)
		.on('.search-button', new Element('a'))
		.on('.search-dialog')
		.on('.language', languages);
	run('site.js', {
		window,
		document,
		localStorage: { getItem: () => null },
		location: { hash: '' },
		matchMedia: () => ({ matches: true }),
		addEventListener() {}
	});
	const open = async () => {
		await button.emit('click');
		await settle();
	};
	await open();
	assert.equal(status.textContent, 'missing');
	await open();
	assert.equal(asked.length, 2, 'the script is asked for again');
	assert.equal(status.textContent, '');
});
