<!-- apps/site/src/web/lib/keyboard/KeyvizIllustration.svelte -->

<!--
A few keys of a layout the site has no .keylayout for, drawn by
@ergopti/keyviz on the site's ISO board (illustrationOptions in
siteKeyboard.js): the page gives each key's text, keyviz draws, names and
describes the keys. It has the classic look of the site's other drawings, in
the classic default hue; the high contrast setting of the accessibility menu
gives keyviz's contrast look, and the drawing follows that setting as it
changes. Mounted once, destroyed with the component, with no download.
-->
<script>
	import '@ergopti/keyviz/keyviz.css';
	import '#lib/keyboard/siteKeyboard.css';
	import { mountKeyviz } from '@ergopti/keyviz';
	import { onMount } from 'svelte';
	import {
		characterName,
		illustrationOptions,
		keyboardLabels,
		keyboardLook,
		loadKeyboardLocale
	} from '#lib/keyboard/siteKeyboard.js';

	/** The drawing's id, for its element (keyboard_<id>). */
	export let id;
	/** The layout's name, which the drawing's accessible name says. */
	export let name;
	/** Geometry key id → the text the key shows. */
	export let keys;

	let host;

	onMount(() => {
		let controller = null;
		let labels = null;
		let alive = true;

		function draw() {
			if (!labels) return;
			const drawing = {
				...illustrationOptions({ name, keys, labels }),
				look: keyboardLook(document.documentElement)
			};
			if (controller) controller.update(drawing);
			else controller = mountKeyviz(host, { ...drawing, characterName, exports: false });
		}

		loadKeyboardLocale()
			.then((locale) => {
				labels = keyboardLabels(locale);
				if (alive) draw();
			})
			.catch((error) => {
				console.error('[KeyvizIllustration] The keyboard words did not load:', error);
			});
		// The accessibility menu changes the root's data-a11y-contrast at once.
		const contrastWatch = new MutationObserver(draw);
		contrastWatch.observe(document.documentElement, {
			attributes: true,
			attributeFilter: ['data-a11y-contrast']
		});
		return () => {
			alive = false;
			contrastWatch.disconnect();
			if (controller) controller.destroy();
		};
	});
</script>

<div class="site-keyboard" id={'keyboard_' + id} data-theme="dark" data-colors="none">
	<div bind:this={host}></div>
</div>
