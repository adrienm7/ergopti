<!-- apps/site/src/web/lib/components/site/SiteFooter.svelte -->

<!--
The footer. Its theme choice is plain radio buttons the token stylesheet reads
with :has(), so it works without a script, for the page; js/site.js keeps it for
the next ones, under the key the tools of the site use too.
-->

<script>
	import { resolve } from '$app/paths';
	import CommunityLinks from '#lib/components/site/CommunityLinks.svelte';
	import { translator } from '#lib/i18n/index.js';
	import { THEME_CHOICES, THEME_STORAGE_KEY } from '#lib/js/frameTheme.js';
	import { FOOTER, LEGAL, ROUTES } from '#lib/navigation.js';

	/** @type {{counted: boolean, lang?: string}} Whether visits are counted; the frame's language. */
	let { counted, lang } = $props();
	const { t } = translator();
</script>

<footer class="foot" {lang}>
	<div class="wrap foot-row">
		<nav aria-label={t('site.footer.title')}>
			<ul>
				{#each FOOTER as name (name)}
					<li><a href={resolve(ROUTES[name])}>{t(`nav.${name}`)}</a></li>
				{/each}
			</ul>
			<CommunityLinks />
			<ul>
				{#each LEGAL as name (name)}
					<li><a href={resolve(ROUTES[name])}>{t(`nav.${name}`)}</a></li>
				{/each}
			</ul>
		</nav>
		<fieldset class="themes" data-theme={THEME_STORAGE_KEY}>
			<legend>{t('site.footer.theme')}</legend>
			{#each THEME_CHOICES as theme, i (theme)}
				<label>
					<input type="radio" name="theme" value={theme} checked={i === 0} />
					<span>{t(`site.footer.theme_${theme}`)}</span>
				</label>
			{/each}
		</fieldset>
		<p>
			{t('site.footer.licence')}
			{t('site.footer.privacy')}
			{#if counted}{t('site.footer.counted')}{/if}
		</p>
	</div>
</footer>
