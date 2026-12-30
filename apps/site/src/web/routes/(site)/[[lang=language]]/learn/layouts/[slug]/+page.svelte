<!-- apps/site/src/web/routes/(site)/[[lang=language]]/learn/layouts/[slug]/+page.svelte -->

<script>
	import '#lib/design/board.css';
	import Board from '#lib/components/site/Board.svelte';
	import LayoutMeasures from '#lib/components/site/LayoutMeasures.svelte';
	import Reading from '#lib/components/site/Reading.svelte';
	import { pageTranslator } from '#lib/i18n/page.js';

	let { data } = $props();
	const { t } = pageTranslator();
</script>

<svelte:head>{@html data.head}</svelte:head>

<Reading page={data.page}>
	{#snippet before()}
		{#if data.board}
			<!-- Its keys pressed, the drawing says itself which letters it shows. -->
			{@const { svg, pressed, name, geometry, rows } = data.board}
			<Board
				{svg}
				{pressed}
				label={t('learn.layouts.board.label', { layout: name, rows })}
				caption={t(`learn.layouts.board.${pressed ? 'pressed' : geometry}`, { layout: name })}
			/>
		{/if}
	{/snippet}
	{#snippet after()}
		{#if data.tables.length}<LayoutMeasures tables={data.tables} />{/if}
	{/snippet}
</Reading>
