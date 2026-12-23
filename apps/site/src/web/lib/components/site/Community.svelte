<!-- apps/site/src/web/lib/components/site/Community.svelte -->

<!-- « Get help, take part »: what each place is for, and where each link lands. -->

<script>
	import Section from '#lib/components/site/Section.svelte';
	import { pageTranslator } from '#lib/i18n/page.js';
	import { DISCORD, ISSUES, REPOSITORY } from '#lib/navigation.js';

	const { t } = pageTranslator();
	const PLACES = {
		github: { source: REPOSITORY, report: `${ISSUES}/new/choose` },
		discord: { join: DISCORD }
	};
</script>

<Section
	id="community"
	kicker={t('community.kicker')}
	title={t('community.title')}
	lead={t('community.lead')}
>
	<ul class="places">
		{#each Object.entries(PLACES) as [id, links] (id)}
			<li class="card">
				<svg class="mark large" aria-hidden="true"><use href="#icon-{id}" /></svg>
				<h3>{t(`community.${id}.name`)}</h3>
				<p>{t(`community.${id}.text`)}</p>
				<p class="small">{t(`community.${id}.note`)}</p>
				<ul class="links">
					{#each Object.entries(links) as [action, href] (action)}
						<li>
							<a class="more" {href} rel="external">{t(`community.${id}.${action}`)}</a>
						</li>
					{/each}
				</ul>
			</li>
		{/each}
	</ul>
</Section>

<style>
	@layer page {
		.places {
			display: grid;
			gap: var(--gap);
			grid-template-columns: repeat(auto-fit, minmax(min(100%, 24rem), 1fr));
			margin-block-start: var(--gap-large);
		}

		.card {
			align-content: start;
			display: grid;
			gap: 0.5rem;
		}

		.large {
			block-size: 2.25rem;
			inline-size: 2.25rem;
		}

		h3 {
			font-size: var(--title-small);
		}

		.small {
			color: var(--muted);
			font-size: var(--text-small);
		}

		.links {
			display: flex;
			flex-wrap: wrap;
			gap: 0 1.5rem;
		}
	}
</style>
