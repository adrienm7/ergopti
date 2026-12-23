<!-- apps/site/src/web/lib/components/site/Ranking.svelte -->

<!-- Layouts and their scores as bars; the list reads the same without the bars. -->

<script>
	import Bar from './Bar.svelte';
	import { pageTranslator } from '#lib/i18n/page.js';

	/** @type {{title: string, note: string, rows: {id: string, name: string, score: number, share: number, ours: boolean}[]}} */
	let { title, note, rows } = $props();
	const { number } = pageTranslator();
</script>

<figure class="ranking">
	<figcaption>
		<strong>{title}</strong>
		<small>{note}</small>
	</figcaption>
	<ol>
		{#each rows as row (row.id)}
			<li class:ours={row.ours}>
				<Bar
					name={row.name}
					share={row.share}
					value={number(row.score, { maximumFractionDigits: 0 })}
				/>
			</li>
		{/each}
	</ol>
</figure>
