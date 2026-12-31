# Resume: phone_widgets_android

1. Pushed: 36 widgets, « My widget » on Android, its shared description, the test that shows every widget on a real home screen.
2. Ask the orchestrator for `android-emulator.yml` on this branch; its pictures are in `out/widgets/` of each artifact.
3. Look at them (light, dark, small, large, locked), repair what looks wrong, name the 3 or 4 best for the maintainer.
4. iOS (`phone_widgets_ios`) joins this branch for « My widget »; it owns `page.intro` and `page.private_ios`.
5. The guide of `home-screen-widgets` is below, never validated: add it to `user_guides.json` of touch-keyboard once `feature_guides` is joined.
6. With it, in `user-features.json`, `covers`: `"widgets": ["touch-keyboard/*"]`, `"panels": ["widgets"]`; then `npm run test:user-guides`.
7. On a real phone: picker and previews (Android 15), pinning, a locked screen, the change of day, dictation to the note, a real photo.
8. Never run here: the Rust core (no cargo) and Swift.
9. Delete this file at the end, then run `npm run record:check-scans`.

```json
{
	"home-screen-widgets": {
		"steps": {
			"android": [
				{
					"en": "From the app: open its settings, then {panel:widgets}. Each one is drawn there as it will look.",
					"fr": "Depuis l’application : ouvrir ses réglages, puis {panel:widgets}. Chacun y est dessiné tel qu’il sera."
				},
				{
					"en": "Under the chosen widget, set its period, its goal or its colors.",
					"fr": "Sous le widget choisi, régler sa période, son objectif ou ses couleurs."
				},
				{
					"en": "Touch its last button, then accept what the phone asks: the widget goes to the home screen.",
					"fr": "Toucher son dernier bouton, puis accepter ce que demande le téléphone : le widget rejoint l’écran d’accueil."
				},
				{
					"en": "From the home screen: hold a finger on an empty place, then open the list of widgets.",
					"fr": "Depuis l’écran d’accueil : rester appuyé sur une place vide, puis ouvrir la liste des widgets."
				},
				{
					"en": "Find the keyboard in that list, then drag the chosen widget to its place.",
					"fr": "Trouver le clavier dans cette liste, puis glisser le widget choisi à sa place."
				},
				{
					"en": "To change its size, hold the widget, let go, then pull its edges. A larger one says more.",
					"fr": "Pour changer sa taille, rester appuyé sur le widget, relâcher, puis tirer ses bords. Un plus grand en dit plus."
				},
				{
					"en": "To change its settings, go back to {panel:widgets} in the app. Those of the same kind already placed follow.",
					"fr": "Pour changer ses réglages, revenir à {panel:widgets} dans l’application. Ceux du même genre déjà posés suivent."
				},
				{
					"en": "To put one together, touch {text:phone_widgets.composed.new} on that page, then {text:phone_widgets.composed.add_part} for each number, text, picture or button.",
					"fr": "Pour en composer un, toucher {text:phone_widgets.composed.new} sur cette page, puis {text:phone_widgets.composed.add_part} pour chaque nombre, texte, image ou bouton."
				},
				{
					"en": "To take it away, hold the widget, then drag it to the place that removes it.",
					"fr": "Pour l’enlever, rester appuyé sur le widget, puis le glisser vers l’endroit qui le retire."
				}
			]
		},
		"tips": [
			{
				"en": "The widgets with numbers need {phone:stats}. When it is off, they say so, and a touch opens the setting.",
				"fr": "Les widgets avec des nombres ont besoin de {phone:stats}. Quand c’est coupé, ils le disent, et un appui ouvre le réglage."
			},
			{
				"en": "The transparency always stops where the text would become hard to read.",
				"fr": "La transparence s’arrête toujours là où le texte deviendrait difficile à lire."
			},
			{
				"en": "What a composed widget holds of its own, its title, text and picture, is hidden while the phone is locked.",
				"fr": "Ce qu’un widget composé contient de personnel, titre, texte et image, est caché tant que le téléphone est verrouillé."
			}
		],
		"limits": {
			"android": [
				{
					"en": "The numbers change when the keyboard closes and at midnight, not at each key.",
					"fr": "Les nombres changent quand le clavier se ferme et à minuit, pas à chaque touche."
				},
				{
					"en": "The keys, the languages and the applications are only counted from the day their widget is added.",
					"fr": "Les touches, les langues et les applications ne sont comptées qu’à partir du jour où leur widget est ajouté."
				},
				{
					"en": "Some home screens do not let an app add a widget: the button is then missing, and the list of the home screen does it.",
					"fr": "Certains écrans d’accueil ne laissent pas une application ajouter un widget : le bouton manque alors, et la liste de l’écran d’accueil le remplace."
				}
			]
		},
		"related": ["desktop-widgets"]
	}
}
```
