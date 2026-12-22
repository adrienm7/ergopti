<!-- apps/site/src/web/routes/(site)/ergoptia/settings/+page.svelte -->

<script>
	import AppPages from '#lib/components/site/AppPages.svelte';
	import PageTitle from '#lib/components/site/PageTitle.svelte';
	import Scroller from '#lib/components/site/Scroller.svelte';
	import { translator } from '#lib/i18n/index.js';

	let { data } = $props();
	const { t, number } = translator();
	const DAILY = ['pause', 'exclude', 'update', 'copy', 'read', 'remove'];
</script>

<svelte:head>{@html data.head}</svelte:head>

<PageTitle title={t('settings.heading')} lead={t('settings.lead', { count: data.count })} />
<AppPages />

<section class="band wrap">
	<h2>{t('settings.daily.title')}</h2>
	<ul class="features">
		{#each DAILY as id (id)}
			<li>
				<h3>{t(`settings.daily.items.${id}.title`)}</h3>
				<p>{t(`settings.daily.items.${id}.text`)}</p>
			</li>
		{/each}
	</ul>
</section>

<section class="band alt">
	<div class="wrap">
		<h2>{t('settings.areas.title')}</h2>
		<Scroller label={t('settings.areas.caption')}>
			<table class="matrix">
				<caption class="spoken">{t('settings.areas.caption')}</caption>
				<thead>
					<tr>
						<th scope="col">{t('settings.areas.area')}</th>
						{#each data.systems as system (system)}
							<th scope="col">{t(`platforms.${system}`)}</th>
						{/each}
					</tr>
				</thead>
				<tbody>
					{#each data.areas as area (area.id)}
						<tr>
							<th scope="row">{t(`settings.areas.names.${area.id}`)}</th>
							{#each data.systems as system (system)}<td>{number(area[system])}</td>{/each}
						</tr>
					{/each}
				</tbody>
			</table>
		</Scroller>
		<p class="small">{t('settings.areas.note')}</p>
	</div>
</section>

<section class="band wrap">
	<h2>{t('settings.languages.title', { count: data.languages.length })}</h2>
	<p class="lead">{t('settings.languages.lead')}</p>
	<ul class="languages">
		{#each data.languages as { code, name } (code)}<li lang={code}>{name}</li>{/each}
	</ul>
</section>

<style>
	@layer page {
		h2 {
			font-size: var(--title);
		}

		.lead {
			margin-block: 1rem 1.5rem;
			max-inline-size: 42rem;
		}

		.languages {
			display: flex;
			flex-wrap: wrap;
			gap: 0.5rem;
		}

		.languages li {
			border: var(--hairline) solid var(--edge);
			border-radius: var(--round);
			padding: 0.375rem 1rem;
		}
	}
</style>
