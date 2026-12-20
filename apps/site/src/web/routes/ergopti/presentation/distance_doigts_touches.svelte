<script>
	import Ergopti from '#lib/components/Ergopti.svelte';
	import ErgoptiPlus from '#lib/components/ErgoptiPlus.svelte';
	import SFB from '#lib/components/SFB.svelte';

	import SiteKeyboard from '#lib/keyboard/SiteKeyboard.svelte';
	import { resolve } from '$app/paths';
</script>

<section>
	<h2 class="first-h2">Distance des doigts aux touches</h2>
	<h3>Optimisation de la rangée du milieu</h3>

	<p>
		Lors de l’apprentissage de la dactylographie, il est enseigné que les doigts doivent reposer sur
		la rangée du milieu (<kbd>QSDF</kbd>
		et <kbd>JKLM</kbd> en AZERTY). En particulier, il y a souvent une petite bosse sur les touches
		de repos pour les index, qui sont donc <kbd>F</kbd> et <kbd>J</kbd> en AZERTY.
	</p>
	<p>
		➜ L’idée est de taper sur une touche, puis de tout de suite replacer le doigt sur la rangée du
		milieu. Cela permet de toujours être capable de bouger rapidement dans n’importe quelle
		direction, un peu comme un sportif se replace toujours au milieu du terrain au cours d’un match.
	</p>
	<p>
		Nos doigts sont la plupart du temps sur la rangée du milieu : autant y placer les lettres les
		plus fréquentes. Les doigts n’ont alors presque plus besoin de bouger. Ils pressent les lettres
		de la rangée de repos et ne vont sur les autres rangées que pour les lettres les moins
		fréquentes.
	</p>
	<div class="keyboard-drawing" data-color="azerty">
		<div class="keyboard-row center">
			<div class="keyboard-key" data-finger="auriculaire" data-hand="left" style="--size: 1;">
				<div>Q</div>
			</div>
			<div class="keyboard-key" data-finger="annulaire" data-hand="left" style="--size: 1;">
				<div>S</div>
			</div>
			<div class="keyboard-key" data-finger="majeur" data-hand="left" style="--size: 1;">
				<div>D</div>
			</div>
			<div class="keyboard-key" data-finger="index" data-hand="left" style="--size: 1;">
				<div>F</div>
			</div>

			<div style="display: inline-block; width: 50px;"></div>

			<div class="keyboard-key" data-finger="index" data-hand="right" style="--size: 1;">
				<div>J</div>
			</div>
			<div class="keyboard-key" data-finger="majeur" data-hand="right" style="--size: 1;">
				<div>K</div>
			</div>
			<div class="keyboard-key" data-finger="annulaire" data-hand="right" style="--size: 1;">
				<div>L</div>
			</div>
			<div class="keyboard-key" data-finger="auriculaire" data-hand="right" style="--size: 1;">
				<div>M</div>
			</div>
		</div>
		<p class="keyboard-legend">Rangée du milieu en AZERTY</p>
	</div>

	<p>
		Pourtant, le QWERTY (et donc l’AZERTY) ne fait pas mieux qu’une disposition aléatoire sur ce
		point. Son origine fait l’objet de multiples théories. L’une des plus connues avance qu’elle
		aurait été conçue pour réduire les risques d’enchevêtrement des marteaux sur les premières
		machines à écrire. Cependant, cette explication est remise en question par de nombreuses
		personnes. D’autres motivations, notamment d’ordre commercial, ont également pu influencer ce
		choix. À titre d’exemple, la rangée supérieure des touches aurait été organisée de façon à
		permettre d’écrire aisément le mot <samp class="kbd-output" lang="en">TYPEWRITER</samp> lors de démonstrations
		publiques, renforçant ainsi l’attrait des machines.
	</p>
	<p>
		Certaines des lettres les plus rares (en français et en anglais) occupent ces excellents
		emplacements, comme le <kbd>Q</kbd>, le <kbd>F</kbd>, le <kbd>J</kbd> et le <kbd>K</kbd>. Pire,
		presque toutes les lettres les plus utilisées sont sur la rangée du dessus (<kbd>AZERTYUIOP</kbd
		>). C’est le cas de toutes les voyelles (sauf du <kbd>A</kbd> en QWERTY) : elles sont peu nombreuses
		face aux consonnes, mais chaque mot en contient.
	</p>

	<figure class="home-row">
		<!-- Eight keys of an illustration: nothing worth downloading. -->
		<SiteKeyboard
			id="rangee_milieu"
			only={['KeyA', 'KeyS', 'KeyD', 'KeyF', 'KeyJ', 'KeyK', 'KeyL', 'Semicolon']}
			downloads={false}
		/>
		<figcaption class="keyboard-legend">Rangée du milieu en <Ergopti></Ergopti></figcaption>
	</figure>
	<p>
		En français et en anglais, le <kbd>E</kbd> est de très loin la lettre la plus fréquente.
		Viennent ensuite les voyelles <kbd>A</kbd>, <kbd>I</kbd>, <kbd>O</kbd> et <kbd>U</kbd>, ainsi
		que les consonnes <kbd>S</kbd>, <kbd>N</kbd>, <kbd>T</kbd> et <kbd>R</kbd>. <Ergopti /> place donc
		les lettres les plus utilisées sur la rangée du milieu. En résulte immédiatement un déplacement des
		doigts largement diminué et un meilleur confort.
	</p>

	<h3>Optimisation selon la force des doigts</h3>
	<p>
		Une fois que les lettres les plus fréquentes ont été placées sur la rangée du milieu, il reste
		encore beaucoup à faire. En effet, <strong>chaque doigt a une force différente</strong>. Ainsi,
		un pouce a plus de force qu’un index, qui a plus de force qu’un majeur. Le majeur a plus de
		force qu’un annulaire, qui a plus de force qu’un auriculaire. Il est facile de s’en rendre
		compte : presser fort de l’index sur une table, puis tenter de faire de même avec son
		auriculaire met en lumière cette différence.
	</p>
	<p>
		Par conséquent, les meilleurs emplacements sont ceux sur la rangée de repos, en partant de
		l’index pour aller vers l’annulaire. Puis, les meilleurs emplacements seront sur les touches
		au-dessus et en-dessous de la rangée de repos, en partant là encore de l’index pour aller vers
		l’annulaire.
	</p>
	<!-- <p style="text-align:center; color:red;">
			[METTRE ICI UN CLAVIER VIDE MONTRANT LES MEILLEURS EMPLACEMENTS EN COULEUR]
		</p> -->

	<p class="space-before-tiny">
		La rangée des chiffres est donc encore moins accessible, car il faut traverser deux rangées
		depuis la rangée de repos pour l’atteindre. Laisser le <kbd>É</kbd> sur cette ligne comme en
		AZERTY est donc une très mauvaise idée, car cette lettre est beaucoup utilisée en français. Il y
		est environ 2 fois plus fréquent que le <kbd>J</kbd>. Pourtant, en AZERTY, c’est le <kbd>J</kbd>
		qui occupe l’un des meilleurs emplacements du clavier : la touche de repos de l’index.
	</p>
	<p class="space-after-tiny">
		Enfin, contrairement à BÉPO ou Optimot, <Ergopti /> ne place pas de symboles de programmation ou
		de ponctuation sur la rangée des chiffres. Ces symboles sont ramenés au plus près des doigts grâce
		à l’utilisation de la couche <kbd>AltGr</kbd>.
	</p>

	<SiteKeyboard id="frequences" />

	<p class="space-before-tiny">
		Comme le montre le clavier ci-dessus, les lettres les plus fréquentes sont bien sur la rangée du
		milieu en <Ergopti />. Effectivement, la lettre la plus fréquente, le <kbd>E</kbd>, est en
		rouge. Viennent ensuite en orange les voyelles et consonnes les plus fréquentes. Enfin, les
		lettres en vert, voire bleu, sont les moins fréquentes de toutes.
	</p>
	<p>
		Attention toutefois, car ces fréquences vont varier selon le texte analysé et la langue de
		celui-ci. Vous trouverez plus de détails sur la page <a
			href={resolve('/ergopti/benchmarks')}
			class="link">Benchmarks</a
		>.
	</p>
</section>

<style>
	/* The AZERTY home row is drawn by hand: no AZERTY .keylayout ships with the
	   site. It keeps the first site's look, one blue hue for every key as the
	   Ergopti row beside it is one pink hue (stores_infos.js rangee_milieu);
	   the accessibility menu's high contrast gives it opaque dark keys. */
	.keyboard-drawing,
	.home-row {
		margin: 0 auto;
		max-width: 100%;
		width: max-content;
	}

	.keyboard-drawing {
		--home-key: 52px;
		background-color: rgba(60, 60, 60, 0.15);
		border: 1px solid hsla(225, 100%, 8%, 0.8);
		border-radius: 16px;
		box-shadow: rgba(255, 255, 255, 0.8) 0 1px 4px;
		display: block;
		padding: 16px;
	}

	.keyboard-row {
		display: flex;
		gap: calc(var(--home-key) * 0.1);
		justify-content: center;
	}

	.keyboard-key {
		align-items: center;
		background-color: hsla(200, 100%, 70%, 35%);
		border: 1px solid hsla(200, 100%, 70%, 30%);
		border-radius: 4px;
		box-shadow:
			rgba(0, 0, 0, 0.3) 5px 3px 5px,
			0 3px 0 hsla(200, 100%, 50%, 70%);
		color: #ffffff;
		display: flex;
		font-family: 'Noto Sans', sans-serif;
		font-size: calc(var(--home-key) * 0.4);
		font-weight: 300;
		height: calc(var(--home-key) * 0.9);
		justify-content: center;
		text-shadow:
			rgb(0, 0, 0) 0 0 1px,
			rgb(0, 0, 0) 0 0 6px,
			rgba(0, 0, 0, 0.5) 0 0 12px;
		width: calc(var(--home-key) * 0.9);
	}

	.keyboard-drawing .keyboard-legend {
		color: hsl(200, 100%, 80%);
	}

	:global(:root[data-a11y-contrast='high']) .keyboard-key {
		background-color: #1c1c22;
		border-color: #9a9aa6;
		box-shadow: none;
		color: #f4f4f6;
		font-weight: 400;
		text-shadow: none;
	}

	:global(:root[data-a11y-contrast='high']) .keyboard-drawing .keyboard-legend {
		color: inherit;
	}

	.keyboard-legend {
		margin: 7px 0 0;
		text-align: center;
	}

	.home-row .keyboard-legend {
		color: hsl(300, 100%, 85%);
	}

	:global(:root[data-a11y-contrast='high']) .home-row .keyboard-legend {
		color: inherit;
	}
</style>
