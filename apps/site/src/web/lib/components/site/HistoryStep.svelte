<!-- apps/site/src/web/lib/components/site/HistoryStep.svelte -->

<!--
One version of the layout's history: its name, what changed in words, what our
analyzer measures, its keyboard, and the list of its changed keys, which says in
text all that the drawing marks.
-->

<script>
	import Drawing from '#lib/components/site/Drawing.svelte';
	import Keys from '#lib/components/site/Keys.svelte';
	import { pageTranslator } from '#lib/i18n/page.js';

	/** @type {{step: object, series: string}} */
	let { step, series } = $props();
	const { t, number, locale } = pageTranslator();
	/** The files whose name says more or less than a version. */
	const NAMES = {
		optim7_iso_unnumbered: 'unnumbered',
		optim7_iso_unnumbered_full: 'unnumbered_full',
		optim7_iso_v26_better_suited: 'better'
	};
	const months = new Intl.DateTimeFormat(locale, {
		month: 'long',
		timeZone: 'UTC',
		year: 'numeric'
	});
	const HALVES = ['left', 'right'];

	const name = $derived(
		NAMES[step.id]
			? t(`history.${NAMES[step.id]}`)
			: t(`history.names.${series}`, { version: step.version })
	);
	const board = $derived(t('history.board', { name }));
	const percent = ({ value, digits }) =>
		number(value, { style: 'percent', minimumFractionDigits: digits });
	const movements = $derived(
		step.moves
			? ['moved', 'added', 'removed']
					.filter((kind) => step.moves[kind].length > 0)
					.map((kind) => ({ kind, keys: step.moves[kind] }))
			: []
	);
	const place = ({ line, half, rank }) =>
		t(`history.${half ? `place_${half}` : 'place'}`, { row: t(`history.rows.${line}`), rank });
	/** Why there is no list of changes. */
	const without = $derived(step.version === null ? 'alone' : step.compared ? 'unchanged' : 'first');
</script>

<li class="step" id={step.id}>
	<header>
		<h3>{name}</h3>
		{#if step.date}<time datetime={step.date}>{months.format(new Date(step.date))}</time>{/if}
		{#if step.note}<p class="note-of-file">{step.note}</p>{/if}
		{#if step.unmoved.length > 0}
			<p>{t('history.unmoved')} <Keys keys={step.unmoved} /></p>
		{/if}
		{#if step.warned}<p>{t('history.warned')}</p>{/if}
		{#each movements as { kind, keys } (kind)}
			<p>{t(`history.${kind}`)} <Keys {keys} /></p>
		{:else}
			{#if step.changes.length > 0}<p>{t('history.same_letters')}</p>{/if}
		{/each}
		{#if step.changes.length === 0}<p>{t(`history.${without}`)}</p>{/if}
		{#if step.measures}
			<ul class="measures">
				{#each step.measures as measure (measure.id)}
					<li><strong>{percent(measure)}</strong> {t(`history.measures.${measure.id}`)}</li>
				{/each}
			</ul>
		{/if}
	</header>
	<figure class="board" class:halves={step.drawings.length > 1}>
		{#each step.drawings as svg, i (i)}
			<Drawing
				{svg}
				label={step.drawings.length > 1 ? `${board}, ${t(`history.half.${HALVES[i]}`)}` : board}
			/>
		{/each}
	</figure>
	{#if step.changes.length > 0}
		<details>
			<summary>{t('history.changes', { count: step.changes.length })}</summary>
			<p>{t('history.order')}</p>
			<table>
				<thead>
					<tr>
						<th scope="col">{t('history.key')}</th>
						<th scope="col">{t('history.before')}</th>
						<th scope="col">{t('history.after')}</th>
					</tr>
				</thead>
				<tbody>
					{#each step.changes as change, i (i)}
						<tr>
							<th scope="row">{place(change)}</th>
							<td>{change.before || t('history.nothing')}</td>
							<td>{change.after || t('history.nothing')}</td>
						</tr>
					{/each}
				</tbody>
			</table>
		</details>
	{/if}
</li>

<style>
	@layer components {
		/* Ninety keyboards: only those near the screen are laid out. */
		.step {
			border-block-start: var(--hairline) solid var(--line);
			contain-intrinsic-size: auto 36rem;
			content-visibility: auto;
			padding-block: var(--gap-large);
		}

		header {
			margin-inline: auto;
			max-inline-size: 48rem;
		}

		time {
			color: var(--muted);
		}

		.note-of-file {
			font-size: 1.1875rem;
			font-weight: 600;
		}

		header p {
			margin-block-start: 0.5rem;
			overflow-wrap: anywhere;
		}

		.measures {
			display: flex;
			flex-wrap: wrap;
			gap: 0.25rem 2rem;
			list-style: none;
			margin-block-start: 0.75rem;
			padding: 0;
		}

		.board {
			margin-block-start: 1.5rem;
			margin-inline: auto;
			max-inline-size: 56rem;
		}

		/* No halo here: ninety blurred gradients cost a weak computer more than they show. */
		.board::before {
			content: none;
		}

		/* The halves of a split keyboard: side by side, one above the other on a phone. */
		.halves {
			display: grid;
			gap: 1rem;
			grid-template-columns: repeat(auto-fit, minmax(min(100%, 20rem), 1fr));
		}

		.board :global(.changed :where(.keyviz-cap)) {
			stroke: var(--accent);
			stroke-width: 0.25rem;
		}

		.board :global(.changed-layer :where(.keyviz-cap)) {
			stroke: var(--accent);
			stroke-dasharray: 0.375rem 0.25rem;
			stroke-width: 0.1875rem;
		}

		/* An empty key is a plain outline here: a dashed one means that a layer changed. */
		.board :global(.keyviz-blank:where(:not(.changed-layer)) :where(.keyviz-cap)) {
			stroke-dasharray: none;
		}

		.board :global(.keyviz-badge) {
			fill: var(--accent);
			stroke: var(--raised);
		}

		details {
			margin: 1.5rem auto 0;
			max-inline-size: 48rem;
		}

		summary {
			cursor: pointer;
			font-weight: 600;
			padding-block: 0.625rem;
		}

		table {
			border-collapse: collapse;
			font-size: var(--text-small);
			inline-size: 100%;
			margin-block-start: 1rem;
			overflow-wrap: break-word;
		}

		:is(th, td) {
			border-block-end: var(--hairline) solid var(--line);
			padding: 0.5rem 0;
			text-align: start;
		}

		:is(th, td) + td,
		th + th {
			padding-inline-start: 0.5rem;
		}

		tbody th {
			font-weight: 400;
		}
	}
</style>
