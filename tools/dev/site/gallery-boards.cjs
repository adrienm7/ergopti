// tools/dev/site/gallery-boards.cjs

/**
 * ==============================================================================
 * MODULE: Gallery Keyboards
 * DESCRIPTION:
 * Draws the keyboard pictures of README.md and docs/gallery.md from the layout
 * registry with @ergopti/keyviz and its stylesheet, so they always carry the
 * site's look and the layout's real keys:
 *   node ./tools/dev/site/gallery-boards.cjs
 * A shell command of a maintainer: it needs Playwright's Chromium, and its PNG
 * files are committed.
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const repoPaths = require('../../lib/repo-paths.cjs');

/** Each picture: its layout, the layer it shows and the modifier it shows held. */
const PICTURES = Object.freeze([
	{ name: 'layout-base', layout: 'ergopti', options: { slots: ['base', 'shift'], keycap: true } },
	{ name: 'layout-altgr', layout: 'ergopti', options: { single: 'option' }, held: ['AltRight'] },
	{
		name: 'layout-ctrl',
		layout: 'ergopti',
		options: { single: 'control' },
		held: ['ControlLeft', 'ControlRight']
	},
	{
		name: 'layout-plus',
		layout: 'ergopti_plus',
		options: { slots: ['base', 'shift'], keycap: true }
	}
]);
const WIDTH = 1000;

async function main() {
	const keyviz = await import('@ergopti/keyviz');
	const { chromium } = require('playwright');
	const css = fs.readFileSync(
		repoPaths.abs('packages', 'layout/keyviz/src/web/keyviz.css'),
		'utf8'
	);
	const index = JSON.parse(
		fs.readFileSync(repoPaths.abs('layouts.registry', 'index.json'), 'utf8')
	);
	const browser = await chromium.launch();
	try {
		const page = await browser.newPage({
			viewport: { width: WIDTH, height: WIDTH },
			deviceScaleFactor: 2
		});
		for (const { name, layout, options, held = [] } of PICTURES) {
			const entry = index.layouts.find(({ id }) => id === layout);
			if (!entry) throw new Error(`gallery-boards: the registry has no layout ${layout}`);
			const text = fs.readFileSync(repoPaths.abs('layouts.registry', entry.file), 'utf8');
			const model = keyviz.parseKeylayout(text, { convention: entry.keycode_convention });
			const view = keyviz.buildViewModel(model, keyviz.getGeometry('iso'), {
				...options,
				keys: Object.fromEntries(held.map((id) => [id, { pressed: true }])),
				name: entry.name
			});
			await page.setContent(
				`<style>${css} body { margin: 0; background: #ffffff; } .keyviz-root { padding: 1rem; }</style>` +
					`<div class="keyviz-root" data-theme="light" data-colors="fingers">${keyviz.renderSvg(view)}</div>`
			);
			await page
				.locator('.keyviz-root')
				.screenshot({ path: repoPaths.abs('docs', 'media', `${name}.png`) });
		}
	} finally {
		await browser.close();
	}
}

main().catch((error) => {
	console.error(error);
	process.exitCode = 1;
});
