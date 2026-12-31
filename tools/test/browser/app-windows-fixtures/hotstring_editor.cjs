// tools/test/browser/app-windows-fixtures/hotstring_editor.cjs

/**
 * ==============================================================================
 * MODULE: App Windows Fixtures, Personal Hotstrings
 * DESCRIPTION:
 * Fake host of the personal hotstrings' page, and the states its checks walk:
 * its forms, its menus, its displays, its import and its dialogs. See
 * app-windows-fixtures.cjs.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { stringsLoaded } = require('../../lib/app-window-host.cjs');

/** Shows the check boxes of the hotstrings' list, which a narrow window hides. */
async function selectOnNarrow(page) {
	if (await page.locator('.entry-cb >> nth=0').isVisible()) return;
	await page.click('#more-btn');
	await page.click('#select-btn');
}

module.exports = {
	id: 'hotstring_editor',
	bridge: 'hsEditor',
	// The section lists render their labels through the page's translator:
	// the data comes once the strings have landed, as the hosts send it on
	// their navigation-complete callback.
	fill: async (page) => {
		await stringsLoaded(page);
		await page.evaluate(() => {
			const entry = (trigger, output, flags) => ({
				trigger,
				output,
				is_word: false,
				auto_expand: false,
				is_case_sensitive: false,
				final_result: false,
				...flags
			});
			window.initData({
				trigger_char: '★',
				star: '★',
				view: '',
				side_form: true,
				auto_close: false,
				default_priority: 50,
				open_mode: 'menu',
				// Every host states its system and the page refuses to guess it; a
				// system with a template executor keeps the variables panel live.
				platform: 'linux',
				import_detected: [
					{ id: 'espanso', path: '/srv/me/.config/espanso/match' },
					{ id: 'kanata', path: '/srv/me/.config/kanata' }
				],
				// Categories open collapsed; these two carry the fold state a
				// click leaves, so the audit reaches the rows and their controls.
				sections: [
					{
						name: 'signatures',
						description: 'Signatures',
						_exp: true,
						entries: [
							entry('sig★', 'Cordialement,\nCamille Martin', { is_word: true }),
							entry('adr★', '12 rue des Lilas, 69003 Lyon', { auto_expand: true })
						]
					},
					{
						name: 'code',
						description: 'Code',
						_exp: true,
						entries: [
							entry('cl★', 'console.log({context});', { is_case_sensitive: true }),
							entry('fn★', 'function () {}', { final_result: true, priority: 80 })
						]
					}
				]
			});
		});
	},
	ready: '.entry-row',
	states: [
		{
			name: 'entry form',
			enter: async (page) => {
				await page.click('.btn-add');
				await page.locator('#entry-modal.on').waitFor();
			}
		},
		{
			// The variables and actions panel, ticked and open: its hidden content
			// (every variable, filter and example, the key and date helpers) is
			// measured by the scan, not skipped as a collapsed disclosure.
			name: 'entry form with the template panel open',
			enter: async (page) => {
				await page.click('.btn-add');
				await page.locator('#entry-modal.on').waitFor();
				await page.check('#cb-template');
				await page.click('#tpl-panel > summary');
				await page.locator('#tpl-panel[open] .tpl-item').first().waitFor();
			}
		},
		{
			// The import from another application as it opens: the tools found on
			// this computer, the drop zone, the paste field and each tool's folder.
			name: 'import',
			enter: async (page) => {
				await page.click('#more-btn');
				await page.click('#import-btn');
				await page.locator('#import-modal.on').waitFor();
				await page.click('.import-paste > summary');
				await page.click('.import-where > summary');
			}
		},
		{
			// Its preview: a script read as hotstrings and as remaps, a conflict
			// and its resolution, advice, a skipped snippet and an unknown file.
			name: 'import preview',
			enter: async (page, speech) => {
				await page.click('#more-btn');
				await page.click('#import-btn');
				await page.locator('#import-modal.on').waitFor();
				const text = (name, lines) => ({
					name,
					mimeType: 'text/plain',
					buffer: Buffer.from(lines.join('\n'))
				});
				await page.setInputFiles('#import-files', [
					text('mine.ahk', [
						'::sig★::Bien à vous',
						'::the::them',
						'::btw::by the way',
						':X:run::MsgBox "x"',
						// No tap-hold equivalent: the settings to copy would name a TOML
						// table, which the raw locale key search takes for a key.
						'a::b',
						'^j::Send "x"'
					]),
					text('unknown.bin', ['nothing here'])
				]);
				await page.locator('.import-table').nth(1).waitFor();
				// The status names the sources read: the next click must not cut it
				// off before it is said (Orca missed it).
				if (speech) await speech.settle();
				await page.click('#import-skipped-0 > summary');
			}
		},
		{
			name: 'section form',
			enter: async (page) => {
				await page.click('#more-btn');
				await page.click('#more-menu button[onclick="showAddSec()"]');
				await page.locator('#sec-modal.on').waitFor();
			}
		},
		...[
			['display menu', '#view-btn', '#view-menu'],
			['actions menu', '#more-btn', '#more-menu'],
			['menu of a hotstring', '.e-more >> nth=0', '#row-menu'],
			['menu of a section', '.sec-more >> nth=0', '#row-menu']
		].map(([name, button, panel]) => ({
			name,
			enter: async (page) => {
				await page.click(button);
				await page.locator(panel).waitFor();
			}
		})),
		...['text', 'compact', 'full'].map((view) => ({
			name: `display ${view}`,
			enter: async (page) => {
				await page.click('#view-btn');
				await page.click(`#view-menu label:has(input[value="${view}"])`);
				await page.keyboard.press('Escape');
				await page.locator('#view-menu').waitFor({ state: 'hidden' });
			}
		})),
		{
			name: 'search',
			enter: async (page) => {
				await page.fill('#search-input', 'sig');
				await page.locator('#search-clear').waitFor();
			}
		},
		{
			// The row's checkbox answers on its whole 44 px label (WCAG 2.5.5),
			// not only on its 14 px box: a click on the label's edge selects
			// the row and opens no entry.
			name: 'selection',
			enter: async (page) => {
				await selectOnNarrow(page);
				await page.locator('.entry-cb-wrap >> nth=0').click({ position: { x: 2, y: 2 } });
				await page.locator('#bulk-bar').waitFor({ timeout: 5000 });
				assert.ok(await page.isChecked('.entry-cb >> nth=0'), 'The label selects its row');
				assert.equal(
					await page.locator('#entry-modal.on').count(),
					0,
					'A click on the checkbox label opens no entry'
				);
			}
		},
		{
			// Deleting the selection asks first; the dialog takes the focus.
			name: 'confirmation',
			enter: async (page) => {
				await selectOnNarrow(page);
				await page.check('.entry-cb >> nth=0');
				await page.click('.btn-bulk-del');
				await page.locator('#confirm-modal.on').waitFor();
				await page.waitForFunction(() =>
					document.getElementById('confirm-modal').contains(document.activeElement)
				);
			}
		},
		{
			// Saving a trigger that already exists asks first, with a warning
			// heading that names the dialog: the confirmation's one hidden
			// heading, which only this state renders.
			name: 'duplicate trigger',
			enter: async (page) => {
				await page.click('.btn-add');
				await page.locator('#entry-modal.on').waitFor();
				await page.click('#e-trig');
				await page.keyboard.type('sig★');
				await page.click('#e-out');
				await page.keyboard.type('Bonjour');
				await page.click('button[onclick="saveEntry(false)"]');
				await page.locator('#confirm-modal.on').waitFor();
				await page.locator('#confirm-title').waitFor({ state: 'visible' });
			}
		},
		{
			// The keyboard alone opens an entry: Enter on its trigger (WCAG 2.1.1).
			name: 'keyboard edit',
			enter: async (page) => {
				await page.focus('.trig-lbl');
				await page.keyboard.press('Enter');
				await page.locator('#entry-modal.on').waitFor();
			}
		},
		{
			// The keyboard alone reorders the sections, as a drag does (WCAG
			// 2.1.1, 2.5.7): ArrowDown on a section's handle moves it down, the
			// focus follows it and a status says where it stands.
			name: 'keyboard move',
			enter: async (page) => {
				const order = () =>
					page.evaluate(() =>
						Array.from(document.querySelectorAll('.sec-title'), (title) => title.textContent)
					);
				const before = await order();
				// A narrow window shows no handle: the menu of the section moves it.
				if (await page.locator('#dh-0').isHidden()) {
					await page.focus('#sc-0 .sec-more');
					await page.keyboard.press('Enter');
					await page.focus('#row-menu .icon-down');
					await page.keyboard.press('Enter');
					assert.deepEqual(await order(), [before[1], before[0], ...before.slice(2)]);
					assert.ok(
						await page.evaluate(() => document.activeElement.matches('#sc-1 .sec-more')),
						'The focus did not follow the section'
					);
					return;
				}
				await page.focus('#dh-0');
				await page.keyboard.press('ArrowDown');
				const after = await order();
				if (after.join('|') !== [before[1], before[0], ...before.slice(2)].join('|'))
					throw new Error('ArrowDown did not move the first section down: ' + after.join(', '));
				const focused = await page.evaluate(() => document.activeElement.id);
				if (focused !== 'dh-1') throw new Error('The focus did not follow the section: ' + focused);
				const status = await page.locator('#move-status').textContent();
				if (!status.includes(before[0]) || !status.includes('2'))
					throw new Error('The move is not announced: ' + status);
				await page.keyboard.press('ArrowUp');
				if ((await order()).join('|') !== before.join('|'))
					throw new Error('ArrowUp did not move the section back');
			}
		}
	]
};
