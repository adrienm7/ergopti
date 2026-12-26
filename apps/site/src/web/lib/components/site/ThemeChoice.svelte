<!-- apps/site/src/web/lib/components/site/ThemeChoice.svelte -->

<!--
The theme choice: plain radio buttons the token stylesheet reads with :has(), so
it works without a script, for the page; js/site.js keeps it for the next ones,
under the key the tools of the site use too.
-->

<script>
	import { pageTranslator } from '#lib/i18n/page.js';
	import { THEME_CHOICES, THEME_STORAGE_KEY } from '#lib/js/frameTheme.js';

	const { t } = pageTranslator();
</script>

<fieldset class="themes" data-theme={THEME_STORAGE_KEY}>
	<legend>{t('site.footer.theme')}</legend>
	{#each THEME_CHOICES as theme, i (theme)}
		<label>
			<input type="radio" name="theme" value={theme} checked={i === 0} />
			<span>{t(`site.footer.theme_${theme}`)}</span>
		</label>
	{/each}
</fieldset>
