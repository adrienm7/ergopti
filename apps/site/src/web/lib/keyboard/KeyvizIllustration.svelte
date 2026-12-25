<!-- apps/site/src/web/lib/keyboard/KeyvizIllustration.svelte -->

<!--
A few keys of a usual layout Ergopti is compared with, drawn by
@ergopti/keyviz on the site's board (referenceLayouts.js): the page names the
layout and the keys, their letters come from the layout's .keylayout. It has
the classic look of the site's other drawings, in the classic default hue; the
high contrast setting of the accessibility menu gives keyviz's contrast look,
and the drawing follows that setting as it changes. Mounted once, destroyed
with the component, with no download.
-->
<script>
	import '@ergopti/keyviz/keyviz.css';
	import '#lib/keyboard/siteKeyboard.css';
	import { mountKeyviz } from '@ergopti/keyviz';
	import { onMount } from 'svelte';
	import {
		characterName,
		keyboardLook,
		loadKeyboardLocale,
		loadReferenceModel
	} from '#lib/keyboard/siteKeyboard.js';
	import { keyboardLabels } from '#lib/keyboard/keyboardLabels.js';
	import { illustrationOptions } from '#lib/keyboard/referenceLayouts.js';

	/** The drawing's id, for its element (keyboard_<id>). */
	export let id;
	/** The layout's name, which the drawing's accessible name says. */
	export let name;
	/** The reference layout's id (referenceLayouts.js). */
	export let layout;
	/** The keys shown (geometry ids). */
	export let only;

	let host;

	onMount(() => {
		let controller = null;
		let model = null;
		let labels = null;
		let alive = true;

		function draw() {
			if (!model || !labels) return;
			const drawing = {
				...illustrationOptions({ name, model, only, labels }),
				look: keyboardLook(document.documentElement)
			};
			if (controller) controller.update(drawing);
			else controller = mountKeyviz(host, { ...drawing, characterName, exports: false });
		}

		Promise.all([loadReferenceModel(layout), loadKeyboardLocale()])
			.then(([loaded, locale]) => {
				model = loaded;
				labels = keyboardLabels(locale);
				if (alive) draw();
			})
			.catch((error) => {
				console.error('[KeyvizIllustration] The layout or the keyboard words did not load:', error);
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
