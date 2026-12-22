<!-- apps/site/src/web/lib/components/site/SiteFooter.svelte -->

<!--
The footer. Its theme choice is plain radio buttons the token stylesheet reads
with :has(), so it needs no script; it holds for the page, and « System » is
where every page starts.
-->

<script>
	import { resolve } from '$app/paths';
	import { translator } from '#lib/i18n/index.js';
	import { FOOTER, REPOSITORY, ROUTES } from '#lib/navigation.js';

	const { t } = translator();
	const THEMES = ['auto', 'light', 'dark'];
</script>

<footer class="foot">
	<div class="wrap foot-row">
		<nav aria-label={t('site.footer.title')}>
			<ul>
				{#each FOOTER as name (name)}
					<li><a href={resolve(ROUTES[name])}>{t(`nav.${name}`)}</a></li>
				{/each}
				<li><a href={REPOSITORY}>{t('site.footer.source')}</a></li>
			</ul>
		</nav>
		<fieldset class="themes">
			<legend>{t('site.footer.theme')}</legend>
			{#each THEMES as theme (theme)}
				<label>
					<input type="radio" name="theme" value={theme} checked={theme === 'auto'} />
					<span>{t(`site.footer.theme_${theme}`)}</span>
				</label>
			{/each}
		</fieldset>
		<p>{t('site.footer.licence')} {t('site.footer.privacy')}</p>
	</div>
</footer>
