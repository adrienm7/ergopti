<!-- apps/site/src/web/lib/components/site/Pledge.svelte -->

<!-- What the app never asks for, said once for every page, with where to check it beside. -->

<script>
	import { pageTranslator } from '#lib/i18n/page.js';

	/** @type {{text: string, code: string, proofs: {route: string, label: string}[]}} */
	let { text, code, proofs } = $props();
	const { t, link } = pageTranslator();
</script>

<aside class="pledge" aria-label={t('pledge.label')}>
	<p class="never">{t('pledge.never')}<br /> {t('pledge.ever')}</p>
	<p>{text}</p>
	<ul>
		<li><a class="more" href={code} rel="external">{t('pledge.code')}</a></li>
		{#each proofs as { route, label } (route)}
			<li><a class="more" {...link(route)}>{label}</a></li>
		{/each}
	</ul>
</aside>

<style>
	@layer components {
		.pledge {
			color: var(--muted);
			display: grid;
			gap: 0.75rem;
			margin: var(--gap-large) auto;
			max-inline-size: 38rem;
			text-align: center;
		}

		.pledge p {
			text-wrap: balance;
		}

		.never {
			color: var(--ink);
			font-family: var(--display);
			font-size: var(--title-small);
			font-weight: 650;
			letter-spacing: -0.02em;
		}

		ul {
			display: flex;
			flex-wrap: wrap;
			gap: 0.25rem 1.5rem;
			justify-content: center;
		}
	}
</style>
