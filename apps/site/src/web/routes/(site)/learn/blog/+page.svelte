<!-- apps/site/src/web/routes/(site)/learn/blog/+page.svelte -->

<script>
	import Opening from '#lib/components/site/Opening.svelte';
	import Stories from '#lib/components/site/Stories.svelte';
	import { translator } from '#lib/i18n/index.js';
	import { ROUTES } from '#lib/navigation.js';

	let { data } = $props();
	const { t } = translator();
</script>

<svelte:head>{@html data.head}</svelte:head>

<Opening
	title={t('learn.blog')}
	lead={t('learn.blog_lead')}
	parent={{ route: ROUTES.learn, label: t('learn.name') }}
/>

<div class="shelf wrap"><Stories pages={data.posts} level={2} /></div>
