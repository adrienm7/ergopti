<!-- apps/site/src/web/lib/components/site/LanguageChoice.svelte -->

<!--
The language of the page: a list that opens under its button, each language by
its flag and its own name. It opens without a script; js/site.js closes it on a
click elsewhere and with Escape. The language shown is no link: the address of
the page itself would come before the menu, in another order on every page.
-->

<script>
	import { asset } from '$app/paths';
	import { pageLanguages, pageTranslator } from '#lib/i18n/page.js';

	const { t } = pageTranslator();
	const languages = $derived(pageLanguages());
	const shown = $derived(languages.find(({ current }) => current));
</script>

{#snippet named(language, label = '')}
	<img src={asset(`img/flags/${language}.png`)} alt={label} width="24" height="18" />
	<bdi lang={language}>{t(`languages.${language}`)}</bdi>
{/snippet}

<details class="language">
	<summary>
		{@render named(shown.language, t('site.language'))}
	</summary>
	<ul>
		{#each languages as { language, href, current } (language)}
			<li>
				{#if current}
					<strong aria-current="true">{@render named(language)}</strong>
				{:else}
					<a {href} hreflang={language}>{@render named(language)}</a>
				{/if}
			</li>
		{/each}
	</ul>
</details>
