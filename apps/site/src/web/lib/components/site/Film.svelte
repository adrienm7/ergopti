<!-- apps/site/src/web/lib/components/site/Film.svelte -->

<!--
The presentation film, played from the latest release: the site never serves it.
Only its poster comes with the page. js/film.js puts the player in its place on a
click; without a script the same link opens the film itself. Its captions exist in
both languages, and its words are written below it (WCAG 1.2.2, 1.2.1).
-->

<script>
	import { asset } from '$app/paths';
	import transcripts from '../../../content/data/_generated/film-captions.json';
	import paths from '#manifest/paths.json' with { type: 'json' };
	import products from '#manifest/products.json' with { type: 'json' };
	import { pageTranslator } from '#lib/i18n/page.js';
	import { LANGUAGES } from '#lib/i18n/languages.js';
	import { LATEST_RELEASE } from '#lib/navigation.js';
	import { releaseAsset } from '#lib/releaseMedia.js';

	const { t, language } = pageTranslator();
	const film = `${LATEST_RELEASE}/download/${releaseAsset(paths, products, 'promo_film')}`;
	const captions = LANGUAGES.map((code) => ({
		lang: code,
		label: new Intl.DisplayNames([code], { type: 'language' }).of(code),
		src: asset(`media/film/captions.${code}.vtt`)
	}));
</script>

<svelte:head><script type="module" src={asset('js/film.js')}></script></svelte:head>

<figure class="film">
	<a
		href={film}
		data-captions={JSON.stringify(captions)}
		data-name={t('app.film.name')}
		data-failed={t('app.film.failed')}
	>
		<img
			src={asset('media/film/poster.jpg')}
			alt=""
			width="1920"
			height="1080"
			loading="lazy"
			decoding="async"
		/>
		<strong>{t('app.film.play')}</strong>
	</a>
	<p role="status"></p>
</figure>
<details class="fold transcript">
	<summary>{t('app.film.transcript')}</summary>
	<ol>
		{#each transcripts[language] as line (line)}<li>{line}</li>{/each}
	</ol>
</details>

<style>
	@layer page {
		.film,
		.transcript {
			margin-inline: auto;
			max-inline-size: 60rem;
		}

		.film {
			margin-block: 2.5rem 1.5rem;
		}

		a {
			color: inherit;
			display: grid;
			gap: 1rem;
			text-decoration: none;
		}

		img {
			block-size: auto;
			border-radius: var(--radius);
			inline-size: 100%;
		}

		a strong {
			align-items: center;
			background: var(--action);
			border-radius: var(--round);
			color: var(--on-action);
			display: inline-flex;
			font-weight: 600;
			min-block-size: var(--target);
			padding-inline: 1.5rem;
			place-self: end center;
		}

		/* On the picture where it leaves its words free, below it on a phone. */
		@media (min-width: 40rem) {
			a > * {
				grid-area: 1 / 1;
			}

			a strong {
				margin-block-end: 5%;
			}
		}

		.film :global(video) {
			aspect-ratio: 16 / 9;
			border-radius: var(--radius);
			display: block;
			inline-size: 100%;
		}

		.film p:empty {
			display: none;
		}

		.film p {
			margin-block-start: 1rem;
			text-align: center;
		}

		ol {
			display: grid;
			gap: 0.5rem;
			list-style: decimal;
			padding: 0 0 1.5rem 1.5rem;
		}
	}
</style>
