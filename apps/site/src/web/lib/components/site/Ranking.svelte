<!-- apps/site/src/web/lib/components/site/Ranking.svelte -->

<!-- Layouts and their scores as bars; the list reads the same without the bars. -->

<script>
	import { pageTranslator } from '#lib/i18n/page.js';

	/** @type {{title: string, note: string, rows: {id: string, name: string, score: number, share: number, ours: boolean}[]}} */
	let { title, note, rows } = $props();
	const { number } = pageTranslator();
</script>

<figure class="ranking">
	<figcaption>
		<strong>{title}</strong>
		<span>{note}</span>
	</figcaption>
	<ol>
		{#each rows as row (row.id)}
			<li class:ours={row.ours}>
				<span class="name">{row.name}</span>
				<span class="track" aria-hidden="true"><span style="--share: {row.share}%"></span></span>
				<span class="score">{number(row.score, { maximumFractionDigits: 0 })}</span>
			</li>
		{/each}
	</ol>
</figure>
