<!-- apps/site/src/web/routes/(site)/[[lang=language]]/ergoptia/keys/+page.svelte -->

<script>
	import AppPages from '#lib/components/site/AppPages.svelte';
	import Board from '#lib/components/site/Board.svelte';
	import PageTitle from '#lib/components/site/PageTitle.svelte';
	import Scroller from '#lib/components/site/Scroller.svelte';
	import Section from '#lib/components/site/Section.svelte';
	import { pageTranslator } from '#lib/i18n/page.js';
	import { ROUTES } from '#lib/navigation.js';

	let { data } = $props();
	const { t, link } = pageTranslator();
	const PRESSES = ['tap', 'twice', 'hold'];
	const SYSTEMS = ['windows', 'macos', 'linux'];
	const layout = data.layer.layout.toUpperCase();
</script>

<svelte:head>{@html data.head}</svelte:head>

<PageTitle kicker={t('products.app')} title={t('keys.heading')} lead={t('keys.lead')} />
<AppPages />

<Section
	id="tap-holds"
	kicker={t('keys.roles.kicker')}
	title={t('keys.roles.title')}
	lead={t('keys.roles.lead')}
>
	{#each data.tapHolds as { id, rows } (id)}
		<Scroller label={t(`keys.roles.${id}`)}>
			<table class="matrix">
				<caption>{t(`keys.roles.${id}`)}</caption>
				<thead>
					<tr>
						<th scope="col">{t('keys.roles.key')}</th>
						{#each PRESSES as press (press)}<th scope="col">{t(`keys.roles.${press}`)}</th>{/each}
					</tr>
				</thead>
				<tbody>
					{#each rows as row (row.key)}
						<tr>
							<th scope="row">{t(`keys.names.${row.key}`)}</th>
							<td>{t(`keys.taps.${row.tap}`)}</td>
							<td>{t(`keys.taps.${row.twice}`)}</td>
							<td>{t(`keys.holds.${row.hold}`)}</td>
						</tr>
					{/each}
				</tbody>
			</table>
		</Scroller>
	{/each}
</Section>

<Section
	id="navigation"
	tone="alt"
	kicker={t('keys.layer.kicker')}
	title={t('keys.layer.title')}
	lead={t('keys.layer.lead')}
>
	<Board
		svg={data.layer.svg}
		label={t('keys.layer.board', { layout })}
		caption={t('keys.layer.caption', { layout })}
		tappable
	/>
	<details class="fold wrap">
		<summary>{t('keys.layer.list')}</summary>
		<table class="matrix">
			<caption class="spoken">{t('keys.layer.board', { layout })}</caption>
			<thead>
				<tr>
					<th scope="col">{t('keys.layer.key', { layout })}</th>
					<th scope="col">{t('actions.columns.action')}</th>
				</tr>
			</thead>
			<tbody>
				{#each data.layer.rows as { key, action } (key)}
					<tr>
						<th scope="row"><kbd>{key === 'AltRight' ? t('keys.names.alt_gr') : key}</kbd></th>
						<td>{action}</td>
					</tr>
				{/each}
			</tbody>
		</table>
	</details>
	<p class="note">{t('keys.layer.systems')}</p>
</Section>

<Section
	id="gestures"
	kicker={t('keys.gestures.kicker')}
	title={t('keys.gestures.title')}
	lead={t('keys.gestures.lead')}
>
	<Scroller label={t('keys.gestures.caption')}>
		<table class="matrix">
			<caption>{t('keys.gestures.caption')}</caption>
			<thead>
				<tr>
					<th scope="col">{t('keys.gestures.gesture')}</th>
					{#each SYSTEMS as system (system)}<th scope="col">{t(`platforms.${system}`)}</th>{/each}
				</tr>
			</thead>
			<tbody>
				{#each data.gestures as gesture (gesture.id)}
					<tr>
						<th scope="row">{gesture.name}</th>
						{#each SYSTEMS as system (system)}
							<td>{gesture[system] ?? t('keys.gestures.system')}</td>
						{/each}
					</tr>
				{/each}
			</tbody>
		</table>
	</Scroller>
	<p class="note">{t('keys.gestures.note')}</p>
	<p class="next-page">
		<a class="more" {...link(ROUTES.actions)}>{t('app.features.gestures.link')}</a>
	</p>
</Section>
