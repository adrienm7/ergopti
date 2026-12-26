<!-- apps/site/src/web/routes/(site)/[[lang=language]]/learn/layouts/+page.svelte -->

<script>
	import Opening from '#lib/components/site/Opening.svelte';
	import Section from '#lib/components/site/Section.svelte';
	import Stories from '#lib/components/site/Stories.svelte';
	import { pageTranslator } from '#lib/i18n/page.js';
	import { ROUTES } from '#lib/navigation.js';

	let { data } = $props();
	const { t, link } = pageTranslator();
</script>

<svelte:head>{@html data.head}</svelte:head>

<Opening
	title={t('learn.layouts.name')}
	lead={t('learn.layouts.lead')}
	parent={{ route: ROUTES.learn, label: t('learn.name') }}
/>

{#each data.groups as { id, layouts }, index (id)}
	<Section
		tone={index % 2 ? 'alt' : undefined}
		title={t(`learn.layouts.groups.${id}.title`)}
		lead={t(`learn.layouts.groups.${id}.lead`)}
	>
		<Stories pages={layouts} />
		{#if index === data.groups.length - 1}
			<p class="next-page actions">
				<a class="more" {...link(ROUTES.compare)}>{t('learn.layouts.compare')}</a>
				<a class="more" {...link(ROUTES.phone)}>{t('phone.link')}</a>
			</p>
		{/if}
	</Section>
{/each}
