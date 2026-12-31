<!-- apps/site/src/web/lib/components/site/LayeredBoard.svelte -->

<!--
A keyboard whose keys hold several characters: a wide screen shows them all, a
narrow one the key alone, and a list under the drawing shows any layer or dead
key of the layout. js/board.js draws the chosen one, and the one a pressed key of
the drawing leads to; without it the list is not shown and the drawing stays.
-->

<script>
	import Drawing from '#lib/components/site/Drawing.svelte';
	import { asset, resolve } from '$app/paths';
	import { pageTranslator } from '#lib/i18n/page.js';

	/** @type {{board: object, label: string, version: string, stage?: boolean}} */
	let { board, label, version, stage = false } = $props();
	const { t } = pageTranslator();
</script>

<svelte:head>
	<script type="module" src={asset('js/board.js')}></script>
</svelte:head>

{#snippet option({ id, name, caption })}
	<option value={id} data-caption={caption}>{name}</option>
{/snippet}

<figure
	class="board layered"
	class:stage
	data-source={resolve(board.pressed.source)}
	data-label={label}
	data-failed={t('board.failed')}
	data-words={JSON.stringify(board.pressed.words)}
>
	{#each board.shown as { width, id, name, svg } (id)}
		<Drawing {svg} width="on-{width}" label="{label}. {name}" data-layer={id} />
	{/each}
	<Drawing {label} width="chosen" hidden />
	<label class="layer-choice">
		{t('board.layer')}
		<select autocomplete="off">
			{#each board.groups as { id, layers } (id)}
				{#if layers.length > 1}
					<optgroup label={t(`board.groups.${id}`)}>
						{#each layers as layer (layer.id)}{@render option(layer)}{/each}
					</optgroup>
				{:else}
					{#each layers as layer (layer.id)}{@render option(layer)}{/each}
				{/if}
			{/each}
		</select>
	</label>
	<figcaption>
		{version}
		{#each board.shown as { width, id, caption } (id)}<p class="on-{width}">{caption}</p>{/each}
		<p class="chosen" role="status" hidden></p>
	</figcaption>
</figure>
