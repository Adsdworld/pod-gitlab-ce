# Upstreams GitHub dans GitLab CE

## But

Un projet GitLab a zéro, un ou plusieurs upstreams GitHub. Branches et tags sont identiques partout, force push et suppressions compris. La configuration est en base GitLab, la logique dans GitLab. Aucun service séparé, aucun fichier de liens. Un conflit ne bloque jamais la synchro.

## Principe

GitLab est le centre. Chaque synchro d'un projet suit trois temps :

1. récupérer chaque upstream dans `refs/upstreams/<id>/*` ;
2. comparer, référence par référence, avec le dernier commit synchronisé, et appliquer le résultat à GitLab ;
3. rendre chaque upstream identique à GitLab.

## Règles

| Depuis la dernière synchro | Résultat |
|---|---|
| un seul côté a changé (commit, force push, création, suppression) | recopié partout |
| plusieurs côtés ont la même nouvelle valeur | rien à résoudre |
| plusieurs valeurs, toutes en avance sur la dernière synchro, dont une contient les autres | celle-là |
| tout autre cas avec plusieurs valeurs | GitLab garde le nom ; chaque autre version devient `<branche>-conflict-N` |
| suppression d'un côté, modification de l'autre | la modification gagne |
| GitLab inchangé, deux upstreams différents | le premier upstream ajouté garde le nom |

`N` est le premier numéro libre sur tous les côtés. La règle « en avance sur la dernière synchro » corrige les deux bugs du relais actuel (recul annulé, retour en arrière réappliqué).

## Données

| Table | Colonnes principales |
|---|---|
| `project_upstreams` | projet, dépôt `compte/nom`, actif, dernière synchro, dernière erreur |
| `project_upstream_refs` | upstream, référence, dernier commit synchronisé |
| réglages de l'instance | App ID, clé privée et secret du webhook, chiffrés |

## Code

| Besoin | Brique existante |
|---|---|
| Récupérer | `Gitlab::GitalyClient::RepositoryService#fetch_remote` (refmap, en-tête d'autorisation) |
| Envoyer | `Gitlab::GitalyClient::RemoteService#update_remote_mirror` |
| Écrire dans GitLab | opérations de branche et de tag faites au nom d'un utilisateur, pour que les hooks et la CI se déclenchent |
| Départ GitLab | après `PostReceive`, un job Sidekiq par projet, avec verrou |
| Départ GitHub | une route `/-/github_app/webhook`, signature vérifiée |
| Webhook perdu | un job périodique chaque minute |
| Gestion | API `projects/:id/upstreams` et page Settings > Repository (HAML) |

## Étapes

| # | Contenu | Terminé quand |
|---|---|---|
| 0 | Essai dans `rails runner` sur la stack : récupérer, envoyer, force push, suppression, tags, déclenchement des hooks | chaque opération réussit sur `website-A`, ou la limite est connue |
| 1 | Migrations et service de synchro | les 9 scénarios actuels, plus les deux bugs et les branches `-conflict-N`, passent en tests |
| 2 | Déclencheurs : push GitLab, webhook GitHub, job périodique | délai mesuré dans les deux sens |
| 3 | API et page de réglages | un upstream s'ajoute et se retire sans toucher au serveur |
| 4 | Conflits visibles : état sur la page, merge request ouverte automatiquement | un conflit provoqué apparaît dans l'interface |
| 5 | Retrait du service `sync`, du hook et de la route `sync.`, URL de webhook changée dans l'App | `reset.sh` puis `seed.sh` repartent à neuf et synchronisent |

L'étape 0 vient en premier : si Gitaly ne suffit pas, le reste du plan change.

## Boucle de développement

Pour ne pas reconstruire les images à chaque essai, monter les fichiers modifiés dans `webservice` et `sidekiq` par un compose de développement, puis redémarrer ces deux services. Les images ne sont reconstruites qu'à la fin de chaque étape.

## Limites

- `update_remote_mirror` ne vérifie pas l'ancienne valeur avant d'écraser. Un push GitHub arrivé entre la récupération et l'envoi peut être écrasé. Le webhook donne son commit : le récupérer et le mettre en `-conflict-N`.
- Seuls branches et tags sont synchronisés : pas les issues, les merge requests ni les fichiers LFS.
- Un upstream ajouté avec des branches en plus les apporte à tous les côtés.
- Chaque montée de version de GitLab demandera de reporter ces changements.
- Un `reset.sh` efface les liens avec la base : `seed.sh` doit les recréer par l'API.

## Résultat de l'étape 0 (11/12/2026, GitLab 19.6 de la stack, `website-A`)

| Essai | Résultat |
|---|---|
| `fetch_remote` vers `refs/upstreams/1/*`, avec en-tête d'autorisation | réussi, 0,7 s |
| `update_remote_mirror` sur une branche : création, recul forcé, suppression | réussi, 2,5 à 2,8 s |
| Tags : création et suppression | réussi |
| Une branche présente seulement sur GitHub, non listée | conservée |
| Écritures dans GitLab par `add_branch`, `update_branch`, `rm_branch`, `add_tag`, `rm_tag` | les hooks se déclenchent (évènements de push enregistrés) |

À retenir pour l'étape 1 :

- Les tags sont envoyés quel que soit le filtre de branches : un tag présent seulement sur GitHub serait supprimé par un envoi. Toujours récupérer et fusionner avant d'envoyer.
- Ne jamais appeler `update_remote_mirror` avec une liste vide : elle viserait toutes les branches.
- Non essayé : branche protégée, gros dépôt, push concurrent.

## Résultat de l'étape 1 (11/12/2026)

Code : migration `20261211180000_create_project_upstreams`, modèles `ProjectUpstream`, `ProjectUpstreamRef`, `GithubSyncApp`, `Gitlab::Upstreams::Planner` et `GithubApp`, `Projects::Upstreams::SyncService`, fiches `db/docs`. Tests : `.00-pod/test/`.

| Test | Résultat |
|---|---|
| Règles de fusion, 16 cas (dont recul contre commit, retour en arrière après refus, côté vide) | passent |
| Essai réel sur `website-A` : première synchro, branche de GitLab, commit de GitHub, deux commits en même temps, suppression, tag | 14 contrôles passés ; synchro de 1,6 à 4,5 s |
| Conflit | GitLab garde `spike-a`, le commit GitHub est dans `spike-a-conflict-1`, même hash |
| Hooks | un évènement de push par écriture de la synchro |

Découverte : l'envoi miroir de Gitaly n'efface pas une branche non fusionnée dans la branche par défaut. Les suppressions passent donc par l'API GitHub.

Reste à faire pour l'étape 1 : `db/structure.sql` et `db/schema_migrations` (convention GitLab ; sans cela la migration s'exécute quand même après le chargement du schéma). Le code n'est pas commité et n'est copié que dans le conteneur `webservice` du serveur.

## Résultat de l'étape 2 (11/12/2026)

Code : `Projects::Upstreams::SyncWorker` (un job par projet, dédoublonné), `SyncAllWorker` (cron chaque minute), déclencheur dans `Git::ProcessRefChangesService`, route `POST /-/github_app/webhook` (`GithubAppWebhooksController`, signature HMAC), files ajoutées à `all_queues.yml` et `schedule.yml`.

| Mesure | Résultat |
|---|---|
| GitLab → GitHub, branche créée par l'API | vue sur GitHub 0,6 s après la fin de l'appel |
| GitHub → GitLab par webhook (signé, envoyé depuis le serveur) | 0,2 à 2,0 s, hors délai de livraison de GitHub |
| GitHub → GitLab sans webhook (rattrapage) | 48 s |
| Suppression d'une branche dans GitLab, vue sur GitHub | 4,8 s |
| Signature fausse, absente | 401 ; `ping` : 200 |

Le service `sync` provisoire est supprimé du serveur. Reste à faire à la main : coller le secret du webhook dans l'App GitHub (l'URL est déjà saisie, non enregistrée). Le code reste non commité et copié seulement dans `webservice` et `sidekiq`.

Webhook réel de GitHub (secret enregistré dans l'App, 11/12/2026) : branche créée sur GitHub vue dans GitLab après 4,0 s, supprimée après 1,9 s (livraison de GitHub comprise, pas de passage par le rattrapage).

## Résultat de l'étape 3 (11/12/2026)

Code : API `GET|POST /projects/:id/upstreams`, `DELETE /projects/:id/upstreams/:upstream_id`, `POST /projects/:id/upstreams/sync`, `GET|PUT /github_sync_app` (App en base), `GET /github_sync_app/repositories` ; page Settings > Repository > « GitHub upstreams » (`Projects::UpstreamsController`) ; l'ajout et la suppression sont réservés aux administrateurs de l'instance, car l'App donne accès à tous les dépôts où elle est installée.

| Essai de l'API | Résultat |
|---|---|
| App enregistrée, dépôts visibles | `{"configured":true,"app_id":6170388}`, `Adsdworld/website-A`, `Adsdworld/website-B` |
| Format invalide, doublon | 400 avec message |
| Ajout, suppression, nouvel ajout, synchro | 201, 204, 201, 202 ; synchronisé dans les 10 s |
| Page de réglages sans session | redirigée vers la connexion |

Page vérifiée dans le navigateur (session administrateur) : tableau des upstreams, dernière synchro, statut, boutons Supprimer, Synchroniser maintenant, liste déroulante des dépôts visibles par l'App. Le formulaire d'ajout de la page n'a pas été soumis (il aurait lié website-A à website-B) ; l'ajout est testé par l'API.

## Résultat de l'étape 4 (11/12/2026)

Décision : les conflits sont visibles dans les métadonnées de l'API des merge requests, pas dans l'interface. `MergeRequestBasic` expose `upstream_conflict_branches` (branches `<source|cible>-conflict-N` existantes) et `upstream_conflict_of` (branche dont la source est un conflit, ou `null`). Rien n'est stocké : calcul à chaque appel depuis les noms de branches (`Gitlab::Upstreams::Conflicts`). Vérifié avec une vraie MR `spike-m-conflict-1` vers `spike-m` : champs présents à la création, à la lecture et dans la liste.

## Résultat de l'étape 5 (11/12/2026)

Dépôt : relais Python supprimé (`.00-pod/sync/`), route Caddy `sync.` retirée de `docker-compose.yml`, nouveau seed (hors dépôt, voir `Documents\r430\seed.sh` et le serveur) : après un reset, il crée le jeton de seed, enregistre l'App GitHub par `PUT /github_sync_app` (ID dans `sync-config/app-id`, clé dans `sync-config/github-app.pem`, secret dans `sync-config/webhook.secret`), crée groupes et projets depuis `sync-config/links`, protège `main` en autorisant le force push, puis ajoute les upstreams par l'API. Plus de hook système ni de service à reconstruire.

Non fait, volontairement : le serveur n'a pas été touché (la session de stress y tourne) ; le marqueur `db/schema_migrations` et `structure.sql` ne sont pas ajoutés, car le snapshot de la branche `boot-time` est abandonné et un marqueur sans les tables dans `structure.sql` ferait croire la migration appliquée.
À faire sur le serveur après le rapport de stress : créer `sync-config/app-id`, copier `seed.sh`, retirer `sync/`, supprimer la modification locale de `src/docker-compose.yml`, pousser la branche avant un reset (l'image est construite depuis le dépôt), puis tester `reset.sh` + `seed.sh` de bout en bout.

## Test de bout en bout du reset (11/12/2026)

`reset.sh` (reconstruction complète) puis `seed.sh` sur la pile : le seed crée le jeton, enregistre l'App GitHub, crée les groupes et projets, protège `main` en autorisant le force push et ajoute les upstreams par l'API. Résultat : `main` identique des deux côtés (`c4bf38fb`), synchro GitHub vers GitLab 4,6 s (webhook réel), GitLab vers GitHub 1,6 s (création) et 2,6 s (suppression), branches de test supprimées des deux côtés.

À savoir :
- Les images GitLab viennent de ghcr.io, construites par le workflow `Images` à chaque push sur `custom/**` (environ 14 min). Un reset lancé avant la fin de cette construction tire l'ancienne image, sans la synchro (404 sur `/github_sync_app`).
- Au premier essai, le conteneur `migrations` a échoué une fois dans le seed GitLab (`Could not save CI JWT signing key`) ; relancé tel quel, il est passé. Non reproduit, cause inconnue.
- Décisions de l'utilisateur : les branches protégées restent de la responsabilité de chaque hébergeur ; la course entre refetch et push est acceptée ; un force push vers un ancêtre est perdu sans conflit.
