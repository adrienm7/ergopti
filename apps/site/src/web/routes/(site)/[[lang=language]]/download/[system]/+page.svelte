<!-- apps/site/src/web/routes/(site)/[[lang=language]]/download/[system]/+page.svelte -->

<script>
	import Community from '#lib/components/site/Community.svelte';
	import FeatureIdeas from '#lib/components/site/FeatureIdeas.svelte';
	import FileSteps from '#lib/components/site/FileSteps.svelte';
	import Ideas from '#lib/components/site/Ideas.svelte';
	import LinuxChooser from '#lib/components/site/LinuxChooser.svelte';
	import PageTitle from '#lib/components/site/PageTitle.svelte';
	import Problems from '#lib/components/site/Problems.svelte';
	import Section from '#lib/components/site/Section.svelte';
	import { pageTranslator } from '#lib/i18n/page.js';
	import { ROUTES } from '#lib/navigation.js';

	let { data } = $props();
	const { t, list, date, link } = pageTranslator();
	const { system } = $derived(data);
	/** The problems each system meets: the app's first, then the layout's. */
	const PROBLEMS = {
		windows: ['blocked', 'missing_windows', 'excel'],
		macos: ['unverified', 'permissions', 'missing_macos', 'variant', 'ansi', 'homebrew'],
		linux: [
			'appimage',
			'keyboard',
			'missing_linux',
			'command',
			'diagnose',
			'deadkeys',
			'uninstall'
		],
		android: ['source_android', 'missing_android', 'warning_android'],
		ios: ['week_ios', 'missing_ios', 'limit_ios']
	};
	const AFTER = ['first', 'update', 'remove'];
</script>

<svelte:head>{@html data.head}</svelte:head>

<PageTitle
	kicker={data.kicker ?? t('download.release', { version: data.version, date: date(data.day) })}
	title={t(`download.systems.${system}.heading`)}
	lead={t(`download.systems.${system}.lead`)}
/>

<article class="wrap">
	{#if data.status}<p class="note status">{t('download.status', { status: data.status })}</p>{/if}
	{#if data.methods}
		<LinuxChooser methods={data.methods} style={data.style} find={data.find} />
	{:else}
		<FileSteps file={data.file} steps={list(`download.systems.${system}.steps`)} />
	{/if}
	<p class="next-page actions">
		<a class="more" {...link(ROUTES.download)}>{t('download.systems.others')}</a>
		{#if data.hasLayout}
			<a class="more" {...link(`${ROUTES.download}#layout`)}>{t('download.systems.layout')}</a>
		{/if}
	</p>
</article>

{#if data.features}
	<Section
		kicker={t('download.systems.android.features.kicker')}
		title={t('download.systems.android.features.title')}
	>
		<FeatureIdeas features={data.features} />
		<p class="next-page actions">
			<a class="more" {...link(ROUTES.phone)}>{t('phone.link')}</a>
			<a class="more" {...link(ROUTES.phoneHelp)}>{t('phone.help.name')}</a>
		</p>
	</Section>
{/if}

<Section
	tone="alt"
	kicker={t('download.systems.after.kicker')}
	title={t('download.systems.after.title')}
>
	<Ideas path="download.systems.{system}.after" ids={AFTER} />
</Section>

<Section
	id="problems"
	kicker={t('download.problems.kicker')}
	title={t('download.problems.title')}
	lead={t('download.problems.lead')}
>
	<Problems
		ids={PROBLEMS[system]}
		commands={data.commands}
		values={{ internet: t('phone.privacy.internet') }}
	/>
</Section>

<Community />

<style>
	@layer page {
		.wrap {
			margin-block-end: var(--band);
		}

		.status {
			margin-block: 0 var(--gap);
		}
	}
</style>
