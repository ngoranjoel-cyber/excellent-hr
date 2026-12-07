-- Analyse des CV face à la fiche de poste et short-list automatique.
-- Lancer après supabase_simule.sql et schema.sql : psql -d <base> -f tests/analyse.sql → « ANALYSE : TOUT EST OK »
\set ON_ERROR_STOP 1
\pset format unaligned
\pset tuples_only on
insert into auth.users (id,email,raw_user_meta_data) values
 ('00000000-0000-0000-0000-0000000001a1','rh@petro.ci','{"type":"entreprise","nom":"Diallo","prenoms":"Awa"}'),
 ('00000000-0000-0000-0000-0000000001d1','rh@rival.ci','{"type":"entreprise","nom":"Rival","prenoms":"Paul"}'),
 ('00000000-0000-0000-0000-0000000001c1','c1@mail.ci','{"type":"candidat","nom":"Bamba","prenoms":"Ali"}'),
 ('00000000-0000-0000-0000-0000000001c2','c2@mail.ci','{"type":"candidat","nom":"Kouamé","prenoms":"Esther"}'),
 ('00000000-0000-0000-0000-0000000001c3','c3@mail.ci','{"type":"candidat","nom":"Touré","prenoms":"Moussa"}'),
 ('00000000-0000-0000-0000-0000000001c4','c4@mail.ci','{"type":"candidat","nom":"Yao","prenoms":"Grâce"}');
create temp table t(k text primary key, v text);
grant all on t to authenticated;
create or replace function pg_temp.en(u text) returns void language sql as $$ select set_config('request.jwt.claim.sub', u, false) $$;
create or replace function pg_temp.verif(ok boolean, msg text) returns text language plpgsql as $$ begin if not coalesce(ok, false) then raise exception 'ÉCHEC %', msg; end if; return 'ok  ' || msg; end $$;
set role authenticated;

-- Le recruteur publie une fiche de poste avec ses critères (short-list de 2, score minimal 50)
select pg_temp.en('00000000-0000-0000-0000-0000000001a1');
insert into t select 'org', (creer_organisation('Petro Services','Abidjan','Énergie'))->>'id';
insert into offres (org_id, titre, ville, type, description, competences, experience_min, niveau, langues, sl_taille, sl_seuil)
select v::uuid, 'Superviseur HSE', 'Abidjan', 'Emploi', 'Animer la sécurité sur les chantiers, analyses de risques, audits ISO 45001.',
  array['Analyse des risques','ISO 45001','Audit HSE','Permis de travail','Excel'], 3, 'Bac+5', array['Anglais'], 2, 50 from t where k='org';
insert into t select 'offre', id::text from offres;

-- 1er CV : profil moyen (2 ans, Bac+3, 2 compétences sur 5)
select pg_temp.en('00000000-0000-0000-0000-0000000001c1');
insert into t select 'c1', (postuler((select v::uuid from t where k='offre'), '{"titre":"Technicien HSE","cursus":[{"diplome":"Licence professionnelle QHSE"}],"experiences":[{"poste":"Technicien HSE","debut":"Janv. 2023","fin":"Déc. 2024","missions":"Analyse des risques sur chantier\nSuivi des permis de travail"}],"competences":["Secourisme"],"langues":[{"langue":"Français"}]}'::jsonb))->>'id';
select pg_temp.verif((select score_cv from candidatures where id=(select v::uuid from t where k='c1')) between 30 and 75, 'CV 1 analysé dès son arrivée');
select pg_temp.verif((select (analyse_cv->'experience'->>'annees')::numeric from candidatures where id=(select v::uuid from t where k='c1')) = 2, 'CV 1 : 2 ans d''expérience calculés (janv. 2023 → déc. 2024)');
select pg_temp.verif((select analyse_cv->'niveau'->>'detecte' from candidatures where id=(select v::uuid from t where k='c1')) = 'Bac+3', 'CV 1 : niveau Bac+3 reconnu (licence)');

-- 2e CV : excellent (5 ans, ingénieur, toutes les compétences, anglais)
select pg_temp.en('00000000-0000-0000-0000-0000000001c2');
insert into t select 'c2', (postuler((select v::uuid from t where k='offre'), '{"titre":"Ingénieure HSE","cursus":[{"diplome":"Diplôme d''Ingénieur Génie industriel"}],"experiences":[{"poste":"Responsable HSE","debut":"2020","fin":"Présent","missions":"Analyses des risques, audits HSE internes, certification ISO 45001\nGestion des permis de travail"}],"competences":["Excel avancé","Leadership"],"langues":[{"langue":"Anglais","niveau":"Courant"}]}'::jsonb))->>'id';
select pg_temp.verif((select score_cv from candidatures where id=(select v::uuid from t where k='c2')) >= 90, 'CV 2 : très bon score (toutes les compétences, Bac+5, anglais)');
select pg_temp.verif((select rang from candidatures where id=(select v::uuid from t where k='c2')) = 1, 'CV 2 passe 1er dès son arrivée');

-- 3e candidature : sans CV
select pg_temp.en('00000000-0000-0000-0000-0000000001c3');
insert into t select 'c3', (postuler((select v::uuid from t where k='offre')))->>'id';
select pg_temp.verif((select score_cv from candidatures where id=(select v::uuid from t where k='c3')) = 0, 'candidature sans CV : score 0, signalée');

-- Le recruteur voit la short-list : 2 places, score ≥ 50
select pg_temp.en('00000000-0000-0000-0000-0000000001a1');
select pg_temp.verif((select shortlist from candidatures where id=(select v::uuid from t where k='c2')), 'short-list : CV 2 dedans');
select pg_temp.verif(not (select shortlist from candidatures where id=(select v::uuid from t where k='c3')), 'short-list : candidature sans CV dehors');
insert into t select 'sl_c1', (select shortlist::text from candidatures where id=(select v::uuid from t where k='c1'));

-- 4e CV arrive, meilleur que le 1er : la short-list s'actualise toute seule
select pg_temp.en('00000000-0000-0000-0000-0000000001c4');
insert into t select 'c4', (postuler((select v::uuid from t where k='offre'), '{"titre":"Ingénieure QHSE","cursus":[{"diplome":"Master Environnement et sécurité"}],"experiences":[{"poste":"Ingénieure QHSE","debut":"03/2021","fin":"aujourd''hui","missions":"Audit HSE, analyse des risques, ISO 45001, permis de travail"}],"competences":["Excel"],"langues":[{"langue":"English"}]}'::jsonb))->>'id';
select pg_temp.en('00000000-0000-0000-0000-0000000001a1');
select pg_temp.verif((select shortlist from candidatures where id=(select v::uuid from t where k='c4')), 'nouveau CV meilleur : entre dans la short-list');
select pg_temp.verif(not (select shortlist from candidatures where id=(select v::uuid from t where k='c1')), 'le moins bon sort de la short-list (2 places)');
select pg_temp.verif((select count(*) from candidatures where shortlist) = 2, 'la short-list garde sa taille (2)');

-- Le recruteur force le CV 1 dedans, puis revient à l'automatique
select basculer_shortlist((select v::uuid from t where k='c1'));
select pg_temp.verif((select shortlist and sl_force from candidatures where id=(select v::uuid from t where k='c1')), 'forcer un candidat dans la short-list');
select shortlist_auto((select v::uuid from t where k='c1'));
select pg_temp.verif(not (select shortlist from candidatures where id=(select v::uuid from t where k='c1')), 'retour au choix automatique');

-- CV reçu par e-mail, ajouté par le recruteur
insert into t select 'ext', (ajouter_cv_externe((select v::uuid from t where k='offre'), 'N''Guessan Paul', 'paul@mail.ci', '07 00 00 00 00', '{"titre":"Responsable HSE","cursus":[{"diplome":"Master QHSE"}],"experiences":[{"poste":"Responsable HSE","debut":"2015","fin":"2024","missions":"Analyse des risques, audit HSE, ISO 45001, permis de travail, reporting Excel"}],"langues":[{"langue":"Anglais"}]}'::jsonb, 'cv-paul.pdf'))->>'id';
select pg_temp.verif((select score_cv from candidatures where id=(select v::uuid from t where k='ext')) >= 90 and (select analyse_cv->>'source' from candidatures where id=(select v::uuid from t where k='ext')) like 'CV reçu hors application%', 'CV externe analysé et classé');
select pg_temp.verif((select count(*) from candidatures where shortlist) = 2, 'short-list toujours de 2 après le CV externe');

-- Les critères changent (1 an suffit, short-list de 4) : tout est réanalysé
update offres set experience_min = 1, sl_taille = 4 where id = (select v::uuid from t where k='offre');
select pg_temp.verif((select (analyse_cv->'experience'->>'score')::int from candidatures where id=(select v::uuid from t where k='c1')) = 100, 'critères modifiés : CV réanalysés');
select pg_temp.verif((select count(*) from candidatures where shortlist) = 4, 'critères modifiés : short-list élargie à 4');

-- Sécurité
select pg_temp.en('00000000-0000-0000-0000-0000000001d1');
do $$ begin perform ajouter_cv_externe((select v::uuid from t where k='offre'), 'Intrus', '', '', '{"titre":"x"}'::jsonb); raise exception 'ÉCHEC un rival a ajouté un CV'; exception when sqlstate 'P0001' then null; end $$;
select pg_temp.verif((select count(*) from candidatures) = 0, 'une entreprise rivale ne voit aucun CV analysé');
select pg_temp.en('00000000-0000-0000-0000-0000000001c1');
do $$ begin perform recalculer_shortlist((select v::uuid from t where k='offre')); raise exception 'ÉCHEC candidat a recalculé'; exception when insufficient_privilege then null; end $$;
do $$ begin update candidatures set score_cv = 100; if exists (select 1 from candidatures where score_cv = 100 and user_id = auth.uid()) then raise exception 'ÉCHEC candidat a changé son score'; end if; exception when insufficient_privilege then null; end $$;
select pg_temp.verif((select count(*) from candidatures) = 1, 'un candidat ne voit que sa candidature');
select 'ANALYSE : TOUT EST OK';
