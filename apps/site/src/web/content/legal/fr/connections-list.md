{app} n’a ni compte, ni télémétrie, ni envoi de rapports d’erreur : les statistiques et ces rapports restent dans des fichiers, sur l’ordinateur. Elle utilise le réseau dans les cas suivants.

## À l’initiative de l’application

| Adresse             | Quand                                                                                                                                                        | Ce qu’elle envoie                                                                                                   |
| ------------------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------ | ------------------------------------------------------------------------------------------------------------------- |
| `api.github.com`    | Recherche de mise à jour : au moins 30 secondes après le démarrage, puis une fois par jour. Le menu **Version / Mises à jour** change ce rythme ou la coupe. | Une demande de la liste publique des versions, avec un nom de programme fixe. Ni numéro de version, ni identifiant. |
| `www.ecb.europa.eu` | Taux de change du jour : une fois par jour, si vous avez activé leur mise à jour. Désactivée par défaut.                                                     | Une demande du fichier public des taux, avec un nom de programme fixe. Ni montant, ni devise, ni identifiant.       |
| `github.com`        | La même recherche, seulement quand `api.github.com` ne répond pas.                                                                                           | La même chose.                                                                                                      |

Toute requête HTTPS peut aussi amener le système à contacter l’adresse de configuration du proxy (PAC ou WPAD), s’il y en a un. Sur Windows, il peut aussi contacter l’autorité de certification du site, pour vérifier que son certificat n’a pas été révoqué.

## En utilisant une fonction

| Adresse                              | Quand                                                                                                                                                    | Systèmes                                      |
| ------------------------------------ | -------------------------------------------------------------------------------------------------------------------------------------------------------- | --------------------------------------------- |
| `api.github.com`, `github.com`       | Recherche d’une mise à jour, lecture des notes de version ou installation d’une mise à jour.                                                             | Tous                                          |
| `raw.githubusercontent.com`          | Ouverture du gestionnaire de dispositions, installation d’une disposition, chargement d’un texte d’exemple dans l’éditeur ou l’entraînement à la frappe. | Tous                                          |
| `raw.githubusercontent.com`          | Installation d’une mise à jour (liste signée des mises à jour).                                                                                          | macOS                                         |
| `api.github.com`                     | Ouverture de la fenêtre de diagnostic (essai de connexion).                                                                                              | Tous                                          |
| `github.com`                         | Installation du pilote de remappage des touches, d’Ollama ou du Python géré par l’application.                                                           | macOS ; Ollama : tous ; Python : macOS, Linux |
| `registry.ollama.ai`                 | Téléchargement d’un modèle Ollama.                                                                                                                       | Tous                                          |
| `pypi.org`, `files.pythonhosted.org` | Installation du moteur MLX ou des modules Python qui dupliquent une application, ou lancement de la vérification du réseau.                              | macOS                                         |
| `huggingface.co`                     | Téléchargement d’un modèle MLX, ou enregistrement d’un jeton Hugging Face (le jeton est envoyé, pour le vérifier).                                       | macOS                                         |

Ces sites confient leurs gros fichiers à leurs propres serveurs de stockage, dont le nom peut changer. C’est `release-assets.githubusercontent.com` pour GitHub, une adresse en `r2.cloudflarestorage.com` pour Ollama, et ceux de Hugging Face.

## Seulement après activation

**Les statistiques de frappe** (désactivées par défaut). Sur macOS et Linux, pendant l’enregistrement, l’application cherche à résoudre le nom `dns.msftncsi.com`, pour savoir si Internet est joignable. Seul le nom est demandé : rien n’est envoyé à cette adresse. Les statistiques elles-mêmes ne partent nulle part.

**Les GIF et mèmes du clavier de téléphone** (désactivés par défaut, Android). À l’ouverture de la recherche, les derniers mots écrits (quatre au plus) partent vers le site choisi, avec la clé de ce site. Ceux tapés dans la recherche y partent aussi. Ce site est `api.klipy.com`, `api.giphy.com` ou `api.imgflip.com`. Les images viennent ensuite des serveurs de stockage que ces sites indiquent. Rien n’est envoyé avant l’ouverture de la recherche.

**L’IA en ligne** (désactivée par défaut). Un modèle local tourne sur l’ordinateur. Quand un fournisseur en ligne est ajouté, {app} lui envoie sa clé, le nom du modèle et la demande. Selon la fonction, cette demande contient :

- pour les prédictions, le texte en cours de frappe, jusqu’à la longueur de contexte réglée ;
- pour les actions, le texte sélectionné ;
- pour l’assistant, le nom de l’application et le titre de la fenêtre ;
- pour la lecture de l’écran, une capture d’écran.

Les prédictions partent d’elles-mêmes après une pause dans la frappe. Seul le fournisseur choisi est contacté :

- À sa propre adresse :
  - `api.openai.com`
  - `api.anthropic.com`
  - `generativelanguage.googleapis.com`
  - `api.x.ai`
  - `api.mistral.ai`
  - `api.deepseek.com`
  - `api.cohere.ai`
  - `api.cerebras.ai`
  - `openrouter.ai`
  - `api.groq.com`
  - `api.together.xyz`
  - `api.fireworks.ai`
  - `api.perplexity.ai`
  - `api.moonshot.ai`
  - `dashscope-intl.aliyuncs.com`
  - `api.z.ai`
  - `api.minimax.io`
  - `api.siliconflow.com`
  - `api.deepinfra.com`
  - `api.sambanova.ai`
  - `router.huggingface.co`
  - `integrate.api.nvidia.com`
  - `api.tokenfactory.nebius.com`
  - `api.novita.ai`
  - `api.hyperbolic.ai`
  - `api.scaleway.ai`
  - `oai.endpoints.kepler.ai.cloud.ovh.net`
  - `api.upstage.ai`
  - `api.ai21.com`
  - `api.venice.ai`
  - `ai-gateway.vercel.sh`
  - `api.poe.com`
  - `api.featherless.ai`
  - `api.inceptionlabs.ai`
  - `llm.chutes.ai`
  - `router.requesty.ai`
  - `inference.baseten.co`
  - `api.reka.ai`
  - `api.stepfun.ai`
  - `ark.cn-beijing.volces.com`
  - `qianfan.baidubce.com`
  - `spark-api-open.xf-yun.com`
  - `api.baichuan-ai.com`
  - `api.cloudflare.com`
  - `app.backboard.io`
  - `api.typesafe.ai`
- Avec une adresse personnelle :
  - `{resource}.openai.azure.com`
  - `bedrock-runtime.{region}.amazonaws.com`
  - `{workspace}` (Databricks)
  - `{account}.snowflakecomputing.com`
  - `{region}.ml.cloud.ibm.com` (connexion par `iam.cloud.ibm.com`)
  - `aiplatform.googleapis.com` (connexion par `oauth2.googleapis.com`)
- Toute autre adresse saisie à la main.

## Pages ouvertes dans le navigateur

Une recherche sur le web, un lien configuré, la page d’une version, la page d’un modèle sur `ollama.com` ou `huggingface.co`, ou le signalement d’un bug s’ouvrent dans le navigateur. Une recherche contient le texte sélectionné. Le formulaire de bug est rempli avec la version, le système et un court diagnostic, et rien ne part avant l’envoi du formulaire.

## Seulement sur cet ordinateur

Les moteurs d’IA locaux sont joints à l’adresse `127.0.0.1`. Ces échanges ne quittent pas l’ordinateur.
