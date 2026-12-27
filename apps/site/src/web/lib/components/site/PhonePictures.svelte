<!-- apps/site/src/web/lib/components/site/PhonePictures.svelte -->

<!--
Real pictures of the phone keyboard, each with its caption, in the theme of the page.
Both looks are in the page and the stylesheet shows one, so the visitor's own choice of
theme needs no script; the one that is not shown is never downloaded.
-->

<script>
	import { asset } from '$app/paths';
	import { pageTranslator } from '#lib/i18n/page.js';

	/** @type {{pictures: {scene: string, width: number, height: number}[], wide?: boolean}} */
	let { pictures, wide = false } = $props();
	const { t } = pageTranslator();
</script>

<ul class={['pictures', { wide }]}>
	{#each pictures as { scene, width, height } (scene)}
		{@const image = {
			alt: t(`phone.pictures.${scene}.alt`),
			width,
			height,
			loading: 'lazy',
			decoding: 'async'
		}}
		<li>
			<figure>
				<img class="light" src={asset(`img/phone/${scene}-light.png`)} {...image} alt={image.alt} />
				<img
					class="dark"
					src={asset(`img/phone/${scene}-dark.png`)}
					{...image}
					alt={image.alt}
					hidden
				/>
				<figcaption>{t(`phone.pictures.${scene}.caption`)}</figcaption>
			</figure>
		</li>
	{/each}
</ul>

<style>
	@layer components {
		.pictures {
			align-items: center;
			display: flex;
			flex-wrap: wrap;
			gap: var(--gap-large) var(--gap);
			justify-content: center;
			margin-block-start: var(--gap-large);
		}

		li {
			inline-size: min(100%, 21rem);
		}

		.wide li {
			inline-size: min(100%, 50rem);
		}

		img {
			border: var(--hairline) solid var(--line);
			border-radius: var(--radius);
			inline-size: 100%;
		}

		.light {
			display: var(--only-light);
		}

		.dark {
			display: var(--only-dark);
		}

		figcaption {
			color: var(--muted);
			font-size: var(--text-small);
			margin-block-start: 0.75rem;
			text-align: center;
			text-wrap: balance;
		}
	}
</style>
