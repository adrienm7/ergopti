<!-- apps/site/src/web/lib/components/site/FingerLoads.svelte -->

<!-- What each finger types on two layouts, hand by hand. -->

<script>
	import Bar from './Bar.svelte';
	import { pageTranslator } from '#lib/i18n/page.js';

	/** @type {{note?: string, even?: boolean, names: string[], most: number, hands: {hand: string, fingers: {finger: string, shares: number[]}[]}[]}} */
	let { names, most, hands, note, even = false } = $props();
	const { t, number } = pageTranslator();
	const percent = (share) =>
		number(share / 100, { style: 'percent', minimumFractionDigits: 1, maximumFractionDigits: 1 });
</script>

<figure class="column">
	<figcaption><h3>{t('layout.load.title')}</h3></figcaption>
	<ul class="hands ranking">
		{#each hands as { hand, fingers } (hand)}
			<li>
				<h4>{t(`layout.load.${hand}`)}</h4>
				<ul>
					{#each fingers as { finger, shares } (finger)}
						<li>
							<strong>{t(`layout.load.${finger}`)}</strong>
							{#each shares as share, i (names[i])}
								<p class:ours={i === 0} class:even>
									<Bar name={names[i]} share={(share / most) * 100} value={percent(share)} />
								</p>
							{/each}
						</li>
					{/each}
				</ul>
			</li>
		{/each}
	</ul>
	<p class="note">{note ?? t('layout.load.note')}</p>
</figure>

<style>
	@layer components {
		figure {
			margin-block-start: var(--gap-large);
		}

		figcaption,
		.note {
			text-align: center;
		}

		.hands {
			display: grid;
			gap: 2rem clamp(2rem, 6vw, 4rem);
			grid-template-columns: repeat(auto-fit, minmax(min(100%, 18rem), 1fr));
			margin-block: 1.5rem;
		}

		.hands > li {
			container-type: inline-size;
		}

		.hands h4 {
			font-size: 1rem;
		}

		.hands ul {
			display: grid;
			gap: 1rem;
			margin-block-start: 1rem;
		}

		/* The bar goes under its name and value where the text is large for the room. */
		.hands p {
			align-items: center;
			display: grid;
			font-size: var(--text-small);
			gap: 0.25rem 0.75rem;
			grid-template-columns: 1fr auto;
		}

		/* Two layouts of equal standing: only the bar tells the first one. */
		.hands .even {
			font-weight: 400;
		}

		.hands :global(.track) {
			grid-column: 1 / -1;
			grid-row: 2;
		}

		@container (min-width: 16rem) {
			.hands p {
				grid-template-columns: 4.5rem minmax(2rem, 1fr) 3.75rem;
			}

			.hands :global(.track) {
				grid-column: auto;
				grid-row: auto;
			}
		}
	}
</style>
