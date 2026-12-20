<!-- apps/site/src/web/routes/ergoptia/AiSection.svelte -->

<!--
==============================================================================
MODULE: Ergoptia Page — AI Predictions
DESCRIPTION:
The LLM story, entirely data-driven: local backends, the nine remote API
providers, the model catalog and the prompt profiles all come from the same
JSON files the drivers load at boot (via +page.server.js). The tooltip
mockups faithfully mirror the driver's real color code.

FEATURES & RATIONALE:
1. Zero Drift: add a provider/model/profile to the driver and this section
   updates on the next deploy — nothing here is hand-maintained.
2. Local First: the privacy argument (local inference, loopback-only
   servers, encrypted API keys) is a core differentiator and is stated
   prominently.
==============================================================================
-->

<script>
	import { moveTab } from './tabs.js';
	import DriverFrame from './DriverFrame.svelte';
	import { countup } from './countup.js';
	import { reveal } from './reveal.js';
	import WindowChrome from './WindowChrome.svelte';
	import { ui } from './state.svelte.js';
	import { localized, t } from './i18n.svelte.js';

	/**
	 * @type {{
	 *   catalog: Array<{name: string, modelCount: number, familyCount: number, families: string, range: string | null}>,
	 *   totals: {providers: number, models: number, families: number},
	 *   range: {min: string, max: string},
	 *   apiProviders: Array<{id: string, label: string, defaultModel: string}>,
	 *   profiles: Array<{id: string, label: string, labelEn: string, batch: boolean}>,
	 *   defaults: {debounceMs: number, numPredictions: number, contextLength: number, ollamaPort: number, mlxPort: number},
	 *   geo: Record<string, {width: number, height: number}>
	 * }}
	 */
	let { catalog, totals, range, apiProviders, profiles, defaults, geo } = $props();

	// Tooltip mockup tabs — the three usage modes of the AI tooltip, using
	// the driver's real color code (gray context, green corrections, orange
	// predictions, yellow active-line marker).
	let modes = $derived([
		{ id: 'predict', label: t('Prédiction') },
		{ id: 'correct', label: t('Correction') },
		{ id: 'both', label: t('Correction + prédiction') }
	]);
	let activeMode = $state('both');

	// Descriptions used on the profile cards, keyed by profile id. The
	// labels themselves come from the driver's locale files at build time.
	let profileNotes = $derived({
		raw: t(
			'Aucune instruction injectée : le modèle reçoit le contexte brut et continue. Idéal pour le code et les formats stricts.'
		),
		basic: t(
			'Instruction minimale : continuer le texte entre N et M mots, sans commentaire. Le compromis vitesse/qualité par défaut.'
		),
		advanced: t(
			'Deux lignes en sortie : la fin de phrase corrigée, puis la suite prédite. Bilingue FR/EN, avec exemples intégrés pour les petits modèles.'
		),
		batch_advanced: t(
			'Le contrat « Avancé », mais N suggestions distinctes en une seule requête — beaucoup plus économique que N appels.'
		)
	});
</script>

<section class="ai" id="ep-ia" style="--section-accent: var(--family-ia);">
	<div class="ai-glow" aria-hidden="true"></div>
	<div class="ep-wrap">
		<header class="section-head" use:reveal>
			<p class="kicker">{t('Prédictions IA')}</p>
			<h2>{t('Une IA qui écrit avec vous. Chez vous.')}</h2>
			<p class="lead">
				{@html t(
					'Le driver embarque un pont vers un modèle de langage qui tourne <strong>sur votre machine</strong>. Il corrige la fin de votre phrase et propose la suite — validables en une touche, sans que rien ne parte dans le cloud.'
				)}
			</p>
		</header>

		<!-- Faithful tooltip mockup with mode tabs -->
		<figure class="ai-demo" use:reveal>
			<div class="mode-tabs" role="tablist" aria-label={t('Mode du tooltip IA')}>
				{#each modes as m, i (m.id)}
					<button
						type="button"
						role="tab"
						id="ai-mode-tab-{m.id}"
						aria-selected={activeMode === m.id}
						aria-controls="ai-mode-panel"
						tabindex={activeMode === m.id ? 0 : -1}
						class:active={activeMode === m.id}
						onclick={() => (activeMode = m.id)}
						onkeydown={(event) =>
							moveTab(event, i, modes.length, (next) => (activeMode = modes[next].id))}
					>
						{m.label}
					</button>
				{/each}
			</div>

			<div
				class="ai-window ep-window os-{ui.osStyle}"
				id="ai-mode-panel"
				role="tabpanel"
				aria-labelledby="ai-mode-tab-{activeMode}"
			>
				<WindowChrome title={t('~/inbox/brouillon.eml')} />

				<div class="ai-body">
					{#if activeMode === 'predict'}
						<p class="ai-context">
							{t('Bonjour Madame, je vous écris pour')}
							<span class="caret" aria-hidden="true"></span>
						</p>
						<div class="hs-tooltip">
							<ol class="tt-list">
								<li class="tt-line tt-line--selected">
									<span class="tt-spark" aria-hidden="true">✨</span>
									<span class="tt-eq">{t('…je vous écris pour')}</span>
									<span class="tt-nw"> {t('vous proposer un rendez-vous mardi prochain.')}</span>
									<span class="tt-shortcut">⌥1</span>
								</li>
								<li class="tt-line">
									<span class="tt-eq tt-dim">{t('…je vous écris pour')}</span>
									<span class="tt-nw tt-dim">
										{t('faire suite à notre échange de la semaine dernière.')}</span
									>
									<span class="tt-shortcut tt-dim">⌥2</span>
								</li>
								<li class="tt-line">
									<span class="tt-eq tt-dim">{t('…je vous écris pour')}</span>
									<span class="tt-nw tt-dim">
										{t('accuser réception de votre dossier complet.')}</span
									>
									<span class="tt-shortcut tt-dim">⌥3</span>
								</li>
							</ol>
							<p class="tt-hint">{t('Tab = accepter · ↑↓ = naviguer · Échap = ignorer')}</p>
							<p class="tt-info">{t('Llama 3.2 3B · Ollama · Basique — ⏱ 0,18 s')}</p>
						</div>
					{:else if activeMode === 'correct'}
						<p class="ai-context">
							{t('Je vous remercie de me')}
							<span class="typo">{t('recevoire')}</span>
							{t('demain matin.')}<span class="caret" aria-hidden="true"></span>
						</p>
						<div class="hs-tooltip">
							<ol class="tt-list">
								<li class="tt-line tt-line--selected">
									<span class="tt-spark" aria-hidden="true">✨</span>
									<span class="tt-eq">{t('Je vous remercie de me')}</span>
									<span class="tt-corr"> {t('recevoir')}</span>
									<span class="tt-eq"> {t('demain matin.')}</span>
									<span class="tt-shortcut">⌥1</span>
								</li>
							</ol>
							<p class="tt-hint">{t('Tab = accepter')}</p>
							<p class="tt-info">{t('Llama 3.2 3B · Ollama · Avancé — ⏱ 0,21 s')}</p>
						</div>
					{:else}
						<p class="ai-context">
							{t('Le projet est')}
							<span class="typo">{t('paralèle')}</span>
							{t('à')}
							<span class="caret" aria-hidden="true"></span>
						</p>
						<div class="hs-tooltip">
							<ol class="tt-list">
								<li class="tt-line tt-line--selected">
									<span class="tt-spark" aria-hidden="true">✨</span>
									<span class="tt-eq">{t('Le projet est')}</span>
									<span class="tt-corr"> {t('parallèle')}</span>
									<span class="tt-eq"> {t('à')}</span>
									<span class="tt-nw">
										{t('celui de l’an dernier, avec un budget revu à la hausse.')}</span
									>
									<span class="tt-shortcut">⌥1</span>
								</li>
								<li class="tt-line">
									<span class="tt-eq tt-dim">{t('Le projet est')}</span>
									<span class="tt-corr tt-dim"> {t('parallèle')}</span>
									<span class="tt-eq tt-dim"> {t('à')}</span>
									<span class="tt-nw tt-dim"> {t('ceux que nous avons livrés en 2024.')}</span>
									<span class="tt-shortcut tt-dim">⌥2</span>
								</li>
							</ol>
							<p class="tt-hint">{t('Tab = accepter la correction ET la suite')}</p>
							<p class="tt-info">{t('Mistral 7B · Ollama · Avancé — ⏱ 0,34 s')}</p>
						</div>
						<p class="ai-punch">
							{@html t(
								'Un seul <kbd>Tab</kbd> insère la correction <strong>et</strong> la suite : 80 caractères pour 1 frappe.'
							)}
						</p>
					{/if}
				</div>
			</div>

			<figcaption class="ai-legend">
				{t('Code couleur réel du driver :')}
				<span class="lg-gray">{t('contexte')}</span> ·
				<span class="lg-green">{t('correction')}</span>
				· <span class="lg-orange">{t('prédiction')}</span> ·
				<span class="lg-yellow">{t('✨ ligne active')}</span>.
				{t(
					'{n} suggestions, déclenchées après {ms} ms d’inactivité sur les {chars} derniers caractères — tout est réglable.',
					{ n: defaults.numPredictions, ms: defaults.debounceMs, chars: defaults.contextLength }
				)}
			</figcaption>
		</figure>

		<!-- Step 1 — local backends -->
		<section class="ai-step" use:reveal>
			<h3>
				<span class="step-badge">1</span>
				<span class="step-title">{t('Choisissez votre moteur — local d’abord')}</span>
			</h3>
			<ul class="backend-grid">
				<li>
					<article class="ep-card ep-card--hover backend-card">
						<header>
							<span class="backend-icon" aria-hidden="true">🦙</span>
							<hgroup>
								<h4>Ollama</h4>
								<p class="backend-aud">Windows · macOS · Linux</p>
							</hgroup>
							<span class="backend-port">port {defaults.ollamaPort}</span>
						</header>
						<p>
							{t(
								'Le plus simple à installer — le driver propose même de le faire pour vous. Catalogue de modèles immense, serveur local en écoute uniquement sur votre machine.'
							)}
						</p>
					</article>
				</li>

				<li>
					<article class="ep-card ep-card--hover backend-card">
						<header>
							<span class="backend-icon" aria-hidden="true">⚡</span>
							<hgroup>
								<h4>MLX</h4>
								<p class="backend-aud">macOS · Apple Silicon (M1 → M4)</p>
							</hgroup>
							<span class="backend-port">port {defaults.mlxPort}</span>
						</header>
						<p>
							{t(
								'Inférence accélérée par le GPU des puces Apple. Détecté et sélectionné automatiquement sur les machines compatibles — réponses sous 100 ms sur les petits modèles.'
							)}
						</p>
					</article>
				</li>
			</ul>

			<!-- Remote API providers — dynamic, from api_providers.json -->
			<div class="api-band">
				<p class="api-lead">
					{@html t(
						'Envie d’un modèle plus puissant ? Branchez une clé API — <strong>{n} fournisseurs</strong> pris en charge, clés chiffrées localement (Trousseau macOS, DPAPI Windows) :',
						{ n: apiProviders.length }
					)}
				</p>
				<ul class="api-chips">
					{#each apiProviders as p}
						<li
							class="api-chip"
							title={p.defaultModel
								? t('Modèle par défaut : {model}', { model: p.defaultModel })
								: t('Endpoint personnalisé')}
						>
							{p.label}
						</li>
					{/each}
				</ul>
				<p class="api-note">
					{t('Liste générée depuis le fichier de configuration du driver — toujours à jour.')}
				</p>
			</div>
		</section>

		<!-- Step 2 — model catalog -->
		<section class="ai-step" use:reveal>
			<h3>
				<span class="step-badge">2</span>
				<span class="step-title"
					>{t('Choisissez votre modèle parmi')}
					<span use:countup={totals.models}>{totals.models}</span></span
				>
			</h3>
			<p class="step-lead">
				{@html t(
					'Un catalogue curé de <strong>{models} modèles open-weights</strong> issus de <strong>{providers} fournisseurs</strong> ({families} familles), du {min} qui répond en 50 ms au {max} ultra-contextuel. Le menu affiche la RAM et l’espace disque requis avant tout téléchargement — et accepte n’importe quel identifiant HuggingFace ou tag Ollama en plus.',
					{
						models: totals.models,
						providers: totals.providers,
						families: totals.families,
						min: range.min,
						max: range.max
					}
				)}
			</p>
			<ul class="provider-grid">
				{#each catalog as p, i}
					<li class="provider" use:reveal={{ delay: (i % 6) * 50 }}>
						<p class="provider-name" lang="en">{p.name}</p>
						<p class="provider-family" title={p.families}>{p.families}</p>
						<div class="provider-meta">
							<span class="provider-count"
								>{p.modelCount > 1
									? t('{n} modèles', { n: p.modelCount })
									: t('{n} modèle', { n: p.modelCount })}</span
							>
							{#if p.range}
								<span class="provider-range">{p.range}</span>
							{/if}
						</div>
					</li>
				{/each}
			</ul>
			<div class="browser-embed">
				<p class="step-lead">
					{@html t(
						'Et voici la <strong>vraie fenêtre</strong> du navigateur de modèles, alimentée ici avec ce même catalogue — triez, cherchez, comparez :'
					)}
				</p>
				<DriverFrame
					id="model_browser"
					width={geo.model_browser?.width ?? 900}
					height={geo.model_browser?.height ?? 580}
					displayHeight={520}
				/>
			</div>
			<p class="api-note">
				{@html t(
					'Catalogue généré depuis <code>models.json</code> — le même fichier que lit le driver.'
				)}
			</p>
		</section>

		<!-- Step 3 — prompt profiles -->
		<section class="ai-step" use:reveal>
			<h3>
				<span class="step-badge">3</span>
				<span class="step-title">{t('Choisissez (ou écrivez) votre profil de prompt')}</span>
			</h3>
			<ul class="profile-grid">
				{#each profiles as p}
					<li>
						<article class="ep-card profile-card">
							<header class="profile-head">
								<span class="profile-label">{localized(p.label, p.labelEn)}</span>
								{#if p.batch}<span class="profile-batch">batch</span>{/if}
							</header>
							<p>{profileNotes[p.id] ?? ''}</p>
						</article>
					</li>
				{/each}
			</ul>
			<p class="step-foot">
				{@html t(
					'L’éditeur de prompts intégré accepte vos propres instructions avec les variables <code>&#123;context&#125;</code>, <code>&#123;min_words&#125;</code>, <code>&#123;max_words&#125;</code> — imposez un ton, une langue, un métier. <em>« Termine mes phrases comme Hemingway »</em> est un profil valide.'
				)}
			</p>
		</section>
	</div>
</section>

<style>
	.ai {
		position: relative;
	}

	.ai-glow {
		background: radial-gradient(
			ellipse at center,
			rgba(236, 64, 122, 0.1) 0%,
			rgba(236, 64, 122, 0) 65%
		);
		height: 500px;
		left: 50%;
		pointer-events: none;
		position: absolute;
		top: 0;
		transform: translateX(-50%);
		width: min(900px, 100vw);
		z-index: -1;
	}

	/* ─── Demo window + tabs ────────────────────────────────── */

	.ai-demo {
		margin: 0 auto clamp(40px, 6vw, 64px);
		max-width: 780px;
	}

	.mode-tabs {
		background: var(--surface);
		border: 1px solid var(--border);
		/* Half the height of one row, a pill until the tabs wrap; a 999 px
		   radius would round a wrapped two-row box into its corner tabs. */
		border-radius: 22px;
		display: flex;
		/* At 400 % zoom the three tabs are wider than the figure: they wrap
		   inside it instead of running past the page's edge. */
		flex-wrap: wrap;
		gap: 2px;
		justify-content: center;
		margin: 0 auto 18px;
		max-inline-size: 100%;
		padding: 4px;
		width: fit-content;
	}

	.mode-tabs button {
		background: transparent;
		border: 0;
		border-radius: 999px;
		color: var(--ink-faint);
		cursor: pointer;
		font: inherit;
		font-size: 0.85rem;
		font-weight: 600;
		/* Never narrower than its name: the 44 px minimum of accessibility.css
		   replaces a flex item's own minimum, and at 200 % text « Correction »
		   ran over « Prediction ». */
		min-inline-size: min-content;
		padding: 7px 16px;
		transition:
			background-color 0.25s var(--ease),
			color 0.25s var(--ease);
	}

	.mode-tabs button:hover {
		color: var(--ink-soft);
	}

	.mode-tabs button.active {
		background: rgba(236, 64, 122, 0.16);
		color: #fff;
	}

	.ai-body {
		padding: 24px 26px 26px;
	}

	.ai-context {
		color: var(--ink);
		font-family: 'SF Mono', 'Cascadia Code', Menlo, Consolas, monospace;
		font-size: 1rem;
		line-height: 1.6;
		margin: 0 0 18px;
		text-align: left;
	}

	.typo {
		text-decoration: underline wavy rgba(229, 57, 53, 0.75) 1.5px;
		text-underline-offset: 3px;
	}

	.ai-punch {
		color: var(--ink-soft);
		font-size: 0.9rem;
		margin: 14px 0 0;
		text-align: center;
	}

	/* ─── Faithful driver tooltip (mirrors tooltip_llm colors) ── */

	.hs-tooltip {
		background: #101010;
		border: 1px solid rgba(255, 255, 255, 0.16);
		border-radius: 10px;
		box-shadow: 0 16px 50px -12px rgba(0, 0, 0, 0.8);
		font-family: 'SF Mono', 'Cascadia Code', Menlo, Consolas, monospace;
		font-size: 0.82rem;
		line-height: 1.55;
		overflow: hidden;
		padding: 10px 0 0;
	}

	/* The suggestions are an ordered list: the reset gives back the tooltip's
	 * own line height and alignment that the global list rules override. */
	.tt-list {
		text-align: inherit;
	}

	.tt-line {
		display: block;
		line-height: inherit;
		padding: 4px 14px;
		text-align: inherit;
	}

	.tt-line--selected {
		background: rgba(250, 225, 56, 0.07);
	}

	.tt-spark {
		color: #fae138;
		margin-right: 6px;
	}

	/* Greys and dimming keep a 7:1 contrast on the #101010 tooltip and on the
	   selected line (WCAG 1.4.6, AAA). */
	.tt-eq {
		color: #c8c8c8;
	}

	.tt-corr {
		color: #41e566;
		font-weight: 700;
	}

	.tt-nw {
		color: #ff9d1c;
		font-weight: 700;
	}

	.tt-shortcut {
		background: rgba(255, 255, 255, 0.08);
		border-radius: 5px;
		/* 7:1 on the tooltip's wash, where 65 % white read 6.5:1 (WCAG 1.4.6). */
		color: rgba(255, 255, 255, 0.8);
		float: right;
		font-size: 0.72rem;
		margin-left: 10px;
		padding: 1px 7px;
	}

	.tt-dim {
		opacity: 0.9;
	}

	.tt-hint {
		border-top: 1px solid rgba(255, 255, 255, 0.08);
		color: rgba(255, 255, 255, 0.7);
		font-size: 0.72rem;
		line-height: inherit;
		margin: 8px 0 0;
		max-width: none;
		padding: 7px 14px;
		text-align: center;
	}

	.tt-info {
		background: rgba(255, 255, 255, 0.04);
		color: rgba(255, 255, 255, 0.7);
		font-size: 0.7rem;
		line-height: inherit;
		margin: 0;
		max-width: none;
		padding: 6px 14px;
		text-align: right;
	}

	.ai-legend {
		color: var(--ink-faint);
		font-size: 0.82rem;
		line-height: 1.6;
		margin: 16px auto 0;
		max-width: min(640px, 55ch);
		text-align: center;
	}

	.lg-gray {
		color: #c4c4c4;
		font-weight: 600;
	}
	.lg-green {
		color: #41e566;
		font-weight: 600;
	}
	.lg-orange {
		color: #ff9d1c;
		font-weight: 600;
	}
	.lg-yellow {
		color: #fae138;
		font-weight: 600;
	}

	/* ─── Steps ─────────────────────────────────────────────── */

	/* Each step is a sub-section with its own heading; it cancels the page's
	 * top-level section padding, positioning and chapter divider. */
	.ai-step {
		margin-bottom: clamp(36px, 5vw, 56px);
		padding-block: 0;
		position: static;
	}

	.ai .ai-step::before {
		content: none;
	}

	/* Flex with the title wrapped in its own span: the badge and the whole
	 * title are two flex children, so the number stays vertically centred on
	 * the title (even when it wraps) without the old vertical-align hack. The
	 * title text lives in ONE span, so the inline model count no longer splits
	 * into separate gapped flex items (the reason this was block layout before). */
	.ai-step h3 {
		align-items: center;
		display: flex;
		font-size: 1.25rem;
		font-weight: 700;
		gap: 10px;
		justify-content: center;
		margin: 0 auto 20px;
		max-width: 700px;
	}

	.step-title {
		text-align: center;
		text-wrap: balance;
	}

	.step-badge {
		align-items: center;
		background: rgba(236, 64, 122, 0.15);
		border: 1px solid rgba(236, 64, 122, 0.4);
		border-radius: 50%;
		color: #ffb3cf;
		display: inline-flex;
		flex-shrink: 0;
		font-size: 0.85rem;
		font-weight: 800;
		height: 30px;
		justify-content: center;
		width: 30px;
	}

	.step-lead {
		color: var(--ink-soft);
		font-size: 0.95rem;
		line-height: 1.65;
		margin: 0 auto 22px;
		max-width: min(700px, 55ch);
		text-align: center;
	}

	.step-foot {
		color: var(--ink-soft);
		font-size: 0.9rem;
		line-height: 1.6;
		margin: 18px auto 0;
		/* Also in ch: 640 px held 81 characters of English in a narrow font,
		   past the 80 of WCAG 1.4.8 (a ch, a digit, is wider than a letter). */
		max-width: min(640px, 60ch);
		text-align: center;
	}

	/* ─── Backends ──────────────────────────────────────────── */

	.backend-grid {
		display: grid;
		gap: 16px;
		grid-template-columns: repeat(2, 1fr);
		line-height: inherit;
		margin: 0 auto;
		max-width: 780px;
		text-align: inherit;
	}

	/* A one-cell grid stretches the card to the row height, as when the
	 * card itself was the grid item. */
	.backend-grid > li,
	.profile-grid > li {
		display: grid;
		line-height: inherit;
		text-align: inherit;
	}

	.backend-card {
		--accent: var(--family-ia);
	}

	.backend-card header {
		align-items: center;
		display: flex;
		gap: 12px;
		margin-bottom: 12px;
	}

	.backend-icon {
		font-size: 1.6rem;
	}

	.backend-card h4 {
		font-size: 1.05rem;
		margin: 0;
	}

	.backend-aud {
		color: var(--ink-faint);
		font-size: 0.78rem;
		margin: 1px 0 0;
	}

	.backend-port {
		background: rgba(255, 255, 255, 0.06);
		border: 1px solid var(--border);
		border-radius: 999px;
		color: var(--ink-faint);
		font-family: 'SF Mono', 'Cascadia Code', Menlo, Consolas, monospace;
		font-size: 0.7rem;
		margin-left: auto;
		padding: 3px 9px;
		white-space: nowrap;
	}

	/* ─── API providers ─────────────────────────────────────── */

	.api-band {
		margin-top: 22px;
		text-align: center;
	}

	.api-lead {
		color: var(--ink-soft);
		font-size: 0.92rem;
		margin: 0 auto 14px;
		max-width: 640px;
		text-align: center;
	}

	.api-chips {
		display: flex;
		flex-wrap: wrap;
		gap: 8px;
		justify-content: center;
		list-style: none;
	}

	.api-chip {
		background: var(--surface);
		border: 1px solid var(--border);
		border-radius: 999px;
		color: var(--ink-soft);
		cursor: default;
		font-size: 0.83rem;
		font-weight: 600;
		padding: 6px 14px;
		transition:
			border-color 0.25s var(--ease),
			color 0.25s var(--ease);
	}

	.api-chip:hover {
		border-color: rgba(236, 64, 122, 0.45);
		color: var(--ink);
	}

	.api-note {
		color: var(--ink-faint);
		font-size: 0.78rem;
		margin: 12px 0 0;
		text-align: center;
	}

	.browser-embed {
		margin-top: 22px;
	}

	/* ─── Model catalog ─────────────────────────────────────── */

	/* Flexbox, not a 3-col grid: the nowrap family line gives each cell a
	 * large min-content width, and 1fr grid tracks refuse to shrink below
	 * it — the third column ended up clipped in the margin. flex-basis +
	 * min-width:0 lets cells shrink and the ellipsis do its job. */
	.provider-grid {
		display: flex;
		flex-wrap: wrap;
		gap: 10px;
		line-height: inherit;
		list-style: none;
		text-align: inherit;
	}

	.provider {
		background: var(--surface);
		border: 1px solid var(--border);
		border-radius: var(--radius-sm);
		flex: 1 1 280px;
		line-height: inherit;
		max-width: 100%;
		min-width: 0;
		padding: 13px 15px;
		text-align: inherit;
		transition: border-color 0.25s var(--ease);
	}

	.provider:hover {
		border-color: var(--border-strong);
	}

	.provider-name {
		font-size: 0.92rem;
		font-weight: 700;
		line-height: inherit;
		margin: 0;
		max-width: none;
		text-align: inherit;
	}

	/* The families wrap instead of ending in an ellipsis: cut text is lost
	   to every reader, and at 200 % text most of the list was. */
	.provider-family {
		color: var(--ink-faint);
		font-size: 0.76rem;
		line-height: inherit;
		margin: 2px 0 0;
		max-width: none;
		overflow-wrap: anywhere;
		text-align: inherit;
	}

	.provider-meta {
		display: flex;
		gap: 10px;
		margin-top: 8px;
	}

	.provider-count {
		color: var(--accent-blue);
		font-size: 0.78rem;
		font-weight: 700;
	}

	.provider-range {
		color: var(--ink-faint);
		font-size: 0.78rem;
	}

	/* ─── Profiles ──────────────────────────────────────────── */

	.profile-grid {
		display: grid;
		gap: 12px;
		grid-template-columns: repeat(2, 1fr);
		line-height: inherit;
		text-align: inherit;
	}

	.profile-card {
		--accent: var(--family-ia);
	}

	.profile-head {
		align-items: center;
		display: flex;
		gap: 10px;
		margin-bottom: 8px;
	}

	.profile-label {
		font-family: 'SF Mono', 'Cascadia Code', Menlo, Consolas, monospace;
		font-size: 0.85rem;
		font-weight: 700;
	}

	.profile-batch {
		background: rgba(236, 64, 122, 0.15);
		border: 1px solid rgba(236, 64, 122, 0.4);
		border-radius: 999px;
		color: #ffb3cf;
		font-size: 0.66rem;
		font-weight: 700;
		letter-spacing: 0.06em;
		padding: 2px 8px;
		text-transform: uppercase;
	}

	@media (max-width: 880px) {
		.backend-grid,
		.profile-grid {
			grid-template-columns: 1fr;
		}

		.provider-grid {
			grid-template-columns: repeat(2, 1fr);
		}
	}

	@media (max-width: 520px) {
		.provider-grid {
			grid-template-columns: 1fr;
		}

		.tt-shortcut {
			display: none;
		}
	}
</style>
