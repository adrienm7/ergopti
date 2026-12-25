<!-- apps/site/src/web/lib/components/site/LanguageChoice.svelte -->

<!--
The language of the page: a list that opens under its button, each language by
its flag and its own name. It opens without a script; js/site.js closes it on a
click elsewhere and with Escape.
-->

<script>
	import { asset } from '$app/paths';
	import { pageLanguages, pageTranslator } from '#lib/i18n/page.js';

	const { t } = pageTranslator();
	const languages = $derived(pageLanguages());
	const shown = $derived(languages.find(({ current }) => current));
</script>

{#snippet named(language)}
	<img src={asset(`img/flags/${language}.png`)} alt="" width="24" height="18" />
	<span class="language-name" lang={language}>{t(`languages.${language}`)}</span>
{/snippet}

<details class="language">
	<summary>
		<span class="spoken">{t('site.language')}</span>
		{@render named(shown.language)}
	</summary>
	<ul>
		{#each languages as { language, href, current } (language)}
			<li>
				<a {href} hreflang={language} aria-current={current ? 'true' : undefined}
					>{@render named(language)}</a
				>
			</li>
		{/each}
	</ul>
</details>
