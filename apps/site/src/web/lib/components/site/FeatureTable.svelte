<!-- apps/site/src/web/lib/components/site/FeatureTable.svelte -->

<!--
Who has what. Our own line belongs to the head of the table, which stays in sight,
so that every other line is read against it. An answer of ours that is only « partly »
opens a note that says why: a popover, which the browser opens, closes and names without a
script, above the table, so that the head keeps its height. Where popovers are unknown, and on
paper, the note is simply there. A yes of ours leads to the page that shows how to use it.
The columns where every answer known is the same can be hidden, without a script.
-->

<script>
	import Scroller from '#lib/components/site/Scroller.svelte';
	import { pageTranslator } from '#lib/i18n/page.js';
	import { isLongTitle } from '#lib/js/tables.js';

	/** @type {{label: string, features: string[], ours: object, entries: object[]}} */
	let { label, features, ours, entries } = $props();
	const { t, link } = pageTranslator();
	/** Where a name leads: its card below, or the page of ours when it has no card. */
	const lines = $derived([ours, ...entries]);
	/** Whether every product that answers gives the same answer. */
	const isSame = (id) =>
		new Set(lines.map((entry) => entry.features[id]).filter((answer) => answer !== null)).size < 2;
	const same = $derived(new Set(features.filter(isSame)));
	const target = ({ id, page }) => (page ? link(page) : { href: `#${id}` });
</script>

{#snippet unknown()}<abbr title={t('compare.table.unknown')}>–</abbr>{/snippet}

{#snippet explained(id, { features: answers, details, guides })}
	<button
		class="ask"
		type="button"
		popovertarget="why-{id}"
		aria-label={t('compare.table.why', { feature: t(`compare.features.${id}`) })}
		>{t(`compare.table.${answers[id]}`)}</button
	>
	<ul class="reasons" id="why-{id}" popover>
		{#each details[id] as reason (reason)}<li>{reason}</li>{/each}
		{#if guides?.[id]}<li><a {...link(guides[id])}>{t('compare.table.how')}</a></li>{/if}
	</ul>
{/snippet}

{#snippet line(entry)}
	<th scope="row"><a class="title-link" {...target(entry)}>{entry.name}</a></th>
	<td>{entry.systems.join(', ')}</td>
	{#each features as id (id)}
		<td class={entry.features[id]} class:same={same.has(id)}>
			{#if entry.features[id] === null}
				{@render unknown()}
			{:else if entry.details?.[id].length > 0}{@render explained(id, entry)}
			{:else if entry.guides?.[id]}<a
					{...link(entry.guides[id])}
					aria-label={t('compare.table.guide', { feature: t(`compare.features.${id}`) })}
					>{t(`compare.table.${entry.features[id]}`)}</a
				>
			{:else}{t(`compare.table.${entry.features[id]}`)}{/if}
		</td>
	{/each}
	<td
		>{#if entry.price}{entry.price}{:else}{@render unknown()}{/if}</td
	>
{/snippet}

{#if same.size > 0}
	<label class="differences"><input type="checkbox" /> {t('compare.table.differences')}</label>
{/if}
<Scroller {label} stuck>
	<table class="matrix">
		<thead>
			<tr>
				<th scope="col">{t('compare.table.name')}</th>
				<th class="systems" scope="col">{t('compare.table.systems')}</th>
				{#each features.map( (id) => ({ id, title: t(`compare.features.${id}`) }) ) as { id, title } (id)}
					<th class:long={isLongTitle(title)} class:same={same.has(id)} scope="col">{title}</th>
				{/each}
				<th class="price" scope="col">{t('compare.table.price')}</th>
			</tr>
			<tr class="ours">{@render line(ours)}</tr>
		</thead>
		<tbody>
			{#each entries as entry (entry.id)}<tr>{@render line(entry)}</tr>{/each}
		</tbody>
	</table>
</Scroller>
