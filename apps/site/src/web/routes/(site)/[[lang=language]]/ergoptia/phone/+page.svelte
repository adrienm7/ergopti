<!-- apps/site/src/web/routes/(site)/[[lang=language]]/ergoptia/phone/+page.svelte -->

<script>
	import AppPages from '#lib/components/site/AppPages.svelte';
	import Community from '#lib/components/site/Community.svelte';
	import FeatureIdeas from '#lib/components/site/FeatureIdeas.svelte';
	import FileSteps from '#lib/components/site/FileSteps.svelte';
	import PageTitle from '#lib/components/site/PageTitle.svelte';
	import PhonePictures from '#lib/components/site/PhonePictures.svelte';
	import Pledge from '#lib/components/site/Pledge.svelte';
	import Section from '#lib/components/site/Section.svelte';
	import { pageTranslator } from '#lib/i18n/page.js';
	import { DOWNLOAD_PAGES, LEGAL_PUBLISHED, ROUTES } from '#lib/navigation.js';

	let { data } = $props();
	const { t, list, link } = pageTranslator();
	const { count } = $derived(data);
	const show = (...scenes) => scenes.map((scene) => data.pictures[scene]);
	const KEPT = [
		'words',
		'phrases',
		'addresses',
		'emojis',
		'copied',
		'images',
		'touches',
		'names',
		'stats'
	];
	const LISTS = ['file', 'site', 'off'];
	const GIFS = ['words', 'memes', 'site'];
	const OUTSIDE = ['voice', 'shared'];
	const SETTINGS = ['layout', 'shape', 'languages', 'hotstrings', 'theme', 'backup'];
</script>

<svelte:head>{@html data.head}</svelte:head>

<PageTitle kicker={t('products.app')} title={t('phone.heading')} lead={t('phone.lead')} />
<AppPages />

<article class="wrap opening">
	{#if data.status}<p class="note">{t('download.status', { status: data.status })}</p>{/if}
	<p class="actions">
		<a class="button" href="#install">{t('phone.install.kicker')}</a>
		<a class="more" {...link(ROUTES.phoneHelp)}>{t('phone.help.name')}</a>
	</p>
	<Pledge
		text={t('pledge.phone')}
		code={data.code}
		proofs={[
			{ route: `${ROUTES.phoneHelp}#permissions`, label: t('pledge.permissions') },
			{ route: `${ROUTES.phone}#privacy`, label: t('pledge.data') }
		]}
	/>
	<PhonePictures pictures={show('star')} />
</article>

<Section
	id="layouts"
	tone="alt"
	kicker={t('phone.layouts.kicker')}
	title={t('phone.layouts.title', { count })}
	lead={t('phone.layouts.lead')}
>
	<PhonePictures pictures={show('azerty', 'bepo', 'altgr')} />
	<p class="note">{t('phone.layouts.own')}</p>
	<p class="next-page"><a class="more" {...link(ROUTES.layouts)}>{t('phone.layouts.link')}</a></p>
</Section>

<Section
	id="hotstrings"
	kicker={t('phone.hotstrings.kicker')}
	title={t('phone.hotstrings.title')}
	lead={t('phone.hotstrings.lead')}
>
	<FeatureIdeas features={data.features.hotstrings} full />
	<PhonePictures pictures={show('sum')} />
	<p class="next-page">
		<a class="more" {...link(ROUTES.expansion)}>{t('phone.hotstrings.link')}</a>
	</p>
</Section>

<Section
	id="hands"
	tone="alt"
	kicker={t('phone.hands.kicker')}
	title={t('phone.hands.title')}
	lead={t('phone.hands.lead')}
>
	<PhonePictures pictures={show('hands')} wide />
	<FeatureIdeas features={data.features.hands} full />
	<PhonePictures pictures={show('side', 'floating')} />
</Section>

<Section
	id="words"
	kicker={t('phone.words.kicker')}
	title={t('phone.words.title')}
	lead={t('phone.words.lead')}
>
	<PhonePictures pictures={show('accents', 'glued')} />
	<FeatureIdeas features={data.features.words} full />
</Section>

<Section
	id="adjust"
	tone="alt"
	kicker={t('phone.adjust.kicker')}
	title={t('phone.adjust.title')}
	lead={t('phone.adjust.lead')}
>
	<PhonePictures pictures={show('themes', 'list')} />
	<FeatureIdeas features={data.features.adjust} full />
	<PhonePictures pictures={show('thumbs', 'drawn', 'computer', 'physical')} />
</Section>

<Section
	id="privacy"
	tone="night"
	kicker={t('phone.privacy.kicker')}
	title={t('phone.privacy.title')}
	lead={t('phone.privacy.lead', { internet: t('phone.privacy.internet') })}
>
	<article class="column">
		<h3>{t('phone.privacy.kept.title')}</h3>
		<ul>
			{#each KEPT as id (id)}<li>{t(`phone.privacy.kept.${id}`)}</li>{/each}
		</ul>
		<h3>{t('phone.privacy.lists.title')}</h3>
		<ul>
			{#each LISTS as id (id)}<li>{t(`phone.privacy.lists.${id}`)}</li>{/each}
		</ul>
		<h3>{t('phone.privacy.gifs.title')}</h3>
		<ul>
			{#each GIFS as id (id)}<li>{t(`phone.privacy.gifs.${id}`)}</li>{/each}
		</ul>
		<h3>{t('phone.privacy.outside.title')}</h3>
		<ul>
			{#each OUTSIDE as id (id)}<li>{t(`phone.privacy.outside.${id}`)}</li>{/each}
		</ul>
		{#if LEGAL_PUBLISHED}
			<p class="next-page">
				<a class="more" {...link(ROUTES.privacy)}>{t('app.privacy.link')}</a>
			</p>
		{/if}
	</article>
</Section>

<Section
	id="install"
	kicker={t('phone.install.kicker')}
	title={t('phone.install.title')}
	lead={t('phone.install.lead')}
>
	<article class="install">
		<FileSteps file={data.file} steps={list('download.systems.android.steps')} />
	</article>
	<PhonePictures pictures={show('start')} />
	<p class="next-page">
		<a class="more" {...link(`${DOWNLOAD_PAGES.android}#problems`)}>{t('phone.install.link')}</a>
	</p>
</Section>

<Section
	id="settings"
	tone="alt"
	kicker={t('phone.guide.kicker')}
	title={t('phone.guide.title')}
	lead={t('phone.guide.lead')}
>
	<ol class="column guide">
		{#each SETTINGS as id (id)}
			<li>
				<h3>{t(`phone.guide.items.${id}.title`)}</h3>
				<p>{t(`phone.guide.items.${id}.text`)}</p>
				<p class="where">
					{t('phone.guide.menu')}
					<strong lang="fr">{t(`phone.guide.items.${id}.menu`)}</strong>
				</p>
			</li>
		{/each}
	</ol>
	<p class="next-page"><a class="more" {...link(ROUTES.phoneHelp)}>{t('phone.help.name')}</a></p>
</Section>

<Community />

<style>
	@layer page {
		.opening {
			padding-block: var(--gap-large) var(--band);
		}

		.opening .note {
			margin-block: 0 var(--gap);
		}

		.opening .actions {
			justify-content: center;
		}

		.install {
			margin-block-start: var(--gap-large);
		}

		h3 {
			font-size: var(--title-small);
		}

		.column h3 {
			margin-block-start: var(--gap-large);
		}

		.column ul {
			color: var(--muted);
			display: grid;
			gap: 0.75rem;
			list-style: disc;
			margin-block-start: 1rem;
			max-inline-size: 38rem;
			padding-inline-start: 1.25rem;
		}

		.guide {
			list-style: decimal;
			padding-inline-start: 1.5rem;
		}

		.guide h3 {
			text-align: start;
		}

		.guide p {
			color: var(--muted);
			margin-block-start: 0.5rem;
			max-inline-size: 38rem;
		}

		.where strong {
			color: var(--ink);
		}
	}
</style>
