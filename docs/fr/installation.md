# Installation
[English](../installation.md)

## 1. Publier le toolkit (une fois)

```bash
gh repo create christophe77/agentic-delivery-pipeline --public --source . --push
git tag v1 && git push origin v1
```

Le repo doit être **public** pour que des repos d'autres comptes (ex. l'organisation d'un client) appellent ses workflows réutilisables. Il ne contient aucun secret, c'est fait pour.

Versionnage : les projets pointent sur `@v1`. Pour une évolution compatible, déplace le tag `v1` ; pour une rupture, crée `v2`.

## 2. Installer le plugin Claude Code (une fois par machine)

```bash
claude plugin marketplace add christophe77/agentic-delivery-pipeline
claude plugin install agentic@agentic-delivery
```

Pendant le développement du toolkit, charge-le directement depuis le dossier local :

```bash
claude --plugin-dir C:/www/agentic-delivery-pipeline
```

Monday : le connecteur Monday de Claude (OAuth) suffit en local. Playwright MCP est fourni par le plugin.

## 3. Brancher un projet

`/agentic:pipeline-init <lien ou ID du board Monday>` se tape dans une session Claude Code (pas dans PowerShell), ouverte :
- **dans le repo du projet** (mode repo) : la skill génère `.agentic/pipeline.yml`, copie les workflows appelants dans `.github/workflows/` et complète `CLAUDE.md` ;
- **dans le dossier qui contient plusieurs repos** d'un même produit (mode workspace) : elle génère en plus `.agentic/workspace.yml` et un `CLAUDE.md` transverse à la racine, puis branche chaque repo. Voir [workspace.md](workspace.md).

Le board peut être donné par son lien (`https://<espace>.monday.com/boards/1234567890`) ou son ID (`1234567890`).

## 4. Secrets et variables GitHub (par repo ou au niveau de l'organisation)

Tu les saisis toi-même : la valeur est demandée au prompt et n'apparaît ni dans le repo ni dans l'historique du shell.

| Nom | Type | Utilisé par | Obligatoire |
|---|---|---|---|
| `ANTHROPIC_API_KEY` ou `CLAUDE_CODE_OAUTH_TOKEN` | secret | revue, QA | oui |
| `MONDAY_API_TOKEN` | secret | QA (mise à jour des tickets depuis la CI) | non |
| `QA_USER_EMAIL`, `QA_USER_PASSWORD` | secrets de chaque environnement (`dev`, `staging`, `production`), un compte de test par environnement | QA | si l'app a une connexion |
| `QA_ACCOUNTS` | secret de chaque environnement : comptes de test supplémentaires, un par rôle, en JSON (voir plus bas) | QA (scénarios de permissions) | non |
| `AWS_ROLE_ARN` | **variable** d'environnement (`dev`, `staging`, `production`) | déploiement | si cible AWS |
| `CONTEXT_REPOS_TOKEN` | secret | revue CI en mode workspace (clone des repos voisins privés) | si `context-repos` est utilisé |

`CONTEXT_REPOS_TOKEN` : token *fine-grained* limité aux repos voisins, permission **Contents : read-only** uniquement, avec une expiration.

```bash
gh secret set ANTHROPIC_API_KEY
gh secret set MONDAY_API_TOKEN
gh secret set QA_USER_EMAIL --env staging
gh secret set QA_USER_PASSWORD --env staging
# idem pour --env dev et --env production (compte de test dédié, en lecture seule, en production)
```

### Comptes de test par rôle

Avec un seul compte de test, chaque scénario qui vérifie une permission finit en BLOCKED : le compte n'a pas le rôle visé par le changement, ou le cas négatif (un utilisateur sans la permission) ne peut pas être joué. Donne à la QA un compte par rôle :

1. Décris les rôles dans `.agentic/pipeline.yml` (aucun secret ici) :

   ```yaml
   qa:
     default_account_role: Staff, rôle Finance, scope GLOBAL   # rôle de QA_USER_EMAIL
     accounts:
       org_admin: Admin de l'organisation "QA Org A" (scope ORGANIZATION, un site), pas staff
       viewer: Rôle en lecture seule, aucune permission d'écriture (ex. pas de loyalty.update)
   ```

2. Range leurs identifiants dans un secret JSON par environnement. Il peut contenir moins de comptes que `qa.accounts` (par exemple aucun en production) : la QA signale ceux qui manquent dans « To unblock ».

   ```bash
   gh secret set QA_ACCOUNTS --env dev
   # valeur : {"org_admin":{"email":"...","password":"..."},"viewer":{"email":"...","password":"..."}}
   ```

   Les noms utilisent lettres, chiffres et `_` (`user` est réservé au compte par défaut). En CI, `org_admin` devient les noms de secrets `QA_ORG_ADMIN_EMAIL` / `QA_ORG_ADMIN_PASSWORD`, saisis par Playwright MCP : Claude ne voit jamais les valeurs. En local, exporte les mêmes variables.

3. Passe le secret depuis les workflows appelants : `QA_ACCOUNTS: ${{ secrets.QA_ACCOUNTS }}` à côté de `QA_USER_PASSWORD` (dans les templates depuis la 0.3.14).

Dans les tickets, un scénario qui dépend d'un rôle nomme son compte (« En tant que `viewer` : le bouton Adjust est masqué »).

Pour une organisation, mieux vaut des secrets d'organisation limités aux repos concernés :
`gh secret set ANTHROPIC_API_KEY --org mon-org --repos "repo-a,repo-b"`.

## 5. Environnements GitHub

```bash
gh api -X PUT repos/<owner>/<repo>/environments/dev
gh api -X PUT repos/<owner>/<repo>/environments/staging
gh api -X PUT repos/<owner>/<repo>/environments/production
```

Puis dans Settings > Environments :
- `dev` : déployé depuis les PR, donc toutes branches ; son propre rôle AWS et ses propres données, jamais partagés avec staging ou la prod ;
- `staging` : **Deployment branches** limité à `staging` ;
- `production` : **Required reviewers** (toi) et **Deployment branches** limité à `main`. C'est la porte humaine avant la prod.

## 5 bis. Branches

```
feature/* ──PR──▶ staging ──PR de promotion──▶ main
           revue + QA dev    QA staging            approbation + QA prod
```

- Crée `staging` depuis `main` si elle n'existe pas, et mets-la en branche par défaut pour que les PR la ciblent.
- Protège `staging` et `main` : PR obligatoire, checks requis au vert (revue, CI, `qa-dev` sur `staging`).
- Merge les PR de promotion avec un merge commit (pas de squash) pour garder les deux branches alignées.
- Écris quelques scénarios en lecture seule dans `.agentic/qa/production/` (pages qui chargent, connexion, données clés visibles) : ce sont les seuls joués en prod.
- Pas d'environnement `dev` ? Supprime les jobs `ci`, `dev` et `qa-dev` de `agentic-review.yml`.
- `agentic-review.yml` tourne à chaque push sur la PR, et aussi quand sa branche de base change, par exemple quand GitHub recible une PR empilée après le merge de sa branche parente (événement `edited`). Modifier le titre ou la description ne lance pas de revue.
- Pour modifier `agentic-review.yml`, ouvre la PR vers la **branche par défaut**, puis merge la branche par défaut dans les autres branches longues le jour même. claude-code-action ne s'exécute que si le workflow appelant est identique sur la branche par défaut : tant qu'ils diffèrent, chaque PR reçoit un avertissement « Claude review skipped » et aucune revue (l'input `mismatch-fails: true` en fait un échec).

### Trois branches (develop / staging / main)

```
feature/* ──PR──▶ develop ──PR de promotion──▶ staging ──PR de promotion──▶ main
           revue     déploiement + QA dev    déploiement + QA staging   déploiement + QA prod
```

Dans `pipeline.yml` : `git.base_branch: develop`, `git.staging_branch: staging`, `git.production_branch: main`. Promotions : `/agentic:release prepare staging` puis `/agentic:release prepare production`. Dans `agentic-review.yml`, mets `branches: [develop]` et ne garde que le job `review`.

### Garder ton propre workflow de déploiement

Si le projet déploie déjà avec son propre workflow (par exemple « au merge d'une PR dans develop / staging / main »), garde-le et ne copie pas `agentic-deploy.yml`. Ajoute `templates/workflows/qa-after-deploy.yml` sous le nom `.github/workflows/agentic-qa.yml`. Il est déclenché par `workflow_run` à la fin de ton workflow de déploiement, retrouve la PR mergée et lance la QA dans le bon mode (dev, staging, prod en lecture seule). Mets dans `workflows:` le `name:` de ton workflow de déploiement, et associe les branches aux noms d'environnements GitHub (par exemple `development`).

Pourquoi un workflow séparé : claude-code-action ne s'exécute que si le workflow qui l'appelle est identique sur la branche par défaut. Un job QA placé dans le workflow de déploiement est sauté dès que quelqu'un modifie ce workflow sur `develop` (une nouvelle variable de build, par exemple). Un workflow `workflow_run` s'exécute toujours depuis la branche par défaut, donc il n'est pas concerné. Merge-le d'abord sur la branche par défaut. L'ancien snippet `agentic-qa-job.yml`, ajouté au workflow de déploiement, fonctionne toujours, mais avec cette contrainte.

### Captures et animations dans le rapport de QA

Sur dev et staging, le rapport peut afficher directement les pages testées (bureau, 375 px, et un GIF quand une transition ou un parcours en plusieurs étapes compte). Dans le job qui appelle `qa.yml` (déjà dans les templates depuis la 0.3.15) :

```yaml
permissions:
  contents: write              # au lieu de read
with:
  publish-screenshots: true
```

- GitHub n'a pas d'API pour joindre une image à un commentaire : un job séparé, `evidence`, pousse donc les captures citées dans le rapport sur la branche `agentic-qa-evidence` (input `evidence-branch`). Le job qui exécute Claude garde un token en lecture seule.
- La branche ne contient qu'un commit, réécrit à chaque run, et supprime les captures de plus de 30 jours (`evidence-retention-days`) : les images des rapports plus anciens ne s'affichent plus. Aucun ruleset ne doit y bloquer le push forcé, et un hébergeur qui build toutes les branches doit l'ignorer.
- Toute personne qui peut lire le repo voit les captures, donc tout le monde s'il est public. N'utilise que des données de test sur dev et staging. Les captures de production ne sont jamais poussées : elles restent dans l'artifact du run.
- Sans ces deux lignes, rien ne change : les captures sont seulement dans l'artifact du run.

### QA exploratoire (facultatif)

La QA d'une PR vérifie ce que quelqu'un a écrit. La passe exploratoire cherche le reste (noms refusés, bouton Retour cassé, texte de brouillon, erreurs console), en jugeant d'après les tickets, la doc et le code. Pour l'activer, copie `templates/workflows/qa-explore.yml` sous le nom `.github/workflows/agentic-qa-explore.yml`, **sur la branche par défaut**, puis règle l'horaire, l'environnement et la branche qui y est déployée.

- Elle tourne chaque semaine, ou avec le bouton « Run workflow », où tu peux indiquer une zone à regarder en premier. En local : `/agentic:qa explore dev`.
- Le rapport est un commentaire sur une seule issue, « Exploratory QA (dev) » : défauts (nouveaux, connus, corrigés), points à trancher, zones couvertes et scénarios à rendre permanents. Rien sur les PR, rien dans Monday : c'est toi qui décides de ce qui devient un ticket.
- Un défaut donne un avertissement, pas un job en échec. Le job n'échoue que si la passe n'a pas pu tourner (site indisponible, connexion refusée).
- Dev ou staging uniquement : elle remplit des formulaires et crée des données nommées `QA-EXPLORE...`, qui peuvent rester. Utilise un compte de test dédié, jamais celui d'une personne, et choisis un horaire où l'environnement est démarré.
- Chaque run consomme des tokens Claude, jusqu'à `max-turns` (150 dans le template, contre 120 pour la QA d'une PR).

## 6. AWS (OIDC, sans clé d'accès)

1. Crée la politique de déploiement à partir de `infra/aws/ecs-deploy-policy.json` (remplace REGION, ACCOUNT_ID, REPOSITORY, noms de rôles) :
   ```bash
   aws iam create-policy --policy-name gh-deploy-mon-repo --policy-document file://ecs-deploy-policy.json
   ```
2. Déploie le rôle, une pile par environnement (`CreateOidcProvider=true` seulement la première fois dans le compte) :
   ```bash
   aws cloudformation deploy --template-file infra/aws/github-oidc-role.yml --stack-name gh-oidc-mon-repo-staging --capabilities CAPABILITY_NAMED_IAM --parameter-overrides GitHubOwner=mon-org GitHubRepo=mon-repo Environment=staging CreateOidcProvider=true PolicyArns=arn:aws:iam::<compte>:policy/gh-deploy-mon-repo
   ```
3. Récupère l'ARN en sortie et pose la variable :
   ```bash
   gh variable set AWS_ROLE_ARN --env staging --body "arn:aws:iam::<compte>:role/gh-mon-repo-staging"
   ```

Idéalement, dev/staging et production sont dans des comptes AWS distincts. Le rôle `dev` peut être assumé par n'importe quelle PR du repo : limite-le aux ressources de dev.

## À valider lors du premier essai

Ces points dépendent de versions d'outils et n'ont pas encore tourné en conditions réelles :

- [ ] `claude-code-action@v1` : chargement du plugin via `--plugin-dir` ; la review est publiée par `scripts/post-review.mjs` (une review, commentaires inline).
- [ ] Résolution de `${MONDAY_API_TOKEN}` dans le fichier `--mcp-config` généré par `qa.yml`.
- [ ] Installation du navigateur pour `@playwright/mcp` en CI (version de Playwright alignée).
- [ ] `vars.AWS_ROLE_ARN` d'environnement lu depuis un workflow réutilisable d'un autre compte.
- [ ] Runner Windows : commandes `deploy.build` en bash (Git Bash) avec appel PowerShell.
- [ ] Garde-fou `scripts/guard.mjs` sous Windows (chemins avec antislashs).
