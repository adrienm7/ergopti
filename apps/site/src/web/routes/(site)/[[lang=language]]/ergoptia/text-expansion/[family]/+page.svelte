<!-- apps/site/src/web/routes/(site)/[[lang=language]]/ergoptia/text-expansion/[family]/+page.svelte -->

<script>
	import EntryFinder from '#lib/components/site/EntryFinder.svelte';
	import FoldedList from '#lib/components/site/FoldedList.svelte';
	import Opening from '#lib/components/site/Opening.svelte';
	import { pageTranslator } from '#lib/i18n/page.js';
	import { ROUTES } from '#lib/navigation.js';

	let { data } = $props();
	const { t } = pageTranslator();
</script>

<svelte:head>{@html data.head}</svelte:head>

<Opening
	title={data.name}
	lead={t('expansion.family.lead', {
		text: t(`expansion.families.${data.id}.text`),
		count: data.count
	})}
	parent={{ route: ROUTES.expansion, label: t('expansion.name') }}
/>

<EntryFinder lang={data.lang} />

<!-- A family of one part shows it at once. -->
{#each data.sections as { id, label, entries } (id)}
	<FoldedList
		{id}
		{label}
		count={entries.length}
		open={data.sections.length === 1}
		lang={data.lang}
	>
		{#snippet head()}
			<th scope="col">{t('expansion.family.typed')}</th>
			<th scope="col">{t('expansion.family.written')}</th>
		{/snippet}
		{#each entries as [typed, written] (typed)}
			<tr>
				<td><code>{typed}</code></td>
				<td>{written}</td>
			</tr>
		{/each}
	</FoldedList>
{/each}
