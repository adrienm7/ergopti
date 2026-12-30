<!-- apps/site/src/web/lib/components/site/FeatureTable.svelte -->

<!--
Who has what. Our own line belongs to the head of the table, which stays in sight,
so that every other line is read against it. An answer of ours that is only « partly »
opens a note that says why: a popover, which the browser opens, closes and names without a
script, above the table, so that the head keeps its height. Where popovers are unknown, and on
paper, the note is simply there.
-->

<script>
	import Scroller from '#lib/components/site/Scroller.svelte';
	import { pageTranslator } from '#lib/i18n/page.js';
	import { isLongTitle } from '#lib/js/tables.js';

	/** @type {{label: string, features: string[], ours: object, entries: object[]}} */
	let { label, features, ours, entries } = $props();
	const { t, link } = pageTranslator();
	/** Where a name leads: its card below, or the page of ours when it has no card. */
	const target = ({ id, page }) => (page ? link(page) : { href: `#${id}` });
</script>

{#snippet unknown()}<abbr title={t('compare.table.unknown')}>–</abbr>{/snippet}

{#snippet explained(id, { features: answers, details })}
	<button
		class="ask"
		type="button"
		popovertarget="why-{id}"
		aria-label={t('compare.table.why', { feature: t(`compare.features.${id}`) })}
		>{t(`compare.table.${answers[id]}`)}</button
	>
	<div class="reasons" id="why-{id}" popover>
		{#each details[id] as reason (reason)}<p>{reason}</p>{/each}
	</div>
{/snippet}

{#snippet line(entry)}
	<th scope="row"><a class="title-link" {...target(entry)}>{entry.name}</a></th>
	<td>{entry.systems.join(', ')}</td>
	{#each features as id (id)}
		<td class:yes={entry.features[id] === 'yes'}>
			{#if entry.features[id] === null}
				{@render unknown()}
			{:else if entry.details?.[id].length > 0}{@render explained(id, entry)}
			{:else}{t(`compare.table.${entry.features[id]}`)}{/if}
		</td>
	{/each}
	<td
		>{#if entry.price}{entry.price}{:else}{@render unknown()}{/if}</td
	>
{/snippet}

<Scroller {label} stuck>
	<table class="matrix">
		<thead>
			<tr>
				<th scope="col">{t('compare.table.name')}</th>
				<th class="systems" scope="col">{t('compare.table.systems')}</th>
				{#each features.map((id) => t(`compare.features.${id}`)) as title (title)}
					<th class:long={isLongTitle(title)} scope="col">{title}</th>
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
