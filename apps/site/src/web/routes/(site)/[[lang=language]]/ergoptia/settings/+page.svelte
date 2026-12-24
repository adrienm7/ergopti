<!-- apps/site/src/web/routes/(site)/[[lang=language]]/ergoptia/settings/+page.svelte -->

<script>
	import AppPages from '#lib/components/site/AppPages.svelte';
	import Ideas from '#lib/components/site/Ideas.svelte';
	import PageTitle from '#lib/components/site/PageTitle.svelte';
	import Scroller from '#lib/components/site/Scroller.svelte';
	import Section from '#lib/components/site/Section.svelte';
	import { pageTranslator } from '#lib/i18n/page.js';

	let { data } = $props();
	const { t, number } = pageTranslator();
	const DAILY = ['pause', 'exclude', 'update', 'copy', 'read', 'remove'];
</script>

<svelte:head>{@html data.head}</svelte:head>

<PageTitle
	kicker={t('products.app')}
	title={t('settings.heading')}
	lead={t('settings.lead', { count: data.count })}
/>
<AppPages />

<Section kicker={t('settings.daily.kicker')} title={t('settings.daily.title')}>
	<Ideas path="settings.daily.items" ids={DAILY} />
</Section>

<Section
	tone="alt"
	kicker={t('settings.areas.kicker')}
	title={t('settings.areas.title')}
	lead={t('settings.areas.note')}
>
	<Scroller label={t('settings.areas.caption')}>
		<table class="matrix">
			<caption class="spoken">{t('settings.areas.caption')}</caption>
			<thead>
				<tr>
					<th scope="col">{t('settings.areas.area')}</th>
					{#each data.systems as system (system)}
						<th class="amount" scope="col">{t(`platforms.${system}`)}</th>
					{/each}
				</tr>
			</thead>
			<tbody>
				{#each data.areas as area (area.id)}
					<tr>
						<th scope="row">{t(`settings.areas.names.${area.id}`)}</th>
						{#each data.systems as system (system)}<td class="amount">{number(area[system])}</td
							>{/each}
					</tr>
				{/each}
			</tbody>
		</table>
	</Scroller>
</Section>

<Section
	kicker={t('settings.languages.kicker')}
	title={t('settings.languages.title', { count: data.languages.length })}
	lead={t('settings.languages.lead')}
>
	<ul class="chips">
		{#each data.languages as { code, name } (code)}<li lang={code}>{name}</li>{/each}
	</ul>
</Section>

<style>
	@layer page {
		.matrix {
			margin: 2.5rem auto 0;
			max-inline-size: 48rem;
		}
	}
</style>
