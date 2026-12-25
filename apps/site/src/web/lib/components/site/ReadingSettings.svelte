<!-- apps/site/src/web/lib/components/site/ReadingSettings.svelte -->

<!--
The reading settings: each field is named as a preference of
{lab.ui}/a11y_prefs.js and holds one of its values. js/site.js opens the
dialog, fills it and applies each change; its button shows only when it can.
-->

<script>
	import { asset, resolve } from '$app/paths';
	import { page } from '$app/state';
	import paths from '#manifest/paths.json' with { type: 'json' };
	import { DEFAULT_LANGUAGE } from '#lib/i18n/languages.js';
	import { pageTranslator } from '#lib/i18n/page.js';
	import { READING_ATTRIBUTE, READING_STORAGE_KEY } from '#lib/js/earlyPreferences.js';
	import { ROUTES, isAt } from '#lib/navigation.js';
	import { publicRoot } from '#lib/publicRoot.js';

	const { t, link, language } = pageTranslator();
	const LISTS = {
		font: ['default', 'hyperlegible', 'dyslexic'],
		text: ['100', '125', '150', '200']
	};
	const BOXES = {
		spacing: 'wide',
		measure: 'short',
		align: 'start',
		contrast: 'high',
		colors: 'cvd',
		motion: 'reduce'
	};
	/** The page of the former one-page site's sections, for the home page's old anchors. */
	const FORMER_SECTIONS = '/ergopti/presentation';
</script>

<dialog
	class="settings"
	aria-labelledby="settings-title"
	closedby="any"
	data-owner={asset(`${publicRoot(paths, 'lab.ui')}/a11y_prefs.js`)}
	data-prefix={READING_ATTRIBUTE}
	data-storage={READING_STORAGE_KEY}
	data-refused={t('reading.refused')}
	data-missing={t('reading.missing')}
	data-former={isAt(page.route.id, ROUTES.home) && language === DEFAULT_LANGUAGE
		? resolve(FORMER_SECTIONS)
		: undefined}
>
	<form method="dialog">
		<h2 id="settings-title">{t('reading.title')}</h2>
		<p>{t('reading.lead')}</p>
		{#each Object.entries(LISTS) as [name, values] (name)}
			<label>
				{t(`reading.${name}.label`)}
				<select {name}>
					{#each values as value (value)}<option {value}>{t(`reading.${name}.${value}`)}</option
						>{/each}
				</select>
			</label>
		{/each}
		{#each Object.entries(BOXES) as [name, value] (name)}
			<label><input type="checkbox" {name} {value} />{t(`reading.${name}`)}</label>
		{/each}
		<p role="status"></p>
		<menu>
			<li><button class="button" type="submit">{t('reading.close')}</button></li>
			<li><button type="reset">{t('reading.reset')}</button></li>
			<li><a {...link(ROUTES.accessibility)}>{t('nav.accessibility')}</a></li>
		</menu>
	</form>
</dialog>
