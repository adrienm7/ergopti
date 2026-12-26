// tools/test/svelte-site/static/site-static-film.test.mjs

/**
 * ==============================================================================
 * MODULE: Film Player Behaviour
 * DESCRIPTION:
 * The player takes the place of the poster on a plain click, with its captions,
 * and the poster comes back with a sentence when there is no film to play.
 * ==============================================================================
 */

import repoPaths from '../../../lib/repo-paths.cjs';
import assert from 'node:assert/strict';
import { openSite, run } from '../../../mutation/modules/svelte-site/index.mjs';

const CAPTIONS = JSON.stringify([
	{ lang: 'en', label: 'English', src: '/en.vtt' },
	{ lang: 'fr', label: 'Français', src: '/fr.vtt' }
]);
const HTML = `<div class="film">
	<a href="/film.mp4" data-name="The film" data-failed="No film yet" data-captions='${CAPTIONS}'>
		<img src="/poster.png" alt="" />
	</a>
	<p role="status">before</p>
</div>`;

const open = (site, init) =>
	site.open({
		html: HTML,
		modules: [repoPaths.abs('site.assets', 'js', 'film.js')],
		init,
		routes: { '/film.mp4': { status: 404, body: '' } }
	});

/** What the page shows in the place of the poster, and says. */
const shown = (view) =>
	view.page.evaluate(() => {
		const video = document.querySelector('.film video');
		return {
			link: Boolean(document.querySelector('.film a')),
			status: document.querySelector('.film [role=status]').textContent,
			focused: document.activeElement.tagName,
			video: video && {
				controls: video.controls,
				playsInline: video.playsInline,
				poster: video.getAttribute('poster'),
				src: video.getAttribute('src'),
				label: video.getAttribute('aria-label'),
				tracks: [...video.querySelectorAll('track')].map((track) => [
					track.kind,
					track.srclang,
					track.label,
					track.getAttribute('src'),
					track.default
				])
			}
		};
	});

/** A click on the poster; true when the page kept its own meaning of it. */
const click = (view, modifiers = {}) =>
	view.page.evaluate((extra) => {
		const link = document.querySelector('.film a');
		const event = new MouseEvent('click', { bubbles: true, cancelable: true, ...extra });
		// A click left to the browser is stopped here, after the page had its say.
		let prevented;
		window.addEventListener(
			'click',
			(seen) => {
				prevented = seen.defaultPrevented;
				seen.preventDefault();
			},
			{ once: true }
		);
		link.dispatchEvent(event);
		return prevented;
	}, modifiers);

await run('film player', async () => {
	const site = openSite();

	// Playing never settles and a video never fails on its own here: the test says both.
	const view = await open(site, () => {
		window.plays = 0;
		HTMLMediaElement.prototype.play = () => {
			window.plays += 1;
			return Promise.reject(new Error('refused'));
		};
		Object.defineProperty(HTMLMediaElement.prototype, 'src', {
			set(value) {
				this.setAttribute('data-src', new URL(value).pathname);
			},
			get() {
				return this.getAttribute('data-src');
			}
		});
	});
	for (const modifier of ['ctrlKey', 'metaKey', 'shiftKey', 'altKey']) {
		assert.equal(await click(view, { [modifier]: true }), false, modifier);
		assert.equal((await shown(view)).video, null, modifier);
	}
	assert.equal(await click(view), true);
	const playing = await shown(view);
	assert.equal(playing.link, false);
	assert.equal(playing.status, '');
	assert.equal(playing.focused, 'VIDEO');
	assert.equal(await view.page.evaluate(() => window.plays), 1);
	const { poster, ...video } = playing.video;
	assert.match(poster, /\/poster\.png$/);
	assert.deepEqual(video, {
		controls: true,
		playsInline: true,
		src: null,
		label: 'The film',
		tracks: [
			['captions', 'en', 'English', '/en.vtt', true],
			['captions', 'fr', 'Français', '/fr.vtt', false]
		]
	});
	assert.equal(
		await view.page.evaluate(() => document.querySelector('video').getAttribute('data-src')),
		'/film.mp4'
	);

	// The film that cannot be read gives the poster back, once, and says so.
	await view.page.evaluate(() => {
		window.warned = [];
		console.warn = (...args) => window.warned.push(args);
		window.player = document.querySelector('video');
		window.player.dispatchEvent(new Event('error'));
	});
	const back = await shown(view);
	assert.equal(back.link, true);
	assert.equal(back.video, null);
	assert.equal(back.status, 'No film yet');
	assert.equal(back.focused, 'A');
	const warned = await view.page.evaluate(() => window.warned);
	assert.equal(warned.length, 1);
	assert.equal(warned[0][0], '[film] The latest release has no film to play:');
	assert.match(warned[0][1], /\/film\.mp4$/);
	await view.page.evaluate(() => window.player.dispatchEvent(new Event('error')));
	assert.equal((await view.page.evaluate(() => window.warned)).length, 1);
});
