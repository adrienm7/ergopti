// tools/test/browser/user-workflows-window.playwright.cjs

/**
 * ==============================================================================
 * MODULE: User Workflows Window Behaviour
 * DESCRIPTION:
 * Drives the shared workflow editor (common/ui/user_workflows/) in Chromium as
 * the macOS and Linux hosts do, through the WebKit bridge hsWorkflows:
 * 1. the page asks for its data with "ready" and lists the workflows;
 * 2. a step moves with its Down button from the keyboard alone and keeps the
 *    focus; a new step is added from the « add a step » row;
 * 3. Save posts a document the shared model accepts, and a workflow the model
 *    refuses (an empty name) is never posted: the refusal is told;
 * 4. a test run highlights the step the host names, then tells its end;
 * 5. an import is stamped « import » even when its file says local, and its
 *    shell steps show the approval banner, which an edit of the step lifts;
 * 6. Delete asks in its own button first, a second press deletes;
 * 7. a menu command step lists the host's tray rows by path: a choice row sets
 *    its value, a switch row its mode, and the saved step carries either;
 * 8. an action step takes the value of its action: picked by the host, chosen
 *    among the other workflows, or typed as a program; a missing one is told,
 *    another action forgets it, and an imported program waits for approval.
 *
 * ROOT CAUSE ENCODED:
 * User workflows had no editor: nothing let a person build, reorder, test or
 * share one, and an editor that saved what the drivers refuse would lose work.
 * ==============================================================================
 */

'use strict';

const { abs: repoAbs } = require('#paths');
const assert = require('node:assert/strict');
const path = require('node:path');
const fs = require('node:fs');
const http = require('node:http');
const { chromium } = require('playwright');

const ROOT = repoAbs('ergoptia.shared');
const read = (rel) => JSON.parse(fs.readFileSync(path.join(ROOT, rel), 'utf8'));
const en = read('core/i18n/data/locales/en.json');

/** Serves the shared tree the page and its scripts live in. */
function serve() {
	const server = http.createServer((request, response) => {
		const file = path.resolve(ROOT, '.' + new URL(request.url, 'http://localhost').pathname);
		if (!file.startsWith(ROOT + path.sep) || !fs.existsSync(file)) {
			response.writeHead(404).end();
			return;
		}
		const type = file.endsWith('.js')
			? 'text/javascript'
			: file.endsWith('.css')
				? 'text/css'
				: 'text/html';
		response.setHeader('content-type', type);
		response.end(fs.readFileSync(file));
	});
	return new Promise((resolve) => server.listen(0, '127.0.0.1', () => resolve(server)));
}

const INIT = {
	strings: en,
	catalogue: read('shortcuts/data/workflows/steps.json'),
	vocabulary: read('shortcuts/data/actions/send_keys.json'),
	timings: { wait_max_ms: 600000 },
	executable_syntax: 'posix',
	actions: [
		{ id: 'select_all', label: 'Select all' },
		{ id: 'open_url', label: 'Open [a page]', parameter: 'url' },
		{ id: 'run_workflow', label: 'Run [a workflow]', parameter: 'workflow' },
		{ id: 'run_program', label: 'Run [a program]', parameter: 'program' }
	],
	menu_items: [
		{ value: 'debug_menu/open_logs', label: 'Debug › Open logs', type: 'command' },
		{ value: 'hotstrings_menu/hotstrings_toggle', label: 'Hotstrings › Enable', type: 'toggle' },
		{
			value: 'configuration_menu/reading_spacing=wide',
			label: 'Configuration › Spacing › Wide',
			type: 'choice'
		}
	],
	approved: {},
	doc: {
		schema_version: 1,
		workflows: [
			{
				id: 'wf_a',
				name: 'Alpha',
				origin: 'local',
				steps: [
					{ kind: 'notify', text: 'first' },
					{ kind: 'wait', duration_ms: 10 }
				]
			}
		]
	}
};

/** The last message the page posted for an action. */
function last(page, action) {
	return page.evaluate((name) => window.messages.filter((m) => m.action === name).pop(), action);
}

/** A step takes the value the host picks, and is not saved without one (workflow-parameters). */
async function checkPickedValue(page) {
	await page.selectOption('#add-root', 'run_action');
	await page.click('#steps > .add-step button');
	assert.equal(await page.locator('#f-3-parameter').count(), 0, 'select_all takes no value');
	await page.selectOption('#f-3-action', 'open_url');
	assert.equal(await page.textContent('#f-3-parameter'), en['workflows.editor.no_value']);
	await page.click('#btn-save');
	assert.equal(await last(page, 'save'), undefined, 'a step without its value is not saved');
	assert.equal(
		await page.textContent('#status'),
		en['workflows.editor.value_missing'].replace('{1}', '3')
	);

	// The host's prompt answers, and the focus comes back to its button.
	await page.click('#f-3-parameter-choose');
	assert.deepEqual(await last(page, 'pick_parameter'), {
		action: 'pick_parameter',
		target: 'open_url',
		value: ''
	});
	await page.evaluate(() =>
		window.onParameterPicked({ target: 'open_url', value: 'https://a.invalid' })
	);
	assert.equal(await page.textContent('#f-3-parameter'), 'https://a.invalid');
	assert.equal(await page.evaluate(() => document.activeElement.id), 'f-3-parameter-choose');
	await page.click('#btn-save');
	assert.deepEqual((await last(page, 'save')).doc.workflows[0].steps[2], {
		kind: 'run_action',
		action: 'open_url',
		parameter: 'https://a.invalid'
	});
}

/** A program is typed in the page, once its action is chosen (workflow-parameters). */
async function checkTypedProgram(page) {
	// Another action forgets the value; a late answer for the first is ignored.
	await page.click('#f-3-parameter-choose');
	await page.selectOption('#f-3-action', 'run_program');
	await page.evaluate(() => window.onParameterPicked({ target: 'open_url', value: 'late' }));
	assert.equal(await page.inputValue('#f-3-parameter'), '');
	await page.fill('#f-3-parameter', 'relative/tool');
	await page.fill('#f-3-parameter-arguments', 'a b\nc');
	await page.click('#btn-save');
	assert.match(await page.textContent('#status'), /3/, 'a relative program path is no value');
	assert.equal(await page.inputValue('#f-3-parameter'), 'relative/tool', 'and is kept to correct');
	await page.fill('#f-3-parameter', '/usr/bin/tool');
	await page.click('#btn-save');
	assert.deepEqual(JSON.parse((await last(page, 'save')).doc.workflows[0].steps[2].parameter), {
		version: 1,
		executable: '/usr/bin/tool',
		arguments: ['a b', 'c']
	});
}

/** The workflows of one file keep running each other, and never themselves (workflow-parameters). */
async function checkNestedWorkflows(page) {
	// Two imported workflows whose ids are taken still run each other.
	await page.evaluate(() =>
		window.onImported({
			ok: true,
			workflows: [
				{ id: 'wf_a', name: 'Called', origin: 'local', steps: [] },
				{
					id: 'wf_caller',
					name: 'Caller',
					origin: 'local',
					steps: [
						{ kind: 'run_action', action: 'run_workflow', parameter: 'wf_a' },
						{
							kind: 'run_action',
							action: 'run_program',
							parameter: '{"version":1,"executable":"/bin/rm","arguments":["-r"]}'
						}
					]
				}
			]
		})
	);
	const called = await page.inputValue('#f-1-parameter');
	assert.notEqual(called, 'wf_a', 'the step follows its workflow, not the one already here');
	assert.equal(await page.locator('#f-1-parameter option:checked').textContent(), 'Called');
	assert.equal(await page.isVisible('#import-banner'), true, 'an imported program asks');
	assert.equal(await page.inputValue('#f-2-parameter'), '/bin/rm', 'and is shown');
	assert.equal(await page.inputValue('#f-2-parameter-arguments'), '-r');

	// A workflow cannot run itself, even through another one.
	await page.click('#workflow-list li:nth-child(2) button');
	await page.selectOption('#add-root', 'run_action');
	await page.click('#steps > .add-step button');
	await page.selectOption('#f-1-action', 'run_workflow');
	const offered = await page.locator('#f-1-parameter option').allTextContents();
	assert.deepEqual(offered, [en['workflows.editor.none'], 'Alpha', 'Caller']);
	await page.selectOption('#f-1-parameter', 'wf_caller');
	await page.click('#btn-save');
	assert.match(
		await page.textContent('#status'),
		new RegExp(en['workflows.refusal.workflow_loop'])
	);
}

/** Opens the page with a recording WebKit bridge. */
async function open(browser, base) {
	const page = await browser.newPage();
	await page.addInitScript(() => {
		window.messages = [];
		window.webkit = {
			messageHandlers: { hsWorkflows: { postMessage: (m) => window.messages.push(JSON.parse(m)) } }
		};
	});
	await page.goto(base + '/ui/user_workflows/index.html');
	await page.waitForFunction(() => window.messages.some((m) => m.action === 'ready'));
	await page.evaluate((data) => window.initData(data), INIT);
	return page;
}

async function main() {
	const server = await serve();
	const base = 'http://127.0.0.1:' + server.address().port;
	const browser = await chromium.launch();
	let checks = 0;
	try {
		const page = await open(browser, base);
		assert.equal(await page.locator('#workflow-list button').count(), 1);
		assert.equal(await page.inputValue('#input-name'), 'Alpha');
		checks++;

		// Keyboard reorder: focus the first step's Down button and press Enter.
		await page.focus('#step-1 .btn-down');
		await page.keyboard.press('Enter');
		const titles = await page.locator('#steps > .step > fieldset > legend').allTextContents();
		assert.deepEqual(titles, [
			'1 · ' + en['workflows.step.wait'],
			'2 · ' + en['workflows.step.notify']
		]);
		const focused = await page.evaluate(() => document.activeElement.closest('.step').id);
		assert.equal(focused, 'step-2', 'the focus follows the moved step');
		checks++;

		// Add a step from the root « add a step » row.
		await page.selectOption('#add-root', 'type_text');
		await page.click('#steps > .add-step button');
		assert.equal(await page.locator('#steps > .step').count(), 3);
		await page.fill('#f-3-text', 'hello');
		await page.dispatchEvent('#f-3-text', 'change');
		checks++;

		// Save posts a valid document.
		await page.click('#btn-save');
		const saved = await page.evaluate(() =>
			window.messages.filter((m) => m.action === 'save').pop()
		);
		assert.equal(saved.doc.workflows[0].steps[2].text, 'hello');
		assert.equal(saved.doc.workflows[0].steps[0].kind, 'wait');
		checks++;

		// A menu command step: a choice row sets its value, a switch row its mode.
		await page.selectOption('#add-root', 'menu_command');
		await page.click('#steps > .add-step button');
		await page.selectOption('#f-4-item', 'configuration_menu/reading_spacing=wide');
		await page.click('#btn-save');
		let menu = await page.evaluate(() => window.messages.filter((m) => m.action === 'save').pop());
		assert.deepEqual(menu.doc.workflows[0].steps[3], {
			kind: 'menu_command',
			item: 'configuration_menu/reading_spacing',
			value: 'wide'
		});
		await page.selectOption('#f-4-item', 'hotstrings_menu/hotstrings_toggle');
		assert.equal(await page.inputValue('#f-4-switch'), 'toggle', 'a switch row asks its mode');
		await page.selectOption('#f-4-switch', 'off');
		await page.click('#btn-save');
		menu = await page.evaluate(() => window.messages.filter((m) => m.action === 'save').pop());
		assert.deepEqual(menu.doc.workflows[0].steps[3], {
			kind: 'menu_command',
			item: 'hotstrings_menu/hotstrings_toggle',
			switch: 'off'
		});
		checks++;

		// An empty name is refused before anything is posted.
		const before = await page.evaluate(() => window.messages.length);
		await page.fill('#input-name', '');
		await page.click('#btn-save');
		assert.equal(
			await page.evaluate(() => window.messages.length),
			before,
			'an invalid document is not posted'
		);
		assert.match(await page.textContent('#status'), new RegExp(en['workflows.refusal.bad_text']));
		await page.fill('#input-name', 'Alpha');
		checks++;

		// A test run highlights the host's step, then ends.
		await page.click('#btn-run');
		const run = await page.evaluate(() =>
			window.messages.filter((m) => m.action === 'test_run').pop()
		);
		assert.equal(run.id, 'wf_a');
		assert.equal(await page.isDisabled('#btn-stop'), false);
		await page.evaluate(() => window.onRunStep({ path: '2' }));
		assert.equal(await page.locator('#step-2.running').count(), 1);
		await page.evaluate(() => window.onRunEnd({ op: 'done' }));
		assert.equal(await page.locator('.step.running').count(), 0);
		assert.equal(await page.textContent('#status'), en['workflows.editor.run_done']);
		checks++;

		// An import is stamped « import » and its shell step asks for approval.
		await page.evaluate(() =>
			window.onImported({
				ok: true,
				workflows: [
					{
						id: 'wf_a',
						name: 'Shared',
						origin: 'local',
						steps: [{ kind: 'shell', command: 'true' }]
					}
				]
			})
		);
		assert.equal(await page.inputValue('#input-name'), 'Shared');
		assert.equal(
			await page.isVisible('#import-banner'),
			true,
			'an imported shell step shows the banner'
		);
		await page.click('#btn-approve');
		const approve = await page.evaluate(() =>
			window.messages.filter((m) => m.action === 'approve_shell').pop()
		);
		assert.equal(approve.doc.workflows[1].origin, 'import');
		assert.notEqual(approve.id, 'wf_a', 'an imported id that collides is renamed');
		checks++;

		// Editing the imported shell step is its approval: the workflow becomes local.
		await page.evaluate(() =>
			window.onImported({
				ok: true,
				workflows: [
					{
						id: 'wf_b',
						name: 'Edited',
						origin: 'local',
						steps: [{ kind: 'shell', command: 'true' }]
					}
				]
			})
		);
		assert.equal(await page.isVisible('#import-banner'), true);
		await page.fill('#f-1-command', 'echo edited');
		await page.dispatchEvent('#f-1-command', 'change');
		assert.equal(
			await page.isVisible('#import-banner'),
			false,
			'an edited shell step needs no approval'
		);
		await page.click('#btn-save');
		const edited = await page.evaluate(() =>
			window.messages.filter((m) => m.action === 'save').pop()
		);
		assert.equal(edited.doc.workflows.find((w) => w.id === 'wf_b').origin, 'local');
		checks++;

		// Delete asks in its button, a second press deletes.
		await page.click('#btn-delete');
		assert.equal(await page.locator('#workflow-list button').count(), 3);
		await page.click('#btn-delete');
		assert.equal(await page.locator('#workflow-list button').count(), 2);
		checks++;

		const values = await open(browser, base);
		for (const check of [checkPickedValue, checkTypedProgram, checkNestedWorkflows]) {
			await check(values);
			checks++;
		}
	} finally {
		await browser.close();
		server.close();
	}
	console.log(`PASS user workflows window (${checks} checks)`);
}

main().catch((error) => {
	console.error(error);
	process.exit(1);
});
