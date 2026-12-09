# Excellent HR

Plateforme de recrutement et de gestion RH à trois espaces : **diplômés & étudiants**, **écoles & universités**, **entreprises** (recrutement + gestion du personnel).
Version connectée : vrais comptes, données partagées entre tous les utilisateurs, stockées dans une base Supabase.

Porteur du projet : Kouadio N'goran Henri-Joel.

## Ce que fait l'application

| Compte | Ce qu'on peut faire |
|---|---|
| **Diplômé(e) / étudiant(e)** | Profil, déclaration de diplôme (vérifié ensuite par l'école → badge « Diplôme vérifié »), offres avec compatibilité estimée et filtres, candidature, entretien IA (consentement, 5 questions + relances, reprise possible), suivi des statuts |
| **Entreprise** | Création de l'entreprise (ou entrée avec le code d'un collègue), offres (publier, modifier, fermer), présélection classée par score avec grille de poids réglable, short-list validée par un humain, lecture des réponses, « Retenir et passer en RH » |
| **Entreprise — RH** | Effectif, alertes de fin de contrat (moins de 45 jours), fiches salariés avec code de liaison, validation des congés (le solde est décompté), attestation de travail imprimable |
| **École** | Création de l'école, validation des diplômes déclarés (un par un ou tous), taux d'insertion par filière |
| **Salarié(e)** (tout compte relié à une fiche) | Demande de congé avec calcul des jours ouvrés (week-ends et jours fériés fixes de Côte d'Ivoire exclus), suivi des demandes |

| **Tous les comptes** | Cloche de notifications (nouvelle candidature, présélection, recrutement, diplôme vérifié, congé décidé, message, rendez-vous, document), messagerie recruteur ↔ candidat, export de toutes ses données, application installable sur téléphone |
| **Entreprise — en plus** | Rendez-vous d'entretien (jusqu'à 5 créneaux proposés, le candidat choisit, ajout à l'agenda), CVthèque (recherche dans tous les CV reçus), exports Excel (candidatures, personnel, congés), modèles de contrat de travail / convention de stage / certificat de travail, dépôt de documents dans le dossier du salarié (bulletins de paie, contrat signé…) |
| **Administrateur** | Statistiques de la plateforme, liste des comptes et organisations, blocage d'un compte ou suspension d'une organisation en cas d'abus |

Le parcours est relié de bout en bout : un candidat retenu devient salarié de l'entreprise et voit apparaître « Mes congés » dans son compte.

**Sécurité :** chaque entreprise ne voit que ses offres, ses candidats et son personnel ; une école ne voit que les diplômes déclarés chez elle ; un candidat ne peut pas modifier son score ni son statut. Ces règles sont appliquées par la base de données elle-même (Row Level Security), pas seulement par l'écran.

**Analyse des CV et short-list automatique :** chaque offre a ses critères (compétences recherchées, expérience minimale, niveau de diplôme, langues, taille de la short-list, score minimal). Dès qu'un CV arrive — candidature d'un inscrit, ou CV reçu par e-mail que le recruteur dépose (PDF, Word, texte) — la base de données le compare à la fiche de poste : score sur 100 (compétences 45 %, expérience 25 %, diplôme 20 %, langues 10 %), compétences trouvées et manquantes, années d'expérience, niveau reconnu, points forts et points à vérifier. Le candidat est aussitôt classé et la short-list de l'offre se recalcule ; l'écran du recruteur se met à jour tout seul. Quand l'entretien IA est passé, le score global devient 60 % CV + 40 % entretien. Le recruteur peut ajouter ou retirer un candidat à la main, puis valide la short-list. C'est une comparaison transparente (mots, années, niveaux), pas une IA : la décision reste humaine.

**Score IA :** par défaut le score est **simulé** (estimation simple selon la longueur et la précision des réponses). La fonction `noter-entretien` (étape 4 ci-dessous) le remplace par une vraie évaluation par IA, qui ne lit que le contenu des réponses. La décision revient toujours à un recruteur.

## Installation (une seule fois, environ 15 minutes)

### 1. Créer la base de données
1. Sur [supabase.com](https://supabase.com), créez un **nouveau projet** (gratuit) nommé `excellent-hr`. Région conseillée : Europe (Paris ou Francfort).
2. Menu **SQL Editor → New query** : copiez tout le contenu de `supabase/schema.sql`, puis cliquez sur **Run**. Le message doit être « Success ».
3. Base déjà installée avant décembre 2026 : lancez aussi, une seule fois et dans cet ordre, `supabase/mise-a-jour-analyse-cv.sql` (analyse des CV et short-list automatique) puis `supabase/mise-a-jour-app-complete.sql` (notifications, messages, rendez-vous, documents, administration). Une base installée avec le `schema.sql` actuel n'a besoin d'aucun des deux.
4. **Devenir administrateur** (une seule fois, après avoir créé votre propre compte dans l'application) : dans SQL Editor, lancez
   ```sql
   insert into public.admins (user_id) select id from auth.users where email = 'votre@adresse.ci';
   ```
   Le menu **Administration** apparaît à votre prochaine connexion.

### 2. Régler la connexion
1. **Authentication → Sign In / Providers → Email** : laissez « Email » activé. Pour vos premiers essais, vous pouvez désactiver « Confirm email » ; réactivez-le avant l'ouverture au public.
2. **Authentication → URL Configuration** : *Site URL* = `https://ngoranjoel-cyber.github.io/excellent-hr/` (l'adresse finale de l'application).

### 3. Relier l'application
1. **Project Settings → API Keys** : copiez l'adresse du projet (`https://xxxx.supabase.co`) et la clé **publishable** (`sb_publishable_…`).
2. Ouvrez `config.js` et collez-les :
   ```js
   window.EHR_CONFIG = { url: "https://xxxx.supabase.co", cle: "sb_publishable_xxxx" };
   ```
   La clé publishable est faite pour être publique. **Ne mettez jamais** la clé secrète (`sb_secret_…`) ni le mot de passe de la base dans ce fichier.

### 4. (Facultatif) Noter les entretiens avec une vraie IA
Sans cette étape, l'application utilise le score simulé. Pour la vraie IA :
1. Créez une clé API chez Anthropic (console.anthropic.com) ou OpenAI. Elle est payante à l'usage (quelques francs CFA par entretien).
2. Supabase → **Edge Functions** → **Deploy a new function** → **Via Editor** : nommez-la `noter-entretien`, collez le contenu de `supabase/functions/noter-entretien/index.ts`, puis **Deploy**.
3. **Edge Functions → Secrets** : ajoutez `ANTHROPIC_API_KEY` (ou `OPENAI_API_KEY`) avec votre clé. Facultatif : `IA_MODELE` pour choisir le modèle.
4. Dans `config.js`, mettez `ia: true`.
La clé reste sur le serveur Supabase : elle n'est jamais visible dans l'application. Le nom du candidat n'est pas envoyé à l'IA.

### 5. Avant l'ouverture au public
- Renseignez `contact` dans `config.js` (adresse affichée dans les pages légales).
- Faites relire les pages « Conditions d'utilisation » et « Confidentialité » (fichier `plus.js`) et les modèles de contrat.
- La loi ivoirienne n° 2013-450 du 19 juin 2013 impose de **déclarer le traitement de données personnelles à l'ARTCI** avant de l'exploiter.
- Réactivez « Confirm email » dans Supabase (Authentication).

### 6. Mettre en ligne (GitHub Pages)
1. Sur GitHub : **Settings → Pages** → Source : **Deploy from a branch**, branche `main`, dossier `/ (root)`.
2. L'application est disponible à `https://ngoranjoel-cyber.github.io/excellent-hr/`.

## Premiers pas
1. Créez un compte **École** puis l'école (ex. INP-HB).
2. Créez un compte **Entreprise** puis l'entreprise ; publiez une offre. Vos collègues RH rejoignent l'entreprise avec le **code** affiché dans votre Profil.
3. Créez un compte **Diplômé(e)** : déclarez un diplôme, postulez, passez l'entretien.
4. Pour un salarié déjà en poste : ajoutez-le dans **Personnel**, remettez-lui son code ; il crée un compte et saisit ce code dans son Profil.

## Structure

```
excellent-hr/
├── index.html          # page de l'application
├── style.css           # présentation (couleurs Excellent HR)
├── app.js              # écrans et logique
├── plus.js / plus.css  # notifications, messages, rendez-vous, documents, CVthèque, exports, pages légales, admin
├── manifest.webmanifest, sw.js  # application installable et ouverture hors connexion
├── sb.js               # connexion à Supabase (comptes, tables, fonctions), sans bibliothèque
├── config.js           # adresse + clé publique de VOTRE projet Supabase
├── assets/             # logo et icône
├── supabase/
│   ├── schema.sql      # tables, règles d'accès, fonctions (entretien, short-list, embauche, congés…)
│   └── tests/          # essai SQL complet des règles d'accès
└── tests/              # essai complet dans un navigateur (faux serveur Supabase + vraie base PostgreSQL)
```

## Essais
- Règles d'accès : `psql -d <base> -f supabase/tests/supabase_simule.sql -f supabase/schema.sql -f supabase/tests/scenario.sql` → « TOUT EST OK ».
- Analyse des CV et short-list : `psql -d <base> -f supabase/tests/supabase_simule.sql -f supabase/schema.sql -f supabase/tests/analyse.sql` → « ANALYSE : TOUT EST OK ».
- Notifications, messages, rendez-vous, documents, export des données, administration : `psql -d <base> -f supabase/tests/supabase_simule.sql -f supabase/schema.sql -f supabase/tests/complet.sql` → « COMPLET : TOUT EST OK ».
- Parcours dans le navigateur (école, entreprise, candidat, concurrent ; de l'inscription au congé validé) : `sh tests/lancer.sh` (PostgreSQL + Playwright requis) → « TOUT EST OK ».
