<!-- apps/site/src/web/routes/(site)/[[lang=language]]/ergoptia/actions/+page.svelte -->

<script>
	import AppPages from '#lib/components/site/AppPages.svelte';
	import EntryFinder from '#lib/components/site/EntryFinder.svelte';
	import FoldedList from '#lib/components/site/FoldedList.svelte';
	import Ideas from '#lib/components/site/Ideas.svelte';
	import PageTitle from '#lib/components/site/PageTitle.svelte';
	import Section from '#lib/components/site/Section.svelte';
	import { pageTranslator } from '#lib/i18n/page.js';

	let { data } = $props();
	const { t } = pageTranslator();
	const WAYS = ['keys', 'shortcuts', 'gestures'];
	const EVERY_SYSTEM = 3;

	/** Where an action runs, in words. */
	const where = ({ systems }) =>
		systems.length === EVERY_SYSTEM
			? t('variables.table.all')
			: systems.map((system) => t(`platforms.${system}`)).join(', ');
</script>

<svelte:head>{@html data.head}</svelte:head>

<PageTitle
	kicker={t('products.app')}
	title={t('actions.heading')}
	lead={t('actions.lead', { count: data.count })}
/>
<AppPages />

<Section kicker={t('actions.ways.kicker')} title={t('actions.ways.title')}>
	<Ideas path="actions.ways.items" ids={WAYS} />
</Section>

<EntryFinder
	words="actions.find"
	columns={['actions.columns.action', 'actions.columns.systems']}
	plain
/>

{#each data.parts as { id, name, actions } (id)}
	<FoldedList {id} label={name} count={actions.length} open={false}>
		{#snippet head()}
			<th scope="col">{t('actions.columns.action')}</th>
			<th scope="col">{t('actions.columns.systems')}</th>
		{/snippet}
		{#each actions as action (action.name)}
			<tr>
				<td>{action.name}{action.toSet ? ` (${t('actions.to_set')})` : ''}</td>
				<td>{where(action)}</td>
			</tr>
		{/each}
	</FoldedList>
{/each}
