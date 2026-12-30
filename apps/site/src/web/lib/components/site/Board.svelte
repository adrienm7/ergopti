<!-- apps/site/src/web/lib/components/site/Board.svelte -->

<!--
The layout drawn by keyviz, as a picture. keyviz's own colours are set from the
site's tokens; a narrow screen shows the whole keyboard, fitted to its width.
`tappable` keeps the keys a finger wide there, and the board scrolls in its box:
the picture itself takes the focus, for the arrow keys to scroll it (WCAG 2.1.1).
A named region around it said the name twice, and Orca's « next landmark » never
left a region that starts with a picture.
With `pressed` its keys go down under a press, and those that change the layer
change the drawing (js/board.js); a small drawing, whose keys are
smaller than a finger, shows them as buttons too. Without a script it stays the picture.
-->

<script>
	import Drawing from '#lib/components/site/Drawing.svelte';
	import { asset, resolve } from '$app/paths';
	import { pageTranslator } from '#lib/i18n/page.js';

	/**
	 * @type {{svg: string, label: string, caption: string, tappable?: boolean, stage?: boolean,
	 *   pressed?: {source: string, words: object,
	 *   buttons: {press: string, name: string, label?: string}[]}}}
	 */
	let { svg, label, caption, tappable = false, stage = false, pressed } = $props();
	const { t } = pageTranslator();
</script>

<svelte:head>
	{#if pressed}<script type="module" src={asset('js/board.js')}></script>{/if}
</svelte:head>

<figure
	class="board"
	class:tappable
	class:stage
	data-source={pressed && resolve(pressed.source)}
	data-label={pressed && label}
	data-failed={pressed && t('board.press_failed')}
	data-words={pressed && JSON.stringify(pressed.words)}
>
	<Drawing {svg} {label} tabindex={tappable ? 0 : undefined} data-layer={pressed && 'base'} />
	{#if pressed}
		<Drawing {label} width="chosen" hidden />
		<fieldset class="board-keys">
			<legend class="spoken">{t('board.press')}</legend>
			{#each pressed.buttons as { press, name, label: said } (press)}
				<button type="button" data-press={press} aria-pressed="false" aria-label={said}
					>{name}</button
				>
			{/each}
		</fieldset>
	{/if}
	<figcaption>
		{caption}
		{#if pressed}<p class="chosen" role="status"></p>{/if}
	</figcaption>
</figure>
