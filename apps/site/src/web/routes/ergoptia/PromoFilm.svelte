<!-- apps/site/src/web/routes/ergoptia/PromoFilm.svelte -->

<!--
==============================================================================
MODULE: Promotional Film
DESCRIPTION:
The film at the top of the presentation page. The MP4 is never committed or
deployed with the site: it is a release asset, played from the release of
the page's channel (stable or dev) through the release_media and
release_download entries of manifest/paths.json. The poster and the
captions are same-origin files generated beside each other.

FEATURES & RATIONALE:
1. No autoplay: the film starts only from its own controls.
2. Lazy: the release is looked up only when the section nears the viewport,
   and preload="none" keeps the browser from fetching the film before play.
3. Never throws: when the channel has no release, or its release has no
   film (a dev build, a release older than the film), the page keeps the
   poster, shows a localized note and logs why in the console.
4. Accessible: captions in the page's language (WCAG 1.2.2), a transcript
   tied by aria-describedby (WCAG 1.2.1), labelled controls.
==============================================================================
-->

<script>
	import { onMount } from 'svelte';
	import { asset } from '$app/paths';
	import paths from '#manifest/paths.json';
	import products from '#manifest/products.json';
	import { getRelease } from '#lib/js/getGitHubRelease.js';
	import { releaseMediaSource } from '#lib/releaseMedia.js';
	import transcripts from '../../content/data/_generated/film-captions.json';
	import { i18n, t } from './i18n.svelte.js';

	const MEDIUM = 'promo_film';
	/** How far below the viewport the release lookup starts. */
	const LOOKUP_MARGIN = '300px';

	/** @type {'checking' | 'ready' | 'missing'} */
	let status = $state('checking');
	let src = $state('');
	/** @type {HTMLElement | undefined} */
	let section = $state();
	/** @type {HTMLVideoElement | undefined} */
	let video = $state();
	const captionLang = $derived(i18n.lang === 'fr' ? 'fr' : 'en');

	// A track's default applies only at load: a language switch afterwards
	// shows the captions of the new language and hides the other.
	$effect(() => {
		if (!video) return;
		for (const track of video.textTracks)
			track.mode = track.language === captionLang ? 'showing' : 'disabled';
	});
	const transcript = $derived(transcripts[i18n.lang] ?? transcripts.fr);

	/**
	 * Finds the film in the release of the page's channel. Logs and keeps the
	 * poster instead of throwing: a page without its film still works.
	 */
	async function lookUp() {
		try {
			const found = releaseMediaSource(paths, products, MEDIUM, await getRelease());
			if (found.src === null) {
				console.warn(`promo film: ${found.reason}; showing the poster.`);
				status = 'missing';
				return;
			}
			src = found.src;
			status = 'ready';
		} catch (error) {
			console.error('promo film: the release lookup failed; showing the poster.', error);
			status = 'missing';
		}
	}

	onMount(() => {
		if (typeof IntersectionObserver === 'undefined') {
			lookUp();
			return undefined;
		}
		const observer = new IntersectionObserver(
			(entries) => {
				if (!entries.some((entry) => entry.isIntersecting)) return;
				observer.disconnect();
				lookUp();
			},
			{ rootMargin: LOOKUP_MARGIN }
		);
		observer.observe(section);
		return () => observer.disconnect();
	});
</script>

<section class="ep-film ep-wrap" aria-labelledby="ep-film-title" bind:this={section}>
	<h2 id="ep-film-title" class="ep-film-title">{t('Le film de présentation')}</h2>
	<figure class="ep-film-frame">
		<video
			class="ep-film-video"
			controls={status === 'ready'}
			preload="none"
			playsinline
			poster={asset('media/film/poster.jpg')}
			src={status === 'ready' ? src : undefined}
			aria-label={t('Film de présentation, sous-titré')}
			aria-describedby="ep-film-transcript"
			data-film-status={status}
			bind:this={video}
		>
			<!-- Both tracks stay in the markup (Svelte and the captions gate read
			     them there); the page language picks the default and the one shown. -->
			<track
				kind="captions"
				srclang="fr"
				label="Français"
				src={asset('media/film/captions.fr.vtt')}
				default={i18n.lang === 'fr'}
			/>
			<track
				kind="captions"
				srclang="en"
				label="English"
				src={asset('media/film/captions.en.vtt')}
				default={i18n.lang !== 'fr'}
			/>
		</video>
		{#if status === 'missing'}
			<figcaption class="ep-film-note" role="note">
				{t('Le film n’est pas publié pour cette version : seule son affiche est visible.')}
			</figcaption>
		{/if}
	</figure>
	<details class="ep-film-transcript" id="ep-film-transcript">
		<summary>{t('Transcription du film')}</summary>
		<ol>
			{#each transcript as line, i (i)}
				<li>{line}</li>
			{/each}
		</ol>
	</details>
</section>

<style>
	.ep-film-title {
		color: var(--ink);
		font-size: clamp(1.4rem, 3vw, 2rem);
		margin: 0 0 16px;
		text-align: center;
	}

	.ep-film-frame {
		margin: 0 auto;
		max-width: 960px;
	}

	.ep-film-video {
		aspect-ratio: 16 / 9;
		background: #000;
		border-radius: 16px;
		display: block;
		width: 100%;
	}

	.ep-film-note,
	.ep-film-transcript {
		color: var(--ink);
		margin: 12px auto 0;
		max-width: 960px;
	}

	.ep-film-note {
		text-align: center;
	}

	.ep-film-transcript summary {
		cursor: pointer;
	}
</style>
