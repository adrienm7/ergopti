<!-- apps/site/src/web/routes/(site)/[[lang=language]]/ergoptia/phone/help/+page.svelte -->

<script>
	import AppPages from '#lib/components/site/AppPages.svelte';
	import Community from '#lib/components/site/Community.svelte';
	import PageTitle from '#lib/components/site/PageTitle.svelte';
	import Questions from '#lib/components/site/Questions.svelte';
	import { pageTranslator } from '#lib/i18n/page.js';
	import { ROUTES } from '#lib/navigation.js';

	let { data } = $props();
	const { t, link } = pageTranslator();
</script>

<svelte:head>{@html data.head}</svelte:head>

<PageTitle kicker={t('phone.link')} title={t('phone.help.heading')} lead={t('phone.help.lead')} />
<AppPages />

<Questions questions={data.questions} />
<p class="next-page wrap"><a class="more" {...link(ROUTES.phone)}>{t('phone.link')}</a></p>

<Community />

<style>
	@layer page {
		.next-page {
			margin-block: 0 var(--band);
		}
	}
</style>
