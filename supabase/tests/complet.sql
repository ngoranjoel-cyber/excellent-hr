-- Essai de la mise à jour « Application complète » : notifications, messages, rendez-vous,
-- documents, export des données, administration et blocage. Chaque bloc agit « en tant que » un compte.
\set ON_ERROR_STOP 1
\pset format unaligned
\pset tuples_only on
insert into auth.users (id,email,raw_user_meta_data) values
 ('00000000-0000-0000-0000-00000000aa01','rh@lagune.ci','{"type":"entreprise","nom":"Kouassi","prenoms":"Marc","cgu":"oui"}'),
 ('00000000-0000-0000-0000-00000000aa02','rh2@lagune.ci','{"type":"entreprise","nom":"Yao","prenoms":"Ines","cgu":"oui"}'),
 ('00000000-0000-0000-0000-00000000bb01','scol@inphb.ci','{"type":"ecole","nom":"Konan","prenoms":"Rose","cgu":"oui"}'),
 ('00000000-0000-0000-0000-00000000cc01','aya@mail.ci','{"type":"candidat","nom":"Koffi","prenoms":"Aya","cgu":"oui"}'),
 ('00000000-0000-0000-0000-00000000cc02','ibra@mail.ci','{"type":"candidat","nom":"Koné","prenoms":"Ibrahim"}'),
 ('00000000-0000-0000-0000-00000000dd01','rival@rival.ci','{"type":"entreprise","nom":"Rival","prenoms":"Paul","cgu":"oui"}'),
 ('00000000-0000-0000-0000-00000000ee01','admin@excellent.ci','{"type":"candidat","nom":"Admin","prenoms":"Henri","cgu":"oui"}');
insert into public.admins (user_id) values ('00000000-0000-0000-0000-00000000ee01');
create temp table t(k text primary key, v text);
grant all on t to authenticated;
create or replace function pg_temp.en(u text) returns void language sql as $$ select set_config('request.jwt.claim.sub', u, false) $$;
create or replace function pg_temp.ok(c boolean, m text) returns text language plpgsql as $$
begin if not coalesce(c, false) then raise exception 'ÉCHEC %', m; end if; return 'ok  ' || m; end $$;

select pg_temp.ok((select count(*) from profils where cgu_le is not null) = 6, 'date d''acceptation des conditions enregistrée à l''inscription');
set role authenticated;

-- Entreprise, collègue, école, offre
select pg_temp.en('00000000-0000-0000-0000-00000000aa01');
insert into t select 'org', (creer_organisation('Lagune Énergie','Abidjan','Énergie'))->>'id';
insert into t select 'code', code from organisations_codes;
insert into offres (org_id,titre,ville) select v::uuid,'Ingénieur procédés','Abidjan' from t where k='org';
insert into t select 'offre', id::text from offres;
select pg_temp.en('00000000-0000-0000-0000-00000000aa02');
select rejoindre_organisation((select v from t where k='code')) is not null;
select pg_temp.en('00000000-0000-0000-0000-00000000bb01');
insert into t select 'ecole', (creer_organisation('INP-HB','Yamoussoukro'))->>'id';

-- Candidate : diplôme + candidature -> notifications école et recruteurs
select pg_temp.en('00000000-0000-0000-0000-00000000cc01');
insert into diplomes (ecole_id,intitule,filiere,annee) select v::uuid,'Master Génie pétrolier','Génie pétrolier',2025 from t where k='ecole';
insert into t select 'cand', (postuler((select v::uuid from t where k='offre')))->>'id';
select pg_temp.ok((select count(*) from notifications) = 0, 'la candidate ne reçoit pas ses propres notifications');
select pg_temp.en('00000000-0000-0000-0000-00000000bb01');
select pg_temp.ok((select count(*) from notifications where titre = 'Diplôme à vérifier') = 1, 'école notifiée du diplôme à vérifier');
select decider_diplome((select id from diplomes), true);
select pg_temp.en('00000000-0000-0000-0000-00000000aa01');
select pg_temp.ok((select count(*) from notifications where titre = 'Nouvelle candidature' and page = 'recruteur') = 1, 'recruteur 1 notifié de la candidature');
select pg_temp.en('00000000-0000-0000-0000-00000000aa02');
select pg_temp.ok((select count(*) from notifications where titre = 'Nouvelle candidature') = 1, 'recruteur 2 (collègue) notifié aussi');
select pg_temp.en('00000000-0000-0000-0000-00000000cc01');
select pg_temp.ok((select count(*) from notifications where titre like 'Diplôme vérifié%') = 1, 'candidate notifiée : diplôme vérifié');
select notifs_lues(null);
select pg_temp.ok((select count(*) from notifications where not lu) = 0, 'notifications marquées lues');
do $$ begin insert into notifications (user_id, titre) values (auth.uid(), 'fausse'); raise exception 'ÉCHEC écriture directe de notification'; exception when insufficient_privilege then null; end $$;
do $$ begin perform notifier(auth.uid(), 'x', 'y', 'z'); raise exception 'ÉCHEC notifier() appelable'; exception when insufficient_privilege then null; end $$;

-- Messages
select pg_temp.en('00000000-0000-0000-0000-00000000aa01');
select envoyer_message((select v::uuid from t where k='cand'), 'Bonjour Aya, pouvez-vous nous envoyer votre disponibilité ?') is not null;
select pg_temp.en('00000000-0000-0000-0000-00000000cc01');
select pg_temp.ok((select count(*) from messages) = 1, 'la candidate voit le message du recruteur');
select pg_temp.ok((select count(*) from notifications where page = 'messages' and not lu) = 1, 'candidate notifiée du message');
select pg_temp.ok((mes_conversations()->0->>'non_lus')::int = 1, 'conversation : 1 message non lu');
select messages_lus((select v::uuid from t where k='cand'));
select pg_temp.ok((mes_conversations()->0->>'non_lus')::int = 0 and (select count(*) from notifications where page = 'messages' and not lu) = 0, 'lecture : message et notification lus');
select envoyer_message((select v::uuid from t where k='cand'), 'Bonjour, je suis disponible toute la semaine.') is not null;
do $$ begin perform envoyer_message((select v::uuid from t where k='cand'), '   '); raise exception 'ÉCHEC message vide accepté'; exception when sqlstate 'P0001' then null; end $$;
select pg_temp.en('00000000-0000-0000-0000-00000000aa02');
select pg_temp.ok((select count(*) from notifications where page = 'messages') = 1, 'recruteurs notifiés de la réponse');
select pg_temp.ok(jsonb_array_length(mes_conversations()) = 1, 'conversation visible par l''entreprise');
select pg_temp.en('00000000-0000-0000-0000-00000000cc02');
select pg_temp.ok((select count(*) from messages) = 0, 'un autre candidat ne voit pas les messages');
do $$ begin perform envoyer_message((select v::uuid from t where k='cand'), 'intrusion'); raise exception 'ÉCHEC message dans la conversation d''un autre'; exception when sqlstate 'P0001' then null; end $$;
select pg_temp.en('00000000-0000-0000-0000-00000000dd01');
select pg_temp.en('00000000-0000-0000-0000-00000000dd01');
insert into t select 'rival', (creer_organisation('Rival SA','Abidjan'))->>'id';
select pg_temp.ok((select count(*) from messages) = 0 and jsonb_array_length(mes_conversations()) = 0, 'entreprise rivale : aucune conversation visible');

-- Rendez-vous
select pg_temp.en('00000000-0000-0000-0000-00000000aa01');
select proposer_rdv((select v::uuid from t where k='cand'),
  jsonb_build_array(to_char(now() + interval '2 days', 'YYYY-MM-DD"T"HH24:MI:SSOF'), to_char(now() + interval '3 days', 'YYYY-MM-DD"T"HH24:MI:SSOF')), 45, 'Visio', 'Lien envoyé par message');
do $$ begin perform proposer_rdv((select v::uuid from t where k='cand'), '["2000-01-01T10:00:00Z"]'::jsonb); raise exception 'ÉCHEC créneau passé accepté'; exception when sqlstate 'P0001' then null; end $$;
select pg_temp.en('00000000-0000-0000-0000-00000000cc01');
select pg_temp.ok((select count(*) from rdv where statut = 'proposé') = 2, 'la candidate voit 2 créneaux proposés');
select pg_temp.ok((select count(*) from notifications where titre like 'Entretien : choisissez%') = 1, 'candidate notifiée des créneaux');
select choisir_rdv((select id from rdv order by debut desc limit 1));
select pg_temp.ok((select count(*) from rdv where statut = 'confirmé') = 1 and (select count(*) from rdv where statut = 'annulé') = 1, 'un créneau confirmé, l''autre libéré');
select pg_temp.en('00000000-0000-0000-0000-00000000aa02');
select pg_temp.ok((select count(*) from notifications where titre = 'Rendez-vous confirmé') = 1, 'recruteurs notifiés de la confirmation');
select pg_temp.en('00000000-0000-0000-0000-00000000dd01');
select pg_temp.ok((select count(*) from rdv) = 0, 'entreprise rivale ne voit pas les rendez-vous');
do $$ begin perform annuler_rdv((select id from rdv limit 1)); exception when sqlstate 'P0001' then null; end $$;
select pg_temp.en('00000000-0000-0000-0000-00000000cc01');
select pg_temp.ok((select count(*) from rdv where statut = 'confirmé') = 1, 'le rendez-vous reste confirmé après la tentative du rival');
select annuler_rdv((select id from rdv where statut = 'confirmé'));
select pg_temp.en('00000000-0000-0000-0000-00000000aa01');
select pg_temp.ok((select count(*) from notifications where titre like 'Rendez-vous annulé%') = 1, 'annulation notifiée au recruteur');

-- Statut : présélection / embauche -> notifications
select valider_shortlist((select v::uuid from t where k='offre')) is not null where exists (select 1 from candidatures where shortlist);
select embaucher((select v::uuid from t where k='cand'), 'Ingénieure procédés', 'CDI', null, 'Production');
select pg_temp.en('00000000-0000-0000-0000-00000000cc01');
select pg_temp.ok((select count(*) from notifications where titre like 'Félicitations%') = 1, 'candidate notifiée de son recrutement');

-- Documents
select pg_temp.en('00000000-0000-0000-0000-00000000aa01');
insert into t select 'emp', id::text from employes;
select ajouter_document((select v::uuid from t where k='emp'), 'Bulletin novembre 2026.pdf', 'application/pdf', 'Bulletin de paie', 'JVBERi0xLjQK', true);
select ajouter_document((select v::uuid from t where k='emp'), 'Note interne.pdf', 'application/pdf', 'Autre', 'JVBERi0xLjQK', false);
do $$ begin perform ajouter_document((select v::uuid from t where k='emp'), 'gros.pdf', 'application/pdf', 'Autre', repeat('A', 3000000), true); raise exception 'ÉCHEC fichier trop lourd accepté'; exception when sqlstate 'P0001' then null; end $$;
select pg_temp.ok((select count(*) from documents) = 2, 'les RH voient les 2 documents');
select pg_temp.en('00000000-0000-0000-0000-00000000cc01');
select pg_temp.ok((select count(*) from documents) = 1, 'la salariée voit seulement le document qui lui est destiné');
select pg_temp.ok((select count(*) from notifications where titre like 'Nouveau document%') = 1, 'salariée notifiée du nouveau document');
select ajouter_document((select v::uuid from t where k='emp'), 'Certificat médical.pdf', 'application/pdf', 'Justificatif', 'JVBERi0xLjQK', false);
select pg_temp.ok((select count(*) from documents) = 2, 'la salariée dépose un justificatif visible par elle');
do $$ begin delete from documents where true; if (select count(*) from documents) < 2 then raise exception 'ÉCHEC la salariée a supprimé un document'; end if; end $$;
select pg_temp.en('00000000-0000-0000-0000-00000000aa02');
select pg_temp.ok((select count(*) from notifications where titre like 'Document déposé par%') = 1, 'RH notifiés du justificatif');
select pg_temp.en('00000000-0000-0000-0000-00000000dd01');
select pg_temp.ok((select count(*) from documents) = 0, 'entreprise rivale ne voit aucun document');
do $$ begin perform ajouter_document((select v::uuid from t where k='emp'), 'x.pdf', '', 'Autre', 'JVBERi0xLjQK', true); raise exception 'ÉCHEC document déposé par un rival'; exception when sqlstate 'P0001' then null; end $$;

-- Export des données
select pg_temp.en('00000000-0000-0000-0000-00000000cc01');
select pg_temp.ok((select (d->'compte'->>'email') = 'aya@mail.ci' and jsonb_array_length(d->'candidatures') = 1 and jsonb_array_length(d->'messages') = 2
  and jsonb_array_length(d->'fiches_salarie') = 1 and jsonb_array_length(d->'documents') = 2 and not (d->'fiches_salarie'->0 ? 'code') from (select exporter_mes_donnees() d) x), 'export complet des données de la candidate');

-- Administration
select pg_temp.en('00000000-0000-0000-0000-00000000aa01');
do $$ begin perform admin_stats(); raise exception 'ÉCHEC un non-admin lit les statistiques'; exception when sqlstate 'P0001' then null; end $$;
do $$ begin perform admin_bloquer('00000000-0000-0000-0000-00000000cc02', true); raise exception 'ÉCHEC un non-admin bloque un compte'; exception when sqlstate 'P0001' then null; end $$;
select pg_temp.en('00000000-0000-0000-0000-00000000ee01');
select pg_temp.ok((admin_stats()->>'comptes')::int = 7 and (admin_stats()->>'embauches')::int = 1, 'statistiques administrateur');
select pg_temp.ok(jsonb_array_length(admin_comptes('lagune')) = 2, 'recherche de comptes par e-mail');
select pg_temp.ok(jsonb_array_length(admin_organisations()) = 3, 'liste des organisations');
do $$ begin perform admin_bloquer(auth.uid(), true); raise exception 'ÉCHEC auto-blocage'; exception when sqlstate 'P0001' then null; end $$;
select admin_bloquer('00000000-0000-0000-0000-00000000cc02', true);
select admin_suspendre((select v::uuid from t where k='rival'), true);
select pg_temp.en('00000000-0000-0000-0000-00000000dd01');
do $$ begin insert into offres (org_id, titre) values ((select v::uuid from t where k='rival'), 'Offre suspecte'); raise exception 'ÉCHEC offre publiée par une organisation suspendue'; exception when insufficient_privilege then null; end $$;
select pg_temp.ok((select count(*) from notifications where titre = 'Organisation suspendue') = 1, 'organisation suspendue prévenue');
select pg_temp.en('00000000-0000-0000-0000-00000000cc02');
do $$ begin perform postuler((select v::uuid from t where k='offre')); raise exception 'ÉCHEC un compte bloqué a postulé'; exception when sqlstate 'P0001' then null; end $$;
select pg_temp.en('00000000-0000-0000-0000-00000000ee01');
select admin_bloquer('00000000-0000-0000-0000-00000000cc02', false);
select pg_temp.en('00000000-0000-0000-0000-00000000cc02');
select pg_temp.ok((postuler((select v::uuid from t where k='offre')))->>'id' is not null, 'après déblocage, le compte peut postuler');
select accepter_cgu();
select pg_temp.ok((select cgu_le is not null from profils where id = auth.uid()), 'conditions acceptées après coup');

reset role;
select 'COMPLET : TOUT EST OK';
