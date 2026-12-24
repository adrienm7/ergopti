<!-- packages/services/ai/README.fr.md -->

# @ergopti/ai

<!-- translates: 8f4bf2bcd171 -->

Fait tourner des modèles de langage locaux et distants pour la prédiction de texte. Le paquet réunit le
catalogue des modèles, les serveurs Ollama et MLX que l’application installe et le moteur de requêtes de
chaque pilote. Installé depuis npm, il donne le catalogue seul : les fournisseurs distants, les serveurs locaux et
les modèles ouverts, avec la mémoire que chacun demande.

## Rôle

<!-- translates: ca0f5324e323 -->

L’application prédit la fin d’un mot ou d’une phrase avec un modèle de langage. Celui-ci
peut tourner sur un serveur local qu’elle installe et gère elle-même : Ollama sur tous les systèmes, MLX sur
Apple Silicon. Il peut aussi venir d’un fournisseur distant, avec la clé de l’utilisateur. Ce paquet réunit ce
que les trois pilotes partagent pour cela : le catalogue, les valeurs par défaut, les règles et le moteur de
requêtes. S’y ajoutent le moteur et les adaptateurs propres à chacun. Les menus de l’IA, l’éditeur de prompts
et le navigateur de modèles sont des vues : ils restent dans l’application (plan de restructuration, section 9.2).

Les pilotes chargent encore ces fichiers depuis l’arborescence de l’application, dans le dossier `ai/` de la
partie partagée et de chaque pilote. Chacun de ces dossiers est un montage généré à partir de ce paquet
(`mounts` dans manifest/paths.json, plan de restructuration, section 9.12). Comme il est identique à l’octet
près, les noms des modules Lua, les inclusions AutoHotkey, les adaptateurs Python et les bundles n’ont pas
changé. Les modifications se font ici, jamais dans un montage, que `npm run gen` et le hook pre-commit
réécrivent.

## API publique

<!-- translates: 8abdf43846fb -->

Le point d’entrée public est `catalog/common/models.json`, le catalogue des modèles (nom, taille, mémoire
estimée, moteurs compatibles). Dans `src/common/engine/` se trouve le moteur Lua partagé (préparation des
requêtes, prédiction, règles, serveurs locaux, clients des API). Les utilitaires de l’Ollama géré par
l’application sont dans `src/common/adapters/python/`. La partie propre à chaque pilote se trouve dans
`src/<os>/engine/` et `src/<os>/adapters/`.

npm reçoit `src/common/index.js` (`listProviders`, `listLocalServers`, `listModels`) et les trois fichiers
qu’il lit.

## Données

<!-- translates: 65137e6e9883 -->

`catalog/common/` contient les fichiers JSON écrits à la main que lisent tous les pilotes :

- `defaults.json`, la source unique de toutes les valeurs réglables de l’IA ;
- `models.json`, `profiles.json`, `api_providers.json` et `backends.json` ;
- `inference.json`, les séquences d’arrêt ;
- les versions figées des environnements Ollama et MLX gérés par l’application.

S’y ajoutent un README et les validateurs Python de deux de ces fichiers. Le dossier `src/windows/data/`
contient la transcription de ces règles en AutoHotkey, montée à côté des JSON. Dans `_generated/macos/` se
trouvent les scripts écrits par le générateur de code pour l’environnement Python géré et les nouvelles
tentatives réseau.

## Tests

<!-- translates: eb975b487f22 -->

Les tests du module se lancent depuis la racine du dépôt :

```sh
npm run test:llm-model-single-source
```

Le reste est couvert par les contrôles qui garantissent la source unique du catalogue
(`test:llm-stop-sequences-single-source`, `test:llm-backend-brands-single-source`,
`test:ollama-port-single-source`) et par les tests d’IA de chaque pilote. Ces derniers se trouvent encore
dans le dossier `tests/` du pilote. Les cas que tous rejouent (requêtes, réponses, serveurs locaux,
températures, prompts) sont dans `tests/common/unit/`. Les contrôles Node n’ont besoin que de Node ; les tests d’un pilote
s’exécutent sur son propre système.

## Comment ajouter…

<!-- translates: eecd1ec7311a -->

- Un modèle : l’ajouter à `catalog/common/models.json` avec sa taille, sa mémoire estimée et ses moteurs,
  puis lancer `npm run gen`.
- Une valeur par défaut : la modifier dans `catalog/common/defaults.json`, sans jamais la redéclarer dans le
  code d’un pilote.
- Un fournisseur distant : l’ajouter à `catalog/common/api_providers.json`, puis lancer `npm run gen` et
  `npm run test:llm-provider-retirements`.
