// tools/test/browser/phone-pages.playwright.cjs

/**
 * ==============================================================================
 * MODULE: Pages Of The Phone Applications, Browser Test
 * DESCRIPTION:
 * Builds a small page as the phone applications carry theirs, and opens it as
 * they do: one script, one stylesheet, the texts of its language, the policy
 * that refuses everything else, and the messages of both sides.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const { shared } = require('../../lib/paths.cjs');
const { build } = require('../../build/phone-pages.cjs');
const { host } = require('../lib/phone-page-host.cjs');

const FIXTURE = path.join(__dirname, '..', 'fixtures', 'phone_page');
const PAGE = {
	index: path.join(FIXTURE, 'index.html'),
	beside: shared('ui', 'layout_editor'),
	texts: ['layout_editor.board.']
};

/** What is built: few files, the notices kept, and only the texts the page uses. */
function built(folder) {
	assert.deepEqual(fs.readdirSync(folder).sort(), ['index.html', 'page.css', 'page.js', 'texts']);
	assert.equal(fs.readdirSync(path.join(folder, 'texts')).length, 21);
	const script = fs.readFileSync(path.join(folder, 'page.js'), 'utf8');
	assert.match(script, /A notice to keep/);
	assert.doesNotMatch(script, /MODULE:/);
	const texts = JSON.parse(fs.readFileSync(path.join(folder, 'texts', 'fr.json'), 'utf8'));
	assert.ok(texts['layout_editor.heading']);
	assert.ok(texts['layout_editor.board.table']);
	assert.equal(texts['layout_editor.board.hold'].includes('{@'), false);
	assert.equal(texts['layout_editor.btn.add'], undefined);
}

/** The page and the application hear each other, in the language asked for. */
async function talks({ open }) {
	const page = await open({ lang: 'ar' });
	assert.deepEqual((await page.heard('keep')).state, { name: 'draft' });
	// A text, as WebView2 gives it to the host of Windows.
	assert.equal((await page.heard('post')).payload, '{"ask":"state"}');
	await page.heard('ready');
	await page.say('open', { name: 'é', kept: { name: 'draft' } });
	await page.view.waitForFunction(() => document.getElementById('said').textContent === 'é/draft');
	await page.say('post', { payload: { answer: 'given' } });
	await page.view.waitForFunction(() => document.getElementById('said').textContent === 'given');
	assert.equal(await page.view.evaluate(() => document.documentElement.dir), 'rtl');
	assert.ok(await page.view.evaluate(() => document.querySelector('h1').textContent.length > 0));
	assert.equal(await page.view.evaluate(() => document.title.length > 0), true);
	await page.say('back');
	await page.heard('close');
	assert.deepEqual([page.refused, page.errors], [[], []]);
	await page.view.close();
}

/** What the page says before the application listens is not lost. */
async function waits({ open }) {
	const page = await open({ joins: false });
	const heard = await page.view.evaluate(
		() =>
			new Promise((resolve) => {
				const { port1, port2 } = new MessageChannel();
				const all = [];
				port1.onmessage = ({ data }) => all.push(JSON.parse(data).do) === 3 && resolve(all);
				window.postMessage('', '*', [port2]);
			})
	);
	assert.deepEqual(heard, ['keep', 'post', 'ready']);
	await page.view.close();
}

/** The policy stops the network and a script that no file holds. */
async function locks({ open }) {
	const page = await open();
	assert.equal(await page.view.evaluate(() => window.tryNetwork()), 'refused');
	assert.equal(await page.view.evaluate(() => window.tryInline()), false);
	assert.deepEqual(page.refused, []);
	await page.view.close();
}

/** A page the policy would break is refused when it is built. */
async function refuses() {
	const folder = fs.mkdtempSync(path.join(require('node:os').tmpdir(), 'phone-page-bad-'));
	const index = path.join(folder, 'index.html');
	const out = path.join(folder, 'out');
	for (const [html, wrong] of [
		['<head></head><script>1</script>', /refuses <script/],
		['<head></head><p style="color: red"></p>', /refuses style=/],
		['<head></head><p onclick="x()"></p>', /refuses onclick=/],
		['<head><script src="none.js"></script></head>', /no none\.js/],
		['<p></p>', /no <\/head>/]
	]) {
		fs.writeFileSync(index, html);
		await assert.rejects(build({ index }, out), wrong);
	}
	fs.writeFileSync(index, '<head></head>');
	await assert.rejects(build({ index, texts: ['nothing.starts.so'] }, out), /no text starts with/);
	fs.rmSync(folder, { recursive: true });
}

(async () => {
	const phone = await host(PAGE);
	try {
		built(phone.folder);
		await Promise.all([talks(phone), waits(phone), locks(phone), refuses()]);
	} finally {
		await phone.close();
	}
	console.log('phone pages: built, opened, heard and locked.');
})();
