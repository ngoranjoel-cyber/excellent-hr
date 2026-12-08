-- =====================================================================
-- Excellent HR — base de données (Supabase / PostgreSQL)
-- À exécuter une fois dans Supabase : SQL Editor > New query > coller > Run.
-- Le fichier peut être relancé sans danger (il ne supprime aucune donnée).
--
-- Trois types de comptes : candidat (diplômés & étudiants), entreprise, école.
-- Une entreprise ou une école est une « organisation » : le premier compte la crée,
-- les collègues la rejoignent avec son code. Un salarié relie son compte à sa fiche
-- employé avec le code donné par son service RH (ou automatiquement s'il a été recruté ici).
-- Les règles d'accès (RLS) garantissent que chacun ne voit que ce qui le concerne.
-- =====================================================================

set client_min_messages = warning;
create extension if not exists pgcrypto;

-- ---------------------------------------------------------------------
-- Tables
-- ---------------------------------------------------------------------
create table if not exists public.organisations (
  id        uuid primary key default gen_random_uuid(),
  type      text not null check (type in ('entreprise', 'ecole')),
  nom       text not null check (length(btrim(nom)) between 2 and 120),
  ville     text not null default '' check (length(ville) <= 80),
  secteur   text not null default '' check (length(secteur) <= 80),
  cree_par  uuid references auth.users (id) on delete set null,
  cree_le   timestamptz not null default now()
);

-- Code d'invitation, lisible seulement par les membres de l'organisation.
create table if not exists public.organisations_codes (
  org_id  uuid primary key references public.organisations (id) on delete cascade,
  code    text not null unique
);

create table if not exists public.profils (
  id         uuid primary key references auth.users (id) on delete cascade,
  type       text not null default 'candidat' check (type in ('candidat', 'entreprise', 'ecole')),
  nom        text not null default '' check (length(nom) <= 80),
  prenoms    text not null default '' check (length(prenoms) <= 120),
  telephone  text not null default '' check (length(telephone) <= 30),
  ville      text not null default '' check (length(ville) <= 80),
  formation  text not null default '' check (length(formation) <= 160),
  org_id     uuid references public.organisations (id) on delete set null,
  cree_le    timestamptz not null default now(),
  maj        timestamptz not null default now()
);

create table if not exists public.diplomes (
  id         uuid primary key default gen_random_uuid(),
  user_id    uuid not null default auth.uid() references auth.users (id) on delete cascade,
  ecole_id   uuid not null references public.organisations (id) on delete cascade,
  intitule   text not null check (length(btrim(intitule)) between 2 and 160),
  filiere    text not null default '' check (length(filiere) <= 80),
  annee      int  check (annee between 1960 and 2100),
  statut     text not null default 'en_attente' check (statut in ('en_attente', 'valide', 'refuse')),
  decide_le  timestamptz,
  cree_le    timestamptz not null default now()
);
create index if not exists diplomes_ecole on public.diplomes (ecole_id);
create index if not exists diplomes_user on public.diplomes (user_id);

create table if not exists public.offres (
  id                 uuid primary key default gen_random_uuid(),
  org_id             uuid not null references public.organisations (id) on delete cascade,
  titre              text not null check (length(btrim(titre)) between 2 and 120),
  ville              text not null default '' check (length(ville) <= 80),
  type               text not null default 'Emploi' check (type in ('Emploi', 'Stage', 'Alternance')),
  secteur            text not null default '' check (length(secteur) <= 80),
  description        text not null default '' check (length(description) <= 4000),
  poids              int[] not null default '{40,25,20,15}' check (array_length(poids, 1) = 4),
  statut             text not null default 'ouverte' check (statut in ('ouverte', 'fermee')),
  shortlist_validee  boolean not null default false,
  limite             date,
  cree_le            timestamptz not null default now()
);
create index if not exists offres_org on public.offres (org_id);

create table if not exists public.candidatures (
  id            uuid primary key default gen_random_uuid(),
  offre_id      uuid not null references public.offres (id) on delete cascade,
  user_id       uuid not null references auth.users (id) on delete cascade,
  statut        text not null default 'Entretien IA à passer' check (statut in
                ('Entretien IA à passer', 'Entretien IA passé', 'Présélectionné(e)', 'Retenu(e)', 'Non retenu(e)')),
  shortlist     boolean not null default false,
  consentement  boolean not null default false,
  consenti_le   timestamptz,
  etape         int not null default 0,
  reponses      jsonb not null default '[]' check (jsonb_typeof(reponses) = 'array' and pg_column_size(reponses) < 60000),
  scores        int[],
  resume        text,
  cree_le       timestamptz not null default now(),
  maj           timestamptz not null default now(),
  unique (offre_id, user_id)
);
create index if not exists candidatures_user on public.candidatures (user_id);
-- CV adapté envoyé avec la candidature (copie figée au moment de postuler)
alter table public.candidatures add column if not exists cv jsonb
  check (cv is null or (jsonb_typeof(cv) = 'object' and pg_column_size(cv) < 120000));

-- CV structuré du candidat : profil, cursus scolaire, formations, expériences, compétences, langues…
create table if not exists public.cv (
  user_id  uuid primary key default auth.uid() references auth.users (id) on delete cascade,
  contenu  jsonb not null default '{}' check (jsonb_typeof(contenu) = 'object' and pg_column_size(contenu) < 120000),
  modele   text not null default 'classique' check (modele in ('classique', 'moderne', 'bambou', 'compact')),
  couleur  text not null default 'vert' check (couleur in ('vert', 'nuit', 'bordeaux', 'ardoise', 'terre')),
  maj      timestamptz not null default now()
);

create table if not exists public.employes (
  id              uuid primary key default gen_random_uuid(),
  org_id          uuid not null references public.organisations (id) on delete cascade,
  user_id         uuid references auth.users (id) on delete set null,
  nom             text not null check (length(btrim(nom)) between 2 and 160),
  poste           text not null default '' check (length(poste) <= 120),
  service         text not null default '' check (length(service) <= 80),
  contrat         text not null default 'CDI' check (contrat in ('CDI', 'CDD', 'Stage', 'Alternance')),
  fin             date,
  solde           int not null default 26 check (solde between 0 and 365),
  code            text not null unique default upper(substr(md5(gen_random_uuid()::text), 1, 8)),
  candidature_id  uuid references public.candidatures (id) on delete set null,
  cree_le         timestamptz not null default now()
);
create index if not exists employes_org on public.employes (org_id);
create index if not exists employes_user on public.employes (user_id);

create table if not exists public.conges (
  id          uuid primary key default gen_random_uuid(),
  employe_id  uuid not null references public.employes (id) on delete cascade,
  du          date not null,
  au          date not null,
  jours       int  not null check (jours > 0),
  motif       text not null default '' check (length(motif) <= 200),
  statut      text not null default 'En attente' check (statut in ('En attente', 'Validé', 'Refusé')),
  decide_le   timestamptz,
  cree_le     timestamptz not null default now(),
  check (au >= du)
);
create index if not exists conges_employe on public.conges (employe_id);

-- ---------------------------------------------------------------------
-- Fonctions d'aide (security definer : lisent sans repasser par les règles,
-- ce qui évite les boucles entre règles)
-- ---------------------------------------------------------------------
create or replace function public.mon_org() returns uuid
language sql stable security definer set search_path = public as $$
  select org_id from profils where id = auth.uid() $$;

create or replace function public.mon_type() returns text
language sql stable security definer set search_path = public as $$
  select type from profils where id = auth.uid() $$;

create or replace function public.est_membre(p_org uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select p_org is not null and exists (select 1 from profils where id = auth.uid() and org_id = p_org) $$;

-- Organisation qui publie l'offre / qui emploie le salarié
create or replace function public.org_offre(p_offre uuid) returns uuid
language sql stable security definer set search_path = public as $$ select org_id from offres where id = p_offre $$;
create or replace function public.org_employe(p_emp uuid) returns uuid
language sql stable security definer set search_path = public as $$ select org_id from employes where id = p_emp $$;
create or replace function public.mon_employe(p_emp uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from employes where id = p_emp and user_id = auth.uid()) $$;

-- Peut-on voir le profil (et les diplômes) de cette personne ?
-- Soi-même ; un recruteur dont l'offre a reçu sa candidature ; l'école où elle a déclaré un diplôme ;
-- le service RH qui l'emploie.
create or replace function public.peut_voir_personne(p_user uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select p_user = auth.uid()
     or exists (select 1 from candidatures c join offres o on o.id = c.offre_id
                where c.user_id = p_user and o.org_id = public.mon_org())
     or exists (select 1 from diplomes d where d.user_id = p_user and d.ecole_id = public.mon_org())
     or exists (select 1 from employes e where e.user_id = p_user and e.org_id = public.mon_org()) $$;

-- Jours ouvrés entre deux dates (week-ends et jours fériés fixes de Côte d'Ivoire exclus)
create or replace function public.jours_ouvres(p_du date, p_au date) returns int
language sql immutable as $$
  select count(*)::int from generate_series(p_du, p_au, interval '1 day') g(d)
  where extract(isodow from d) < 6
    and to_char(d, 'MM-DD') not in ('01-01', '05-01', '08-07', '08-15', '11-01', '11-15', '12-25') $$;

-- ---------------------------------------------------------------------
-- Création automatique du profil à l'inscription
-- (type, nom, prénoms et téléphone viennent du formulaire d'inscription)
-- ---------------------------------------------------------------------
create or replace function public.nouvel_utilisateur() returns trigger
language plpgsql security definer set search_path = public as $$
declare m jsonb := coalesce(new.raw_user_meta_data, '{}');
begin
  insert into profils (id, type, nom, prenoms, telephone)
  values (new.id,
          case when m->>'type' in ('candidat', 'entreprise', 'ecole') then m->>'type' else 'candidat' end,
          left(coalesce(m->>'nom', m->>'family_name', ''), 80),
          left(coalesce(m->>'prenoms', m->>'given_name', ''), 120),
          left(coalesce(m->>'telephone', ''), 30))
  on conflict (id) do nothing;
  return new;
end $$;
drop trigger if exists a_l_inscription on auth.users;
create trigger a_l_inscription after insert on auth.users for each row execute function public.nouvel_utilisateur();
-- Comptes créés avant l'installation de ce schéma : on leur crée le profil manquant.
insert into public.profils (id, type, nom, prenoms, telephone)
select u.id,
       case when u.raw_user_meta_data->>'type' in ('candidat', 'entreprise', 'ecole') then u.raw_user_meta_data->>'type' else 'candidat' end,
       left(coalesce(u.raw_user_meta_data->>'nom', u.raw_user_meta_data->>'family_name', ''), 80),
       left(coalesce(u.raw_user_meta_data->>'prenoms', u.raw_user_meta_data->>'given_name', ''), 120),
       left(coalesce(u.raw_user_meta_data->>'telephone', ''), 30)
from auth.users u
on conflict (id) do nothing;

create or replace function public.maj_profil() returns trigger language plpgsql as $$
begin new.maj := now(); return new; end $$;
drop trigger if exists profil_maj on public.profils;
create trigger profil_maj before update on public.profils for each row execute function public.maj_profil();

-- ---------------------------------------------------------------------
-- Règles d'accès (RLS)
-- ---------------------------------------------------------------------
alter table public.organisations       enable row level security;
alter table public.organisations_codes enable row level security;
alter table public.profils             enable row level security;
alter table public.diplomes            enable row level security;
alter table public.offres              enable row level security;
alter table public.candidatures        enable row level security;
alter table public.employes            enable row level security;
alter table public.conges              enable row level security;

-- Personne n'écrit directement : les modifications sensibles passent par les fonctions plus bas.
revoke insert, update, delete on public.organisations, public.organisations_codes, public.profils,
  public.diplomes, public.candidatures, public.employes, public.conges from anon, authenticated;
revoke all on public.organisations, public.organisations_codes, public.profils, public.diplomes,
  public.offres, public.candidatures, public.employes, public.conges from anon;

-- Droits de lecture explicites pour les comptes connectés (les projets Supabase récents ne les donnent
-- plus automatiquement) ; ce que chacun voit vraiment reste filtré par les règles RLS ci-dessous.
grant usage on schema public to anon, authenticated;
grant select on public.organisations, public.organisations_codes, public.profils, public.diplomes,
  public.offres, public.candidatures, public.employes, public.conges, public.cv to authenticated;

-- Organisations : noms visibles par tous les comptes (pour choisir son école) ; modifiables par les membres.
drop policy if exists org_lecture on public.organisations;
create policy org_lecture on public.organisations for select to authenticated using (true);
grant update (nom, ville, secteur) on public.organisations to authenticated;
drop policy if exists org_modif on public.organisations;
create policy org_modif on public.organisations for update to authenticated
  using (public.est_membre(id)) with check (public.est_membre(id));

drop policy if exists code_lecture on public.organisations_codes;
create policy code_lecture on public.organisations_codes for select to authenticated using (public.est_membre(org_id));

-- Profils : chacun modifie ses informations personnelles (pas son type ni son organisation).
drop policy if exists profil_lecture on public.profils;
create policy profil_lecture on public.profils for select to authenticated using (public.peut_voir_personne(id));
grant update (nom, prenoms, telephone, ville, formation) on public.profils to authenticated;
drop policy if exists profil_modif on public.profils;
create policy profil_modif on public.profils for update to authenticated using (id = auth.uid()) with check (id = auth.uid());

-- Diplômes : le candidat les déclare (en attente) ; l'école les valide par une fonction.
drop policy if exists diplome_lecture on public.diplomes;
create policy diplome_lecture on public.diplomes for select to authenticated
  using (user_id = auth.uid() or ecole_id = public.mon_org() or public.peut_voir_personne(user_id));
grant insert (ecole_id, intitule, filiere, annee) on public.diplomes to authenticated;
drop policy if exists diplome_ajout on public.diplomes;
create policy diplome_ajout on public.diplomes for insert to authenticated
  with check (user_id = auth.uid() and statut = 'en_attente'
              and exists (select 1 from organisations o where o.id = ecole_id and o.type = 'ecole'));
grant delete on public.diplomes to authenticated;
drop policy if exists diplome_retrait on public.diplomes;
create policy diplome_retrait on public.diplomes for delete to authenticated using (user_id = auth.uid());

-- Offres : les offres ouvertes sont visibles par tous ; l'entreprise gère les siennes.
grant select, insert, update, delete on public.offres to authenticated;
drop policy if exists offre_lecture on public.offres;
create policy offre_lecture on public.offres for select to authenticated using (statut = 'ouverte' or public.est_membre(org_id));
drop policy if exists offre_ajout on public.offres;
create policy offre_ajout on public.offres for insert to authenticated
  with check (public.est_membre(org_id) and public.mon_type() = 'entreprise' and shortlist_validee = false);
drop policy if exists offre_modif on public.offres;
create policy offre_modif on public.offres for update to authenticated
  using (public.est_membre(org_id)) with check (public.est_membre(org_id));
drop policy if exists offre_retrait on public.offres;
create policy offre_retrait on public.offres for delete to authenticated using (public.est_membre(org_id));

-- Candidatures : le candidat voit les siennes, l'entreprise celles reçues par ses offres.
drop policy if exists candidature_lecture on public.candidatures;
create policy candidature_lecture on public.candidatures for select to authenticated
  using (user_id = auth.uid() or public.est_membre(public.org_offre(offre_id)));

-- Personnel : le service RH gère ses salariés ; chaque salarié voit sa fiche.
grant insert (org_id, nom, poste, service, contrat, fin, solde) on public.employes to authenticated;
grant update (nom, poste, service, contrat, fin, solde) on public.employes to authenticated;
grant delete on public.employes to authenticated;
-- CV : lisible par son auteur et par les organisations qui le « voient » déjà (candidature, diplôme, personnel)
alter table public.cv enable row level security;
revoke all on public.cv from anon;
grant select on public.cv to authenticated;
drop policy if exists cv_lecture on public.cv;
create policy cv_lecture on public.cv for select to authenticated using (public.peut_voir_personne(user_id));

drop policy if exists employe_lecture on public.employes;
create policy employe_lecture on public.employes for select to authenticated
  using (user_id = auth.uid() or public.est_membre(org_id));
drop policy if exists employe_ajout on public.employes;
create policy employe_ajout on public.employes for insert to authenticated
  with check (public.est_membre(org_id) and public.mon_type() = 'entreprise');
drop policy if exists employe_modif on public.employes;
create policy employe_modif on public.employes for update to authenticated
  using (public.est_membre(org_id) and public.mon_type() = 'entreprise') with check (public.est_membre(org_id));
drop policy if exists employe_retrait on public.employes;
create policy employe_retrait on public.employes for delete to authenticated
  using (public.est_membre(org_id) and public.mon_type() = 'entreprise');

-- Congés : le salarié voit les siens, le service RH ceux de son entreprise.
drop policy if exists conge_lecture on public.conges;
create policy conge_lecture on public.conges for select to authenticated
  using (public.mon_employe(employe_id) or public.est_membre(public.org_employe(employe_id)));

-- ---------------------------------------------------------------------
-- Fonctions appelées par l'application (messages d'erreur en français)
-- ---------------------------------------------------------------------
create or replace function public.creer_organisation(p_nom text, p_ville text default '', p_secteur text default '')
returns jsonb language plpgsql security definer set search_path = public as $$
declare t text; o uuid; c text;
begin
  select type into t from profils where id = auth.uid();
  if t is null then raise exception 'Connectez-vous d''abord.' using errcode = 'P0001'; end if;
  if t = 'candidat' then raise exception 'Un compte candidat ne peut pas créer d''entreprise ni d''école.' using errcode = 'P0001'; end if;
  if public.mon_org() is not null then raise exception 'Votre compte est déjà rattaché à une organisation.' using errcode = 'P0001'; end if;
  if length(btrim(coalesce(p_nom, ''))) < 2 then raise exception 'Indiquez le nom (au moins 2 caractères).' using errcode = 'P0001'; end if;
  insert into organisations (type, nom, ville, secteur, cree_par)
    values (t, btrim(p_nom), left(btrim(coalesce(p_ville, '')), 80), left(btrim(coalesce(p_secteur, '')), 80), auth.uid())
    returning id into o;
  loop
    c := upper(substr(md5(gen_random_uuid()::text), 1, 6));
    begin insert into organisations_codes values (o, c); exit; exception when unique_violation then end;
  end loop;
  update profils set org_id = o where id = auth.uid();
  return jsonb_build_object('id', o, 'code', c);
end $$;

create or replace function public.rejoindre_organisation(p_code text)
returns jsonb language plpgsql security definer set search_path = public as $$
declare t text; o uuid; ot text;
begin
  select type into t from profils where id = auth.uid();
  if t is null or t = 'candidat' then raise exception 'Seuls les comptes entreprise ou école peuvent rejoindre une organisation.' using errcode = 'P0001'; end if;
  select oc.org_id, og.type into o, ot from organisations_codes oc join organisations og on og.id = oc.org_id
    where oc.code = upper(btrim(coalesce(p_code, '')));
  if o is null then raise exception 'Code inconnu. Vérifiez-le auprès de votre collègue.' using errcode = 'P0001'; end if;
  if ot <> t then raise exception 'Ce code correspond à une organisation d''un autre type.' using errcode = 'P0001'; end if;
  update profils set org_id = o where id = auth.uid();
  return jsonb_build_object('id', o);
end $$;

drop function if exists public.postuler(uuid);
create or replace function public.postuler(p_offre uuid, p_cv jsonb default null)
returns jsonb language plpgsql security definer set search_path = public as $$
declare c uuid;
begin
  if public.mon_type() is distinct from 'candidat' then raise exception 'Seuls les comptes candidat peuvent postuler.' using errcode = 'P0001'; end if;
  if not exists (select 1 from offres where id = p_offre and statut = 'ouverte') then
    raise exception 'Cette offre n''est plus ouverte.' using errcode = 'P0001'; end if;
  if exists (select 1 from candidatures where offre_id = p_offre and user_id = auth.uid()) then
    raise exception 'Vous avez déjà postulé à cette offre.' using errcode = 'P0001'; end if;
  if p_cv is not null and (jsonb_typeof(p_cv) <> 'object' or pg_column_size(p_cv) >= 120000) then
    raise exception 'Le CV joint est trop volumineux.' using errcode = 'P0001'; end if;
  insert into candidatures (offre_id, user_id, cv) values (p_offre, auth.uid(), p_cv) returning id into c;
  return jsonb_build_object('id', c);
end $$;

create or replace function public.retirer_candidature(p_cand uuid)
returns jsonb language plpgsql security definer set search_path = public as $$
begin
  delete from candidatures where id = p_cand and user_id = auth.uid() and statut in ('Entretien IA à passer', 'Entretien IA passé');
  if not found then raise exception 'Cette candidature ne peut plus être retirée.' using errcode = 'P0001'; end if;
  return '{}'::jsonb;
end $$;

create or replace function public.entretien_consentir(p_cand uuid)
returns jsonb language plpgsql security definer set search_path = public as $$
begin
  update candidatures set consentement = true, consenti_le = now(), maj = now()
    where id = p_cand and user_id = auth.uid() and statut = 'Entretien IA à passer';
  if not found then raise exception 'Entretien introuvable ou déjà terminé.' using errcode = 'P0001'; end if;
  return '{}'::jsonb;
end $$;

-- Score SIMULÉ (aucune vraie IA) : longueur des réponses et présence d'exemples concrets.
-- À remplacer par l'appel à un modèle d'IA dans une version ultérieure.
create or replace function public.score_simule(p_reponses jsonb)
returns jsonb language plpgsql immutable as $$
declare txt text := ''; r jsonb; base int; bonus int; mots int;
begin
  for r in select * from jsonb_array_elements(p_reponses) loop
    txt := txt || ' ' || coalesce(r->>'r1', '') || ' ' || coalesce(r->>'r2', '');
  end loop;
  mots := coalesce(array_length(regexp_split_to_array(btrim(txt), '\s+'), 1), 0);
  base := least(90, 45 + length(txt) / 25);
  bonus := case when txt ~* '([0-9]|résultat|exemple|j''ai|risque|équipe)' then 5 else 0 end;
  return jsonb_build_object(
    'scores', jsonb_build_array(greatest(40, least(95, base + bonus)), greatest(40, least(95, base)),
                                greatest(40, least(95, base + 3)), greatest(40, least(95, base + bonus - 2))),
    'resume', 'Score simulé (démo, sans IA) : ' || mots || ' mots au total'
              || case when bonus > 0 then ', avec des exemples concrets.' else ', peu d''exemples concrets.' end);
end $$;

create or replace function public.entretien_repondre(p_cand uuid, p_texte text)
returns jsonb language plpgsql security definer set search_path = public as $$
declare c candidatures; rep jsonb; cur jsonb; s jsonb; nb constant int := 5;
begin
  select * into c from candidatures where id = p_cand and user_id = auth.uid() for update;
  if c.id is null or c.statut <> 'Entretien IA à passer' then raise exception 'Entretien introuvable ou déjà terminé.' using errcode = 'P0001'; end if;
  if not c.consentement then raise exception 'Donnez d''abord votre accord pour l''entretien.' using errcode = 'P0001'; end if;
  if length(btrim(coalesce(p_texte, ''))) < 10 then raise exception 'Merci de développer un peu votre réponse.' using errcode = 'P0001'; end if;
  p_texte := left(btrim(p_texte), 3000);
  rep := c.reponses;
  cur := coalesce(rep -> c.etape, '{}'::jsonb);
  if cur ? 'r1' then
    cur := cur || jsonb_build_object('r2', p_texte);
    rep := jsonb_set(rep, array[c.etape::text], cur);
    if c.etape < nb - 1 then
      update candidatures set reponses = rep, etape = c.etape + 1, maj = now() where id = c.id;
    else
      s := public.score_simule(rep);
      update candidatures set reponses = rep, statut = 'Entretien IA passé', maj = now(),
        scores = array(select (jsonb_array_elements_text(s->'scores'))::int), resume = s->>'resume' where id = c.id;
      return jsonb_build_object('termine', true);
    end if;
  else
    cur := jsonb_build_object('r1', p_texte);
    if jsonb_array_length(rep) > c.etape then rep := jsonb_set(rep, array[c.etape::text], cur); else rep := rep || jsonb_build_array(cur); end if;
    update candidatures set reponses = rep, maj = now() where id = c.id;
  end if;
  return jsonb_build_object('termine', false);
end $$;

create or replace function public.verifier_recruteur(p_offre uuid) returns void
language plpgsql stable security definer set search_path = public as $$
begin
  if public.mon_type() is distinct from 'entreprise' or not public.est_membre(public.org_offre(p_offre)) then
    raise exception 'Vous n''avez pas accès à cette offre.' using errcode = 'P0001'; end if;
end $$;

create or replace function public.basculer_shortlist(p_cand uuid)
returns jsonb language plpgsql security definer set search_path = public as $$
declare o uuid;
begin
  select offre_id into o from candidatures where id = p_cand;
  perform public.verifier_recruteur(o);
  if (select shortlist_validee from offres where id = o) then raise exception 'La short-list est déjà validée.' using errcode = 'P0001'; end if;
  update candidatures set shortlist = not shortlist, maj = now() where id = p_cand and statut = 'Entretien IA passé';
  if not found then raise exception 'Seuls les candidats ayant passé l''entretien peuvent être présélectionnés.' using errcode = 'P0001'; end if;
  return '{}'::jsonb;
end $$;

create or replace function public.valider_shortlist(p_offre uuid)
returns jsonb language plpgsql security definer set search_path = public as $$
declare n int;
begin
  perform public.verifier_recruteur(p_offre);
  update candidatures set statut = 'Présélectionné(e)', maj = now()
    where offre_id = p_offre and shortlist and statut = 'Entretien IA passé';
  get diagnostics n = row_count;
  if n = 0 then raise exception 'Cochez au moins un candidat.' using errcode = 'P0001'; end if;
  update offres set shortlist_validee = true where id = p_offre;
  return jsonb_build_object('nombre', n);
end $$;

create or replace function public.refuser_candidature(p_cand uuid)
returns jsonb language plpgsql security definer set search_path = public as $$
declare o uuid;
begin
  select offre_id into o from candidatures where id = p_cand;
  perform public.verifier_recruteur(o);
  update candidatures set statut = 'Non retenu(e)', shortlist = false, maj = now() where id = p_cand and statut <> 'Retenu(e)';
  return '{}'::jsonb;
end $$;

create or replace function public.embaucher(p_cand uuid, p_poste text, p_contrat text, p_fin date, p_service text)
returns jsonb language plpgsql security definer set search_path = public as $$
declare c candidatures; o offres; nm text; e uuid;
begin
  select * into c from candidatures where id = p_cand;
  if c.id is null then raise exception 'Candidature introuvable.' using errcode = 'P0001'; end if;
  perform public.verifier_recruteur(c.offre_id);
  if exists (select 1 from employes where candidature_id = c.id) then raise exception 'Cette personne a déjà été ajoutée au personnel.' using errcode = 'P0001'; end if;
  select * into o from offres where id = c.offre_id;
  select btrim(prenoms || ' ' || nom) into nm from profils where id = c.user_id;
  insert into employes (org_id, user_id, nom, poste, service, contrat, fin, candidature_id)
    values (o.org_id, c.user_id, coalesce(nullif(nm, ''), 'Nouveau salarié'), coalesce(nullif(btrim(p_poste), ''), o.titre),
            coalesce(btrim(p_service), ''), coalesce(p_contrat, 'CDD'), p_fin, c.id)
    returning id into e;
  update candidatures set statut = 'Retenu(e)', maj = now() where id = c.id;
  return jsonb_build_object('employe', e);
end $$;

create or replace function public.decider_diplome(p_id uuid, p_valide boolean)
returns jsonb language plpgsql security definer set search_path = public as $$
begin
  if public.mon_type() is distinct from 'ecole' then raise exception 'Réservé aux écoles.' using errcode = 'P0001'; end if;
  update diplomes set statut = case when p_valide then 'valide' else 'refuse' end, decide_le = now()
    where id = p_id and ecole_id = public.mon_org();
  if not found then raise exception 'Diplôme introuvable.' using errcode = 'P0001'; end if;
  return '{}'::jsonb;
end $$;

create or replace function public.valider_tous_diplomes()
returns jsonb language plpgsql security definer set search_path = public as $$
declare n int;
begin
  if public.mon_type() is distinct from 'ecole' then raise exception 'Réservé aux écoles.' using errcode = 'P0001'; end if;
  update diplomes set statut = 'valide', decide_le = now() where ecole_id = public.mon_org() and statut = 'en_attente';
  get diagnostics n = row_count;
  return jsonb_build_object('nombre', n);
end $$;

create or replace function public.lier_employe(p_code text)
returns jsonb language plpgsql security definer set search_path = public as $$
declare e uuid;
begin
  update employes set user_id = auth.uid() where code = upper(btrim(coalesce(p_code, ''))) and user_id is null returning id into e;
  if e is null then raise exception 'Code inconnu ou déjà utilisé. Demandez-le à votre service RH.' using errcode = 'P0001'; end if;
  return jsonb_build_object('employe', e);
end $$;

create or replace function public.demander_conge(p_employe uuid, p_du date, p_au date, p_motif text default '')
returns jsonb language plpgsql security definer set search_path = public as $$
declare e employes; n int; attente int;
begin
  select * into e from employes where id = p_employe and user_id = auth.uid();
  if e.id is null then raise exception 'Fiche salarié introuvable.' using errcode = 'P0001'; end if;
  if p_du is null or p_au is null or p_au < p_du then raise exception 'Vérifiez les dates.' using errcode = 'P0001'; end if;
  if p_au - p_du > 120 then raise exception 'Période trop longue (120 jours au plus).' using errcode = 'P0001'; end if;
  n := public.jours_ouvres(p_du, p_au);
  if n = 0 then raise exception 'Aucun jour ouvré dans cette période.' using errcode = 'P0001'; end if;
  select coalesce(sum(jours), 0) into attente from conges where employe_id = e.id and statut = 'En attente';
  if n + attente > e.solde then raise exception 'Le nombre de jours dépasse votre solde.' using errcode = 'P0001'; end if;
  insert into conges (employe_id, du, au, jours, motif) values (e.id, p_du, p_au, n, left(btrim(coalesce(p_motif, '')), 200));
  return jsonb_build_object('jours', n);
end $$;

create or replace function public.decider_conge(p_id uuid, p_valide boolean)
returns jsonb language plpgsql security definer set search_path = public as $$
declare c conges; e employes;
begin
  select * into c from conges where id = p_id for update;
  if c.id is null then raise exception 'Demande introuvable.' using errcode = 'P0001'; end if;
  select * into e from employes where id = c.employe_id for update;
  if public.mon_type() is distinct from 'entreprise' or not public.est_membre(e.org_id) then
    raise exception 'Vous n''avez pas accès à cette demande.' using errcode = 'P0001'; end if;
  if c.statut <> 'En attente' then raise exception 'Cette demande a déjà été traitée.' using errcode = 'P0001'; end if;
  if p_valide then
    if c.jours > e.solde then raise exception 'Le solde du salarié est insuffisant.' using errcode = 'P0001'; end if;
    update employes set solde = solde - c.jours where id = e.id;
  end if;
  update conges set statut = case when p_valide then 'Validé' else 'Refusé' end, decide_le = now() where id = c.id;
  return '{}'::jsonb;
end $$;

-- Indicateurs de l'école : diplômes déclarés, validés, et insertion via la plateforme, par filière.
create or replace function public.stats_ecole()
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare o uuid := public.mon_org();
begin
  if public.mon_type() is distinct from 'ecole' or o is null then raise exception 'Réservé aux écoles.' using errcode = 'P0001'; end if;
  return (
    with d as (select * from diplomes where ecole_id = o and statut = 'valide'),
    emp as (select distinct d.user_id, e.org_id from d join employes e on e.user_id = d.user_id)
    select jsonb_build_object(
      'declares', (select count(*) from diplomes where ecole_id = o),
      'valides', (select count(*) from d),
      'en_emploi', (select count(distinct user_id) from emp),
      'entreprises', (select count(distinct org_id) from emp),
      'filieres', coalesce((select jsonb_agg(jsonb_build_object('n', f, 'total', t, 'emploi', em) order by f)
        from (select coalesce(nullif(filiere, ''), 'Autre') f, count(distinct user_id) t,
                     count(distinct user_id) filter (where user_id in (select user_id from emp)) em
              from d group by 1) x), '[]'::jsonb)));
end $$;

create or replace function public.supprimer_mon_compte()
returns jsonb language plpgsql security definer set search_path = public, auth as $$
begin
  delete from auth.users where id = auth.uid();
  return '{}'::jsonb;
end $$;

-- Enregistrer son CV (création ou mise à jour)
create or replace function public.enregistrer_cv(p_contenu jsonb, p_modele text default 'classique', p_couleur text default 'vert')
returns jsonb language plpgsql security definer set search_path = public as $$
begin
  if auth.uid() is null then raise exception 'Connectez-vous d''abord.' using errcode = 'P0001'; end if;
  if public.mon_type() is distinct from 'candidat' then raise exception 'Le CV est réservé aux comptes candidat.' using errcode = 'P0001'; end if;
  if p_contenu is null or jsonb_typeof(p_contenu) <> 'object' then raise exception 'CV invalide.' using errcode = 'P0001'; end if;
  if pg_column_size(p_contenu) >= 120000 then raise exception 'CV trop long : raccourcissez quelques rubriques.' using errcode = 'P0001'; end if;
  if p_modele not in ('classique', 'moderne', 'bambou', 'compact') then p_modele := 'classique'; end if;
  if p_couleur not in ('vert', 'nuit', 'bordeaux', 'ardoise', 'terre') then p_couleur := 'vert'; end if;
  insert into cv (user_id, contenu, modele, couleur, maj) values (auth.uid(), p_contenu, p_modele, p_couleur, now())
  on conflict (user_id) do update set contenu = excluded.contenu, modele = excluded.modele, couleur = excluded.couleur, maj = now();
  return jsonb_build_object('ok', true);
end $$;

-- Fonctions : utilisables seulement par les comptes connectés
revoke execute on all functions in schema public from anon, public;
grant execute on function public.creer_organisation(text, text, text), public.rejoindre_organisation(text),
  public.postuler(uuid, jsonb), public.enregistrer_cv(jsonb, text, text), public.retirer_candidature(uuid), public.entretien_consentir(uuid), public.entretien_repondre(uuid, text),
  public.basculer_shortlist(uuid), public.valider_shortlist(uuid), public.refuser_candidature(uuid),
  public.embaucher(uuid, text, text, date, text), public.decider_diplome(uuid, boolean), public.valider_tous_diplomes(),
  public.lier_employe(text), public.demander_conge(uuid, date, date, text), public.decider_conge(uuid, boolean),
  public.stats_ecole(), public.supprimer_mon_compte(), public.jours_ouvres(date, date),
  public.mon_org(), public.mon_type(), public.est_membre(uuid), public.org_offre(uuid), public.org_employe(uuid),
  public.mon_employe(uuid), public.peut_voir_personne(uuid)
  to authenticated;

-- =====================================================================
-- Excellent HR — mise à jour « Analyse des CV et short-list automatique »
-- À lancer une fois dans Supabase › SQL Editor › New query › Run (on peut le relancer sans risque).
--
-- • La fiche de poste reçoit des critères : compétences recherchées, expérience minimale,
--   niveau de diplôme, langues, taille de la short-list et score minimal.
-- • Chaque CV qui arrive (candidature, ou CV reçu par e-mail et ajouté par le recruteur)
--   est analysé par la base elle-même, aussitôt : score sur 100 et détail par critère.
-- • La short-list de l'offre se recalcule à chaque nouveau CV, à chaque entretien terminé
--   et à chaque changement de critères. Le recruteur peut forcer un candidat dedans ou dehors.
-- L'analyse est une comparaison transparente (mots, années, niveaux) : pas une IA.
-- La décision revient toujours au recruteur.
-- =====================================================================

-- ---------- Fiche de poste : critères d'analyse ----------
alter table public.offres add column if not exists competences text[] not null default '{}';
alter table public.offres add column if not exists experience_min int not null default 0;
alter table public.offres add column if not exists niveau text not null default '';
alter table public.offres add column if not exists langues text[] not null default '{}';
alter table public.offres add column if not exists sl_taille int not null default 5;
alter table public.offres add column if not exists sl_seuil int not null default 50;
do $$ begin
  alter table public.offres add constraint offres_criteres_ok check (
    cardinality(competences) <= 30 and experience_min between 0 and 40
    and niveau in ('', 'Bac', 'Bac+2', 'Bac+3', 'Bac+5', 'Doctorat')
    and cardinality(langues) <= 10 and sl_taille between 1 and 50 and sl_seuil between 0 and 100);
exception when duplicate_object then null; end $$;

-- ---------- Candidatures : analyse, rang, CV reçus hors application ----------
alter table public.candidatures add column if not exists cv jsonb;
alter table public.candidatures alter column user_id drop not null;
alter table public.candidatures add column if not exists externe jsonb;      -- {nom, email, telephone, fichier} pour un CV ajouté par le recruteur
alter table public.candidatures add column if not exists score_cv int;       -- score de l'analyse du CV (0-100)
alter table public.candidatures add column if not exists analyse_cv jsonb;      -- détail de l'analyse
alter table public.candidatures add column if not exists score_global int;   -- CV + entretien (si passé)
alter table public.candidatures add column if not exists rang int;           -- rang dans l'offre (1 = meilleur)
alter table public.candidatures add column if not exists sl_force boolean;   -- null = automatique, true = forcé dedans, false = forcé dehors
do $$ begin
  alter table public.candidatures add constraint candidatures_qui check (user_id is not null or externe is not null);
exception when duplicate_object then null; end $$;
do $$ begin
  alter table public.candidatures add constraint candidatures_externe_ok check (externe is null or (jsonb_typeof(externe) = 'object' and pg_column_size(externe) < 4000));
exception when duplicate_object then null; end $$;

-- ---------- Outils de texte ----------
create or replace function public.norm_txt(t text) returns text
language sql immutable as $$
  select btrim(regexp_replace(
    translate(lower(coalesce(t, '')), 'àâäáãåçéèêëíìîïñóòôöõúùûüýÿœæ’''', 'aaaaaaceeeeiiiinooooouuuuyyoe  '),
    '[^a-z0-9+#]+', ' ', 'g')) $$;

-- Mots vides à ignorer quand on tire les mots-clés d'une description
create or replace function public.mot_vide(w text) returns boolean
language sql immutable as $$
  select length(w) < 4 or w ~ '^[0-9]+$' or w = any (array[
    'avec','pour','dans','sans','sous','vous','nous','leur','leurs','votre','notre','elle','elles','ils','sont','etre','avoir',
    'cette','ces','tout','tous','toute','toutes','plus','moins','tres','bien','aussi','ainsi','afin','selon','entre','chez',
    'poste','profil','recherche','recherchons','recrute','recrutons','candidat','candidate','mission','missions','taches',
    'entreprise','societe','groupe','equipe','travail','travailler','sein','cadre','niveau','annee','annees','experience',
    'experiences','minimum','souhaite','souhaitee','requis','requise','idealement','etc','dont','comme','faire','assurer',
    'participer','contribuer','realiser','gerer','suivre','mettre','place','oeuvre','charge','chargee','sera','serez',
    'devra','devrez','titulaire','diplome','formation','bonne','bonnes','capacite','capacites','connaissance','connaissances',
    'maitrise','sens','esprit','qualites','qualite','service','services','activites','activite','date','lieu','contrat',
    'type','temps','plein','partiel','mois','jours','semaine','heures','ville','afrique','cote','ivoire','abidjan','junior','senior'])
$$;

-- Mots-clés d'une offre : les compétences saisies, sinon les mots les plus présents du titre et de la description
create or replace function public.mots_cles_offre(o public.offres) returns text[]
language sql stable as $$
  select case when cardinality(o.competences) > 0 then o.competences else coalesce((
    select array_agg(w order by n desc, premier, w) from (
      select w, count(*) n, min(pos) premier from (
        select w, pos from regexp_split_to_table(public.norm_txt(o.titre || ' ' || o.titre || ' ' || o.description), ' ') with ordinality as x(w, pos)
      ) m where not public.mot_vide(w) group by w order by count(*) desc, min(pos) limit 12) k), '{}') end $$;

-- Une compétence est-elle dans le texte du CV ? (expression entière, ou au moins 60 % de ses mots, avec racine commune)
create or replace function public.competence_trouvee(p_comp text, p_txt text) returns boolean
language plpgsql immutable as $$
declare c text := public.norm_txt(p_comp); w text; n int := 0; ok int := 0; rac text;
begin
  if c = '' then return false; end if;
  if position(' ' || c || ' ' in ' ' || p_txt || ' ') > 0 then return true; end if;
  for w in select x from regexp_split_to_table(c, ' ') x where length(x) >= 3 or x ~ '[0-9+#]' loop
    n := n + 1;
    rac := case when length(w) > 6 then left(w, length(w) - 2) else w end;
    if p_txt ~ ('(^| )' || regexp_replace(rac, '([+#.])', '\\\1', 'g') || (case when length(w) > 6 then '[a-z]{0,4}' when length(w) >= 4 then '[a-z]{0,3}' else '' end) || '( |$)') then ok := ok + 1; end if;
  end loop;
  return n > 0 and ok::numeric / n >= 0.6;
end $$;

-- Langue ramenée à un nom commun (« English » = « Anglais »…)
create or replace function public.langue_cle(t text) returns text
language sql immutable as $$
  select case
    when s ~ '(anglais|english|angl)' then 'anglais' when s ~ '(francais|french|franc)' then 'francais'
    when s ~ '(espagnol|spanish|espanol)' then 'espagnol' when s ~ '(allemand|german|deutsch)' then 'allemand'
    when s ~ '(arabe|arabic)' then 'arabe' when s ~ '(chinois|chinese|mandarin)' then 'chinois'
    when s ~ '(portugais|portuguese|portugues)' then 'portugais' when s ~ '(italien|italian)' then 'italien'
    else left(s, 5) end
  from (select public.norm_txt(t) s) x $$;

-- Mois d'une date écrite librement (« Août 2026 », « 03/2021 », « 2021 ») ; null si aucune année
create or replace function public.mois_de(t text, p_fin boolean) returns int
language plpgsql immutable as $$
declare s text := public.norm_txt(t); a int; m int;
begin
  if s ~ '(present|aujourd|ce jour|en cours|actuel|now|current|today)' then
    return extract(year from now())::int * 12 + extract(month from now())::int; end if;
  a := substring(s from '(19[5-9][0-9]|20[0-9][0-9])')::int;
  if a is null then return null; end if;
  m := case
    when s ~ '(^| )(janv|jan)' then 1 when s ~ '(^| )(fevr|fev|feb)' then 2 when s ~ '(^| )(mars|mar )' then 3
    when s ~ '(^| )(avr|apr)' then 4 when s ~ '(^| )(mai|may)' then 5 when s ~ '(^| )(juin|jun)' then 6
    when s ~ '(^| )(juil|jul)' then 7 when s ~ '(^| )(aout|aug)' then 8 when s ~ '(^| )(sept|sep)' then 9
    when s ~ '(^| )(oct)' then 10 when s ~ '(^| )(nov)' then 11 when s ~ '(^| )(dec)' then 12
    else null end;
  if m is null then m := substring(s from '(?:^| )(0?[1-9]|1[0-2]) (?:19|20)[0-9][0-9]')::int; end if;
  return a * 12 + coalesce(m, case when p_fin then 12 else 1 end);
end $$;

-- Niveau d'un diplôme écrit librement : 0 Bac, 2 Bac+2, 3 Bac+3, 4 Bac+4, 5 Bac+5, 8 Doctorat ; -1 si rien
create or replace function public.niveau_de(t text) returns int
language sql immutable as $$
  select case
    when s ~ '(doctorat|phd|ph d|these de doctorat|bac 8)' then 8
    when s ~ '(master|ingenieur|mba|dess|dea|msc|m2|bac 5|grande ecole|diplome d etat d architecte|pharmacie|medecine)' then 5
    when s ~ '(maitrise|m1|bac 4)' then 4
    when s ~ '(licence|bachelor|l3|bac 3|lmd)' then 3
    when s ~ '(bts|dut|deug|dts|hnd|bac 2|l2|brevet de technicien superieur)' then 2
    when s ~ '(baccalaureat|(^| )bac( |$)|cap |bep )' then 0
    else -1 end
  from (select replace(public.norm_txt(t), '+', ' ') s) x $$;

create or replace function public.nom_niveau(n int) returns text
language sql immutable as $$
  select case n when 8 then 'Doctorat' when 5 then 'Bac+5' when 4 then 'Bac+4' when 3 then 'Bac+3' when 2 then 'Bac+2' when 0 then 'Bac' else 'non précisé' end $$;

-- ---------- Analyse d'un CV face à une fiche de poste ----------
create or replace function public.analyser_cv(p_cv jsonb, o public.offres, p_verifie boolean default false, p_source text default 'CV joint')
returns jsonb language plpgsql stable as $$
declare
  cv jsonb := coalesce(p_cv, '{}'::jsonb);
  txt text; cles text[]; k text; ok_c text[] := '{}'; ko_c text[] := '{}';
  e jsonb; d int; f int; mois int := 0; lies int := 0; nb_exp int := 0;
  niv int := -1; req int; l text; ok_l text[] := '{}'; ko_l text[] := '{}'; cvl text := '';
  s_c int; s_e int; s_n int; s_l int; total int; forts text[] := '{}'; faibles text[] := '{}'; annees numeric;
begin
  -- tout le texte utile du CV
  txt := public.norm_txt(concat_ws(' ', cv->>'titre', cv->>'resume',
    (select string_agg(x, ' ') from jsonb_array_elements_text(coalesce(cv->'competences', '[]')) x),
    (select string_agg(concat_ws(' ', x->>'logiciel', x->>'detail'), ' ') from jsonb_array_elements(coalesce(cv->'informatique', '[]')) x),
    (select string_agg(concat_ws(' ', x->>'titre', x->>'description'), ' ') from jsonb_array_elements(coalesce(cv->'projets', '[]')) x),
    (select string_agg(concat_ws(' ', x->>'poste', x->>'entreprise', x->>'description', x->>'missions'), ' ') from jsonb_array_elements(coalesce(cv->'experiences', '[]')) x),
    (select string_agg(concat_ws(' ', x->>'diplome', x->>'etablissement', x->>'mention'), ' ') from jsonb_array_elements(coalesce(cv->'cursus', '[]')) x),
    (select string_agg(concat_ws(' ', x->>'intitule', x->>'organisme'), ' ') from jsonb_array_elements(coalesce(cv->'formations', '[]')) x)));

  -- 1. Compétences / mots-clés de la fiche de poste (45 %)
  cles := public.mots_cles_offre(o);
  foreach k in array cles loop
    if public.competence_trouvee(k, txt) then ok_c := ok_c || k; else ko_c := ko_c || k; end if;
  end loop;
  s_c := case when cardinality(cles) = 0 then 70 else round(100.0 * cardinality(ok_c) / cardinality(cles)) end;

  -- 2. Expérience : années cumulées et expériences en lien avec le poste (25 %)
  for e in select * from jsonb_array_elements(coalesce(cv->'experiences', '[]')) loop
    nb_exp := nb_exp + 1;
    d := public.mois_de(e->>'debut', false);
    f := coalesce(public.mois_de(e->>'fin', true), case when d is not null and coalesce(e->>'fin', '') = '' then public.mois_de('present', true) end);
    if d is not null and f is not null and f >= d then mois := mois + least(f - d + 1, 480); end if;
    if exists (select 1 from unnest(cles) c where public.competence_trouvee(c, public.norm_txt(concat_ws(' ', e->>'poste', e->>'description', e->>'missions')))) then lies := lies + 1; end if;
  end loop;
  annees := round(least(mois, 480) / 12.0, 1);
  -- (affichage à la française : 3,5 ans)
  s_e := case
    when o.experience_min = 0 then case when nb_exp > 0 or o.type <> 'Emploi' then 100 else 70 end
    else greatest(10, least(100, round(100 * annees / o.experience_min))) end;
  if nb_exp > 0 and lies = 0 and cardinality(cles) > 0 then s_e := round(s_e * 0.8); end if;

  -- 3. Niveau de diplôme (20 %)
  select coalesce(max(public.niveau_de(concat_ws(' ', x->>'diplome', x->>'mention'))), -1) into niv from jsonb_array_elements(coalesce(cv->'cursus', '[]')) x;
  niv := greatest(niv, public.niveau_de(cv->>'titre'));
  req := case o.niveau when 'Bac' then 0 when 'Bac+2' then 2 when 'Bac+3' then 3 when 'Bac+5' then 5 when 'Doctorat' then 8 else null end;
  s_n := case
    when req is null then case when niv >= 0 then 100 else 70 end
    when niv >= req then 100
    when niv < 0 then 30
    else greatest(20, 100 - 30 * (select count(*) from unnest(array[0, 2, 3, 4, 5, 8]) v where v > niv and v <= req)::int) end;
  if p_verifie then s_n := least(100, s_n + 10); end if;

  -- 4. Langues (10 %)
  select coalesce(string_agg(public.langue_cle(x->>'langue'), ' '), '') into cvl from jsonb_array_elements(coalesce(cv->'langues', '[]')) x;
  foreach l in array o.langues loop
    if position(public.langue_cle(l) in cvl) > 0 or txt ~ ('(^| )' || left(public.norm_txt(l), 5)) then ok_l := ok_l || l; else ko_l := ko_l || l; end if;
  end loop;
  s_l := case when cardinality(o.langues) = 0 then 100 else round(100.0 * cardinality(ok_l) / cardinality(o.langues)) end;

  total := round(0.45 * s_c + 0.25 * s_e + 0.20 * s_n + 0.10 * s_l);
  if txt = '' then total := 0; end if;

  -- points forts / à vérifier, en phrases courtes
  if cardinality(cles) > 0 and s_c >= 70 then forts := forts || format('%s compétence(s) sur %s de la fiche de poste', cardinality(ok_c), cardinality(cles)); end if;
  if o.experience_min > 0 and annees >= o.experience_min then forts := forts || format('%s an(s) d''expérience (minimum demandé : %s)', replace(annees::text, '.', ','), o.experience_min); end if;
  if lies > 0 then forts := forts || format('%s expérience(s) en lien direct avec le poste', lies); end if;
  if req is not null and niv >= req then forts := forts || format('Niveau %s (demandé : %s)', public.nom_niveau(niv), o.niveau); end if;
  if p_verifie then forts := forts || 'Diplôme vérifié par l''école'; end if;
  if cardinality(ko_c) > 0 then faibles := faibles || ('Non trouvé dans le CV : ' || array_to_string(ko_c[1:6], ', ') || case when cardinality(ko_c) > 6 then '…' else '' end); end if;
  if o.experience_min > 0 and annees < o.experience_min then faibles := faibles || format('%s an(s) d''expérience pour %s demandé(s)', replace(annees::text, '.', ','), o.experience_min); end if;
  if req is not null and niv < req then faibles := faibles || format('Niveau %s pour %s demandé', public.nom_niveau(niv), o.niveau); end if;
  if cardinality(ko_l) > 0 then faibles := faibles || ('Langue(s) non mentionnée(s) : ' || array_to_string(ko_l, ', ')); end if;
  if txt = '' then faibles := array['Aucun CV : le candidat a postulé sans CV.']; end if;

  return jsonb_build_object(
    'score', total, 'source', p_source, 'le', now(),
    'competences', jsonb_build_object('score', s_c, 'trouvees', to_jsonb(ok_c), 'manquantes', to_jsonb(ko_c), 'tirees_de_la_description', cardinality(o.competences) = 0),
    'experience', jsonb_build_object('score', s_e, 'annees', annees, 'nombre', nb_exp, 'en_lien', lies, 'minimum', o.experience_min),
    'niveau', jsonb_build_object('score', s_n, 'detecte', public.nom_niveau(niv), 'demande', nullif(o.niveau, ''), 'verifie', p_verifie),
    'langues', jsonb_build_object('score', s_l, 'trouvees', to_jsonb(ok_l), 'manquantes', to_jsonb(ko_l)),
    'forts', to_jsonb(forts), 'faibles', to_jsonb(faibles));
end $$;

-- ---------- Analyse d'une candidature (CV joint, sinon CV du profil) ----------
create or replace function public.analyser_candidature(c public.candidatures) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare o offres; cvj jsonb; src text := 'CV joint à la candidature'; ver boolean := false;
begin
  select * into o from offres where id = c.offre_id;
  cvj := c.cv;
  if cvj is null and c.user_id is not null then
    begin select contenu into cvj from cv where user_id = c.user_id; exception when undefined_table then cvj := null; end;
    src := 'CV du profil';
  end if;
  if c.externe is not null then src := 'CV reçu hors application' || coalesce(' (' || nullif(c.externe->>'fichier', '') || ')', ''); end if;
  if c.user_id is not null then ver := exists (select 1 from diplomes where user_id = c.user_id and statut = 'valide'); end if;
  return public.analyser_cv(cvj, o, ver, case when cvj is null then 'Aucun CV' else src end);
end $$;

-- ---------- Short-list automatique d'une offre ----------
create or replace function public.recalculer_shortlist(p_offre uuid) returns void
language plpgsql security definer set search_path = public as $$
declare o offres; t int;
begin
  select * into o from offres where id = p_offre;
  if o.id is null then return; end if;
  t := greatest(1, (select sum(x) from unnest(o.poids) x));
  -- score global : 60 % CV + 40 % entretien quand l'entretien est passé, sinon le CV seul
  update candidatures c set score_global = case
      when c.scores is not null and cardinality(c.scores) = 4 then
        round(0.6 * coalesce(c.score_cv, 0) + 0.4 * (c.scores[1] * o.poids[1] + c.scores[2] * o.poids[2] + c.scores[3] * o.poids[3] + c.scores[4] * o.poids[4])::numeric / t)
      else coalesce(c.score_cv, 0) end
  where c.offre_id = p_offre;
  update candidatures c set rang = r.rg from (
    select id, row_number() over (order by score_global desc nulls last, cree_le) rg
    from candidatures where offre_id = p_offre and statut <> 'Non retenu(e)') r
  where c.id = r.id;
  update candidatures set rang = null where offre_id = p_offre and statut = 'Non retenu(e)';
  if not o.shortlist_validee then
    update candidatures c set shortlist = coalesce(c.sl_force, c.rang <= o.sl_taille and c.score_global >= o.sl_seuil)
    where c.offre_id = p_offre and c.statut in ('Entretien IA à passer', 'Entretien IA passé');
  end if;
end $$;

-- Avant enregistrement : analyse du CV dès qu'il arrive (ou change)
create or replace function public.trg_analyse_candidature() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  new.analyse_cv := public.analyser_candidature(new);
  new.score_cv := (new.analyse_cv->>'score')::int;
  return new;
end $$;
drop trigger if exists analyse_candidature on public.candidatures;
create trigger analyse_candidature before insert or update of cv, externe on public.candidatures
  for each row execute function public.trg_analyse_candidature();

-- Après chaque arrivée / entretien / décision : la short-list se met à jour
create or replace function public.trg_shortlist_candidature() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if pg_trigger_depth() > 1 then return null; end if;
  perform public.recalculer_shortlist(coalesce(new.offre_id, old.offre_id));
  return null;
end $$;
drop trigger if exists shortlist_candidature on public.candidatures;
create trigger shortlist_candidature after insert or delete or update of score_cv, scores, statut, sl_force on public.candidatures
  for each row execute function public.trg_shortlist_candidature();

-- Critères de l'offre modifiés : on réanalyse tous ses CV, puis la short-list
create or replace function public.trg_criteres_offre() returns trigger
language plpgsql security definer set search_path = public as $$
declare c candidatures;
begin
  if pg_trigger_depth() > 1 then return null; end if;
  if (new.titre, new.description, new.competences, new.experience_min, new.niveau, new.langues, new.type)
     is distinct from (old.titre, old.description, old.competences, old.experience_min, old.niveau, old.langues, old.type) then
    for c in select * from candidatures where offre_id = new.id loop
      update candidatures set analyse_cv = public.analyser_candidature(c), score_cv = (public.analyser_candidature(c)->>'score')::int where id = c.id;
    end loop;
  end if;
  perform public.recalculer_shortlist(new.id);
  return null;
end $$;
drop trigger if exists criteres_offre on public.offres;
create trigger criteres_offre after update on public.offres
  for each row execute function public.trg_criteres_offre();

-- Le candidat met à jour son CV : ses candidatures sans CV joint sont réanalysées
create or replace function public.trg_cv_profil() returns trigger
language plpgsql security definer set search_path = public as $$
declare c candidatures; a jsonb;
begin
  for c in select * from candidatures where user_id = new.user_id and cv is null and statut in ('Entretien IA à passer', 'Entretien IA passé') loop
    a := public.analyser_candidature(c);
    update candidatures set analyse_cv = a, score_cv = (a->>'score')::int where id = c.id;
  end loop;
  return null;
end $$;
do $$ begin
  drop trigger if exists cv_profil on public.cv;
  create trigger cv_profil after insert or update of contenu on public.cv for each row execute function public.trg_cv_profil();
exception when undefined_table then null; end $$;

-- ---------- Le recruteur force un candidat dans / hors de la short-list ----------
create or replace function public.basculer_shortlist(p_cand uuid)
returns jsonb language plpgsql security definer set search_path = public as $$
declare o uuid;
begin
  select offre_id into o from candidatures where id = p_cand;
  perform public.verifier_recruteur(o);
  if (select shortlist_validee from offres where id = o) then raise exception 'La short-list est déjà validée.' using errcode = 'P0001'; end if;
  update candidatures set sl_force = not shortlist, maj = now() where id = p_cand and statut in ('Entretien IA à passer', 'Entretien IA passé');
  if not found then raise exception 'Ce candidat ne peut plus être présélectionné.' using errcode = 'P0001'; end if;
  return '{}'::jsonb;
end $$;

-- Revenir au choix automatique pour ce candidat
create or replace function public.shortlist_auto(p_cand uuid)
returns jsonb language plpgsql security definer set search_path = public as $$
declare o uuid;
begin
  select offre_id into o from candidatures where id = p_cand;
  perform public.verifier_recruteur(o);
  update candidatures set sl_force = null, maj = now() where id = p_cand;
  return '{}'::jsonb;
end $$;

create or replace function public.valider_shortlist(p_offre uuid)
returns jsonb language plpgsql security definer set search_path = public as $$
declare n int;
begin
  perform public.verifier_recruteur(p_offre);
  update candidatures set statut = 'Présélectionné(e)', maj = now()
    where offre_id = p_offre and shortlist and statut in ('Entretien IA à passer', 'Entretien IA passé');
  get diagnostics n = row_count;
  if n = 0 then raise exception 'La short-list est vide.' using errcode = 'P0001'; end if;
  update offres set shortlist_validee = true where id = p_offre;
  return jsonb_build_object('nombre', n);
end $$;

-- ---------- CV reçu hors application (e-mail, papier scanné en texte…) ----------
create or replace function public.ajouter_cv_externe(p_offre uuid, p_nom text, p_email text, p_telephone text, p_cv jsonb, p_fichier text default '')
returns jsonb language plpgsql security definer set search_path = public as $$
declare c uuid;
begin
  perform public.verifier_recruteur(p_offre);
  if length(btrim(coalesce(p_nom, ''))) < 2 then raise exception 'Indiquez le nom du candidat.' using errcode = 'P0001'; end if;
  if p_cv is null or jsonb_typeof(p_cv) <> 'object' or pg_column_size(p_cv) >= 120000 then raise exception 'CV illisible ou trop volumineux.' using errcode = 'P0001'; end if;
  insert into candidatures (offre_id, user_id, cv, externe)
  values (p_offre, null, p_cv, jsonb_build_object('nom', left(btrim(p_nom), 160), 'email', left(coalesce(btrim(p_email), ''), 160),
          'telephone', left(coalesce(btrim(p_telephone), ''), 40), 'fichier', left(coalesce(btrim(p_fichier), ''), 160)))
  returning id into c;
  return jsonb_build_object('id', c, 'score', (select score_cv from candidatures where id = c), 'shortlist', (select shortlist from candidatures where id = c));
end $$;

-- Embauche : le nom d'un candidat externe vient de sa fiche
create or replace function public.embaucher(p_cand uuid, p_poste text, p_contrat text, p_fin date, p_service text)
returns jsonb language plpgsql security definer set search_path = public as $$
declare c candidatures; o offres; nm text; e uuid;
begin
  select * into c from candidatures where id = p_cand;
  if c.id is null then raise exception 'Candidature introuvable.' using errcode = 'P0001'; end if;
  perform public.verifier_recruteur(c.offre_id);
  if exists (select 1 from employes where candidature_id = c.id) then raise exception 'Cette personne a déjà été ajoutée au personnel.' using errcode = 'P0001'; end if;
  select * into o from offres where id = c.offre_id;
  if c.user_id is not null then select btrim(prenoms || ' ' || nom) into nm from profils where id = c.user_id; else nm := c.externe->>'nom'; end if;
  insert into employes (org_id, user_id, nom, poste, service, contrat, fin, candidature_id)
    values (o.org_id, c.user_id, coalesce(nullif(nm, ''), 'Nouveau salarié'), coalesce(nullif(btrim(p_poste), ''), o.titre),
            coalesce(btrim(p_service), ''), coalesce(p_contrat, 'CDD'), p_fin, c.id)
    returning id into e;
  update candidatures set statut = 'Retenu(e)', maj = now() where id = c.id;
  return jsonb_build_object('employe', e);
end $$;

-- ---------- Droits ----------
grant insert (org_id, titre, ville, type, secteur, description, limite, competences, experience_min, niveau, langues, sl_taille, sl_seuil) on public.offres to authenticated;
grant update (titre, ville, type, secteur, description, limite, statut, poids, competences, experience_min, niveau, langues, sl_taille, sl_seuil) on public.offres to authenticated;
revoke execute on function public.analyser_cv(jsonb, public.offres, boolean, text), public.analyser_candidature(public.candidatures),
  public.recalculer_shortlist(uuid), public.trg_analyse_candidature(), public.trg_shortlist_candidature(), public.trg_criteres_offre(), public.trg_cv_profil()
  from anon, public, authenticated;
revoke execute on function public.shortlist_auto(uuid), public.ajouter_cv_externe(uuid, text, text, text, jsonb, text),
  public.basculer_shortlist(uuid), public.valider_shortlist(uuid), public.embaucher(uuid, text, text, date, text) from anon, public;
grant execute on function public.shortlist_auto(uuid), public.ajouter_cv_externe(uuid, text, text, text, jsonb, text),
  public.basculer_shortlist(uuid), public.valider_shortlist(uuid), public.embaucher(uuid, text, text, date, text) to authenticated;

-- ---------- Analyse des candidatures déjà reçues ----------
do $$ declare c public.candidatures; a jsonb; o uuid; begin
  for c in select * from public.candidatures where analyse_cv is null loop
    a := public.analyser_candidature(c);
    update public.candidatures set analyse_cv = a, score_cv = (a->>'score')::int where id = c.id;
  end loop;
  for o in select id from public.offres loop perform public.recalculer_shortlist(o); end loop;
end $$;

-- =====================================================================
-- Excellent HR — mise à jour « Application complète »
-- À lancer une fois dans Supabase › SQL Editor › New query › Run (on peut le relancer sans risque).
-- Prérequis : schema.sql et mise-a-jour-analyse-cv.sql déjà lancés.
--
-- • Notifications (cloche) envoyées automatiquement par la base à chaque événement utile.
-- • Messagerie recruteur ↔ candidat, une conversation par candidature.
-- • Rendez-vous d'entretien : le recruteur propose des créneaux, le candidat en choisit un.
-- • Documents du salarié (contrat, bulletins de paie…) déposés par les RH, visibles par le salarié.
-- • Consentement aux conditions d'utilisation, export de ses données personnelles.
-- • Espace administrateur : statistiques, comptes, organisations, blocage en cas d'abus.
-- • Préparation de la notation des entretiens par une vraie IA (fonction Supabase « noter-entretien »).
-- =====================================================================
set client_min_messages = warning;

-- ---------- Colonnes ajoutées ----------
alter table public.profils add column if not exists cgu_le timestamptz;                    -- conditions acceptées le
alter table public.profils add column if not exists bloque boolean not null default false; -- compte bloqué par l'administrateur
alter table public.organisations add column if not exists suspendue boolean not null default false;
alter table public.employes add column if not exists debut date;                           -- date d'entrée
alter table public.employes add column if not exists salaire numeric(12, 0) check (salaire is null or salaire >= 0);
alter table public.candidatures add column if not exists ia_reelle boolean not null default false; -- noté par une vraie IA
grant insert (org_id, nom, poste, service, contrat, fin, solde, debut, salaire) on public.employes to authenticated;
grant update (nom, poste, service, contrat, fin, solde, debut, salaire) on public.employes to authenticated;

-- Le formulaire d'inscription transmet « cgu » quand la case est cochée : on garde la date d'acceptation.
create or replace function public.nouvel_utilisateur() returns trigger
language plpgsql security definer set search_path = public as $$
declare m jsonb := coalesce(new.raw_user_meta_data, '{}');
begin
  insert into profils (id, type, nom, prenoms, telephone, cgu_le)
  values (new.id,
          case when m->>'type' in ('candidat', 'entreprise', 'ecole') then m->>'type' else 'candidat' end,
          left(coalesce(m->>'nom', m->>'family_name', ''), 80),
          left(coalesce(m->>'prenoms', m->>'given_name', ''), 120),
          left(coalesce(m->>'telephone', ''), 30),
          case when coalesce(m->>'cgu', '') <> '' then now() end)
  on conflict (id) do nothing;
  return new;
end $$;

create or replace function public.accepter_cgu()
returns jsonb language plpgsql security definer set search_path = public as $$
begin
  update profils set cgu_le = now() where id = auth.uid();
  return '{}'::jsonb;
end $$;

-- ---------- Administrateurs ----------
-- Pour devenir administrateur (une seule fois, dans le SQL Editor) :
--   insert into public.admins (user_id) select id from auth.users where email = 'votre@adresse.ci';
create table if not exists public.admins (
  user_id   uuid primary key references auth.users (id) on delete cascade,
  ajoute_le timestamptz not null default now()
);
alter table public.admins enable row level security;
revoke all on public.admins from anon, authenticated;

create or replace function public.est_admin() returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from admins where user_id = auth.uid()) $$;

create or replace function public.org_suspendue(p_org uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select coalesce((select suspendue from organisations where id = p_org), false) $$;

-- Refuse l'action si le compte est bloqué (appelé par les fonctions qui écrivent).
create or replace function public.verifier_actif() returns void
language plpgsql stable security definer set search_path = public as $$
begin
  if auth.uid() is null then raise exception 'Connectez-vous d''abord.' using errcode = 'P0001'; end if;
  if exists (select 1 from profils where id = auth.uid() and bloque) then
    raise exception 'Votre compte est suspendu. Contactez l''administrateur d''Excellent HR.' using errcode = 'P0001'; end if;
end $$;

-- Les offres d'une organisation suspendue ne sont plus visibles du public ; un compte bloqué ne publie plus.
drop policy if exists offre_lecture on public.offres;
create policy offre_lecture on public.offres for select to authenticated
  using ((statut = 'ouverte' and not public.org_suspendue(org_id)) or public.est_membre(org_id) or public.est_admin());
drop policy if exists offre_ajout on public.offres;
create policy offre_ajout on public.offres for insert to authenticated
  with check (public.est_membre(org_id) and public.mon_type() = 'entreprise' and shortlist_validee = false
              and not public.org_suspendue(org_id)
              and not exists (select 1 from public.profils where id = auth.uid() and bloque));

-- Postuler : refusé si le compte est bloqué ou l'entreprise suspendue.
create or replace function public.postuler(p_offre uuid, p_cv jsonb default null)
returns jsonb language plpgsql security definer set search_path = public as $$
declare c uuid;
begin
  perform public.verifier_actif();
  if public.mon_type() is distinct from 'candidat' then raise exception 'Seuls les comptes candidat peuvent postuler.' using errcode = 'P0001'; end if;
  if not exists (select 1 from offres where id = p_offre and statut = 'ouverte' and not public.org_suspendue(org_id)) then
    raise exception 'Cette offre n''est plus ouverte.' using errcode = 'P0001'; end if;
  if exists (select 1 from candidatures where offre_id = p_offre and user_id = auth.uid()) then
    raise exception 'Vous avez déjà postulé à cette offre.' using errcode = 'P0001'; end if;
  if p_cv is not null and (jsonb_typeof(p_cv) <> 'object' or pg_column_size(p_cv) >= 120000) then
    raise exception 'Le CV joint est trop volumineux.' using errcode = 'P0001'; end if;
  insert into candidatures (offre_id, user_id, cv) values (p_offre, auth.uid(), p_cv) returning id into c;
  return jsonb_build_object('id', c);
end $$;

-- ---------- Notifications ----------
create table if not exists public.notifications (
  id       uuid primary key default gen_random_uuid(),
  user_id  uuid not null references auth.users (id) on delete cascade,
  titre    text not null check (length(titre) <= 120),
  texte    text not null default '' check (length(texte) <= 400),
  page     text not null default '' check (length(page) <= 30),   -- écran à ouvrir
  cle      text not null default '' check (length(cle) <= 60),    -- identifiant (offre, candidature…)
  lu       boolean not null default false,
  cree_le  timestamptz not null default now()
);
create index if not exists notifications_user on public.notifications (user_id, cree_le desc);
alter table public.notifications enable row level security;
revoke all on public.notifications from anon;
revoke insert, update, delete on public.notifications from authenticated;
grant select on public.notifications to authenticated;
drop policy if exists notif_lecture on public.notifications;
create policy notif_lecture on public.notifications for select to authenticated using (user_id = auth.uid());

-- Fonctions internes (non accessibles depuis l'application) : écrire une notification.
create or replace function public.notifier(p_user uuid, p_titre text, p_texte text, p_page text, p_cle text default '')
returns void language plpgsql security definer set search_path = public as $$
begin
  if p_user is null or p_user = auth.uid() then return; end if;
  insert into notifications (user_id, titre, texte, page, cle)
  values (p_user, left(p_titre, 120), left(coalesce(p_texte, ''), 400), left(coalesce(p_page, ''), 30), left(coalesce(p_cle, ''), 60));
  -- on garde les 200 dernières par personne
  delete from notifications where user_id = p_user and id in
    (select id from notifications where user_id = p_user order by cree_le desc offset 200);
end $$;
create or replace function public.notifier_org(p_org uuid, p_titre text, p_texte text, p_page text, p_cle text default '')
returns void language plpgsql security definer set search_path = public as $$
declare u uuid;
begin
  for u in select id from profils where org_id = p_org and id is distinct from auth.uid() loop
    perform public.notifier(u, p_titre, p_texte, p_page, p_cle);
  end loop;
end $$;
revoke execute on function public.notifier(uuid, text, text, text, text), public.notifier_org(uuid, text, text, text, text) from public, anon, authenticated;

create or replace function public.notifs_lues(p_id uuid default null)
returns jsonb language plpgsql security definer set search_path = public as $$
begin
  update notifications set lu = true where user_id = auth.uid() and not lu and (p_id is null or id = p_id);
  return '{}'::jsonb;
end $$;

create or replace function public.nom_de(p_user uuid) returns text
language sql stable security definer set search_path = public as $$
  select coalesce(nullif(btrim(prenoms || ' ' || nom), ''), 'Un utilisateur') from profils where id = p_user $$;

-- Candidatures : nouvelle candidature, entretien terminé, décision du recruteur
create or replace function public.trg_notif_candidature() returns trigger
language plpgsql security definer set search_path = public as $$
declare o offres; ent text;
begin
  select * into o from offres where id = new.offre_id;
  select nom into ent from organisations where id = o.org_id;
  if tg_op = 'INSERT' then
    if new.user_id is not null then
      perform public.notifier_org(o.org_id, 'Nouvelle candidature', public.nom_de(new.user_id) || ' — ' || o.titre, 'recruteur', o.id::text);
    end if;
    return new;
  end if;
  if new.statut is distinct from old.statut then
    if new.statut = 'Entretien IA passé' and new.user_id is not null then
      perform public.notifier_org(o.org_id, 'Entretien terminé', public.nom_de(new.user_id) || ' a terminé l''entretien — ' || o.titre, 'recruteur', o.id::text);
    elsif new.user_id is not null and new.statut in ('Présélectionné(e)', 'Retenu(e)', 'Non retenu(e)') then
      perform public.notifier(new.user_id,
        case new.statut when 'Présélectionné(e)' then 'Vous êtes présélectionné(e)' when 'Retenu(e)' then 'Félicitations, vous êtes retenu(e)' else 'Candidature non retenue' end,
        o.titre || ' — ' || coalesce(ent, ''), 'candidat', new.id::text);
    end if;
  end if;
  return new;
end $$;
drop trigger if exists notif_candidature on public.candidatures;
create trigger notif_candidature after insert or update of statut on public.candidatures
  for each row execute function public.trg_notif_candidature();

-- Diplômes : à vérifier (école), décision (candidat)
create or replace function public.trg_notif_diplome() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if tg_op = 'INSERT' then
    perform public.notifier_org(new.ecole_id, 'Diplôme à vérifier', public.nom_de(new.user_id) || ' — ' || new.intitule, 'ecole', new.id::text);
  elsif new.statut is distinct from old.statut and new.statut in ('valide', 'refuse') then
    perform public.notifier(new.user_id, case when new.statut = 'valide' then 'Diplôme vérifié par votre école' else 'Diplôme non reconnu par l''école' end,
      new.intitule, 'candidat', new.id::text);
  end if;
  return new;
end $$;
drop trigger if exists notif_diplome on public.diplomes;
create trigger notif_diplome after insert or update of statut on public.diplomes
  for each row execute function public.trg_notif_diplome();

-- Congés : demande (RH), décision (salarié)
create or replace function public.trg_notif_conge() returns trigger
language plpgsql security definer set search_path = public as $$
declare e employes;
begin
  select * into e from employes where id = new.employe_id;
  if tg_op = 'INSERT' then
    perform public.notifier_org(e.org_id, 'Demande de congé', e.nom || ' : ' || new.jours || ' j du ' || to_char(new.du, 'DD/MM/YYYY'), 'rh', new.id::text);
  elsif new.statut is distinct from old.statut and new.statut in ('Validé', 'Refusé') then
    perform public.notifier(e.user_id, 'Congé ' || lower(new.statut), 'Du ' || to_char(new.du, 'DD/MM/YYYY') || ' au ' || to_char(new.au, 'DD/MM/YYYY'), 'employe', new.id::text);
  end if;
  return new;
end $$;
drop trigger if exists notif_conge on public.conges;
create trigger notif_conge after insert or update of statut on public.conges
  for each row execute function public.trg_notif_conge();

-- ---------- Accès à une candidature (pour les messages et rendez-vous) ----------
-- 'candidat' si c'est ma candidature, 'entreprise' si elle est arrivée chez mon entreprise, sinon null.
create or replace function public.acces_candidature(p_cand uuid) returns text
language sql stable security definer set search_path = public as $$
  select case when c.user_id = auth.uid() then 'candidat'
              when public.mon_type() = 'entreprise' and public.est_membre(o.org_id) then 'entreprise' end
  from candidatures c join offres o on o.id = c.offre_id where c.id = p_cand $$;

-- ---------- Messagerie ----------
create table if not exists public.messages (
  id              uuid primary key default gen_random_uuid(),
  candidature_id  uuid not null references public.candidatures (id) on delete cascade,
  auteur          uuid references auth.users (id) on delete set null,
  cote            text not null check (cote in ('candidat', 'entreprise')),
  texte           text not null check (length(btrim(texte)) between 1 and 2000),
  lu              boolean not null default false,
  cree_le         timestamptz not null default now()
);
create index if not exists messages_cand on public.messages (candidature_id, cree_le);
alter table public.messages enable row level security;
revoke all on public.messages from anon;
revoke insert, update, delete on public.messages from authenticated;
grant select on public.messages to authenticated;
drop policy if exists message_lecture on public.messages;
create policy message_lecture on public.messages for select to authenticated
  using (public.acces_candidature(candidature_id) is not null);

create or replace function public.envoyer_message(p_cand uuid, p_texte text)
returns jsonb language plpgsql security definer set search_path = public as $$
declare v_cote text := public.acces_candidature(p_cand); c candidatures; o offres; m uuid;
begin
  perform public.verifier_actif();
  if v_cote is null then raise exception 'Conversation introuvable.' using errcode = 'P0001'; end if;
  select * into c from candidatures where id = p_cand;
  if c.user_id is null then raise exception 'Ce candidat n''a pas de compte Excellent HR : contactez-le par e-mail ou par téléphone.' using errcode = 'P0001'; end if;
  p_texte := btrim(coalesce(p_texte, ''));
  if length(p_texte) < 1 then raise exception 'Écrivez votre message.' using errcode = 'P0001'; end if;
  if length(p_texte) > 2000 then raise exception 'Message trop long (2 000 caractères au plus).' using errcode = 'P0001'; end if;
  insert into messages (candidature_id, auteur, cote, texte) values (p_cand, auth.uid(), v_cote, p_texte) returning id into m;
  select * into o from offres where id = c.offre_id;
  if v_cote = 'entreprise' then
    perform public.notifier(c.user_id, 'Nouveau message de ' || (select nom from organisations where id = o.org_id), left(p_texte, 140), 'messages', p_cand::text);
  else
    perform public.notifier_org(o.org_id, 'Message de ' || public.nom_de(c.user_id), o.titre || ' : ' || left(p_texte, 120), 'messages', p_cand::text);
  end if;
  return jsonb_build_object('id', m);
end $$;

create or replace function public.messages_lus(p_cand uuid)
returns jsonb language plpgsql security definer set search_path = public as $$
declare v_cote text := public.acces_candidature(p_cand);
begin
  if v_cote is null then return '{}'::jsonb; end if;
  update messages m set lu = true where m.candidature_id = p_cand and m.cote <> v_cote and not m.lu;
  update notifications set lu = true where user_id = auth.uid() and page = 'messages' and cle = p_cand::text and not lu;
  return '{}'::jsonb;
end $$;

-- Liste des conversations : pour un candidat, toutes ses candidatures (sauf retirées) ;
-- pour une entreprise, les candidatures de ses offres qui ont au moins un message.
create or replace function public.mes_conversations()
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare t text := public.mon_type(); r jsonb;
begin
  if auth.uid() is null then raise exception 'Connectez-vous d''abord.' using errcode = 'P0001'; end if;
  select coalesce(jsonb_agg(x order by x->>'dernier' desc nulls last), '[]'::jsonb) into r from (
    select jsonb_build_object(
      'candidature', c.id, 'offre', o.titre, 'entreprise', og.nom, 'statut', c.statut,
      'candidat', case when c.user_id is null then coalesce(c.externe->>'nom', 'Candidat') else public.nom_de(c.user_id) end,
      'avec_compte', c.user_id is not null,
      'dernier', (select max(cree_le) from messages m where m.candidature_id = c.id),
      'apercu', (select left(texte, 90) from messages m where m.candidature_id = c.id order by cree_le desc limit 1),
      'non_lus', (select count(*) from messages m where m.candidature_id = c.id and not m.lu
                  and m.cote = case when c.user_id = auth.uid() then 'entreprise' else 'candidat' end)) x
    from candidatures c join offres o on o.id = c.offre_id join organisations og on og.id = o.org_id
    where (t = 'candidat' and c.user_id = auth.uid())
       or (t = 'entreprise' and public.est_membre(o.org_id) and exists (select 1 from messages m where m.candidature_id = c.id))
  ) s;
  return r;
end $$;

-- ---------- Rendez-vous d'entretien ----------
create table if not exists public.rdv (
  id              uuid primary key default gen_random_uuid(),
  candidature_id  uuid not null references public.candidatures (id) on delete cascade,
  debut           timestamptz not null,
  duree           int not null default 30 check (duree between 10 and 480),
  mode            text not null default 'Présentiel' check (mode in ('Présentiel', 'Visio', 'Téléphone')),
  lieu            text not null default '' check (length(lieu) <= 300),
  statut          text not null default 'proposé' check (statut in ('proposé', 'confirmé', 'annulé')),
  cree_le         timestamptz not null default now()
);
create index if not exists rdv_cand on public.rdv (candidature_id, debut);
alter table public.rdv enable row level security;
revoke all on public.rdv from anon;
revoke insert, update, delete on public.rdv from authenticated;
grant select on public.rdv to authenticated;
drop policy if exists rdv_lecture on public.rdv;
create policy rdv_lecture on public.rdv for select to authenticated using (public.acces_candidature(candidature_id) is not null);

-- p_creneaux : liste de dates-heures, ex. ["2026-12-10T09:00:00+00:00", "2026-12-11T14:30:00+00:00"]
create or replace function public.proposer_rdv(p_cand uuid, p_creneaux jsonb, p_duree int default 30, p_mode text default 'Présentiel', p_lieu text default '')
returns jsonb language plpgsql security definer set search_path = public as $$
declare c candidatures; o offres; d timestamptz; n int := 0; premier timestamptz;
begin
  perform public.verifier_actif();
  if public.acces_candidature(p_cand) is distinct from 'entreprise' then raise exception 'Vous n''avez pas accès à cette candidature.' using errcode = 'P0001'; end if;
  select * into c from candidatures where id = p_cand;
  select * into o from offres where id = c.offre_id;
  if c.statut = 'Non retenu(e)' then raise exception 'Cette candidature n''a pas été retenue.' using errcode = 'P0001'; end if;
  if p_creneaux is null or jsonb_typeof(p_creneaux) <> 'array' or jsonb_array_length(p_creneaux) not between 1 and 5 then
    raise exception 'Proposez entre 1 et 5 créneaux.' using errcode = 'P0001'; end if;
  if c.user_id is null and jsonb_array_length(p_creneaux) > 1 then
    raise exception 'Ce candidat n''a pas de compte : fixez un seul créneau convenu avec lui.' using errcode = 'P0001'; end if;
  if p_mode not in ('Présentiel', 'Visio', 'Téléphone') then p_mode := 'Présentiel'; end if;
  update rdv set statut = 'annulé' where candidature_id = p_cand and statut = 'proposé';
  for d in select (x #>> '{}')::timestamptz from jsonb_array_elements(p_creneaux) x loop
    if d < now() then raise exception 'Un des créneaux est déjà passé.' using errcode = 'P0001'; end if;
    insert into rdv (candidature_id, debut, duree, mode, lieu, statut)
    values (p_cand, d, greatest(10, least(480, coalesce(p_duree, 30))), p_mode, left(btrim(coalesce(p_lieu, '')), 300),
            case when c.user_id is null then 'confirmé' else 'proposé' end);
    n := n + 1; premier := least(coalesce(premier, d), d);
  end loop;
  if c.user_id is not null then
    perform public.notifier(c.user_id, 'Entretien : choisissez un créneau',
      (select nom from organisations where id = o.org_id) || ' vous propose ' || n || ' créneau(x) pour « ' || o.titre || ' ».', 'candidat', p_cand::text);
  end if;
  return jsonb_build_object('nombre', n);
end $$;

create or replace function public.choisir_rdv(p_rdv uuid)
returns jsonb language plpgsql security definer set search_path = public as $$
declare r rdv; c candidatures; o offres;
begin
  perform public.verifier_actif();
  select * into r from rdv where id = p_rdv for update;
  if r.id is null or public.acces_candidature(r.candidature_id) is distinct from 'candidat' then raise exception 'Rendez-vous introuvable.' using errcode = 'P0001'; end if;
  if r.statut <> 'proposé' then raise exception 'Ce créneau n''est plus disponible.' using errcode = 'P0001'; end if;
  if r.debut < now() then raise exception 'Ce créneau est déjà passé.' using errcode = 'P0001'; end if;
  update rdv set statut = 'annulé' where candidature_id = r.candidature_id and statut in ('proposé', 'confirmé') and id <> r.id;
  update rdv set statut = 'confirmé' where id = r.id;
  select * into c from candidatures where id = r.candidature_id;
  select * into o from offres where id = c.offre_id;
  perform public.notifier_org(o.org_id, 'Rendez-vous confirmé',
    public.nom_de(c.user_id) || ' — ' || to_char(r.debut at time zone 'Africa/Abidjan', 'DD/MM/YYYY à HH24:MI') || ' — ' || o.titre, 'recruteur', o.id::text);
  return '{}'::jsonb;
end $$;

create or replace function public.annuler_rdv(p_rdv uuid)
returns jsonb language plpgsql security definer set search_path = public as $$
declare r rdv; v_cote text; c candidatures; o offres;
begin
  perform public.verifier_actif();
  select * into r from rdv where id = p_rdv for update;
  v_cote := public.acces_candidature(r.candidature_id);
  if r.id is null or v_cote is null then raise exception 'Rendez-vous introuvable.' using errcode = 'P0001'; end if;
  if r.statut = 'annulé' then return '{}'::jsonb; end if;
  update rdv set statut = 'annulé' where id = r.id;
  select * into c from candidatures where id = r.candidature_id;
  select * into o from offres where id = c.offre_id;
  if r.statut = 'confirmé' then
    if v_cote = 'entreprise' then
      perform public.notifier(c.user_id, 'Rendez-vous annulé', to_char(r.debut at time zone 'Africa/Abidjan', 'DD/MM/YYYY à HH24:MI') || ' — ' || o.titre, 'candidat', c.id::text);
    else
      perform public.notifier_org(o.org_id, 'Rendez-vous annulé par le candidat', public.nom_de(c.user_id) || ' — ' || o.titre, 'recruteur', o.id::text);
    end if;
  end if;
  return '{}'::jsonb;
end $$;

-- ---------- Documents du salarié ----------
create table if not exists public.documents (
  id               uuid primary key default gen_random_uuid(),
  employe_id       uuid not null references public.employes (id) on delete cascade,
  nom              text not null check (length(btrim(nom)) between 1 and 160),
  type             text not null default '' check (length(type) <= 100),
  categorie        text not null default 'Autre' check (categorie in ('Contrat', 'Bulletin de paie', 'Attestation', 'Pièce d''identité', 'Diplôme', 'Justificatif', 'Autre')),
  taille           int not null check (taille between 1 and 2100000),
  contenu          text not null check (length(contenu) <= 2900000),   -- fichier encodé (base64), 2 Mo au plus
  visible_salarie  boolean not null default true,
  ajoute_par       uuid references auth.users (id) on delete set null,
  cree_le          timestamptz not null default now()
);
create index if not exists documents_emp on public.documents (employe_id, cree_le desc);
alter table public.documents enable row level security;
revoke all on public.documents from anon;
revoke insert, update on public.documents from authenticated;
grant select, delete on public.documents to authenticated;
drop policy if exists document_lecture on public.documents;
create policy document_lecture on public.documents for select to authenticated
  using ((public.mon_type() = 'entreprise' and public.est_membre(public.org_employe(employe_id)))
         or (public.mon_employe(employe_id) and visible_salarie));
drop policy if exists document_retrait on public.documents;
create policy document_retrait on public.documents for delete to authenticated
  using (public.mon_type() = 'entreprise' and public.est_membre(public.org_employe(employe_id)));

create or replace function public.ajouter_document(p_employe uuid, p_nom text, p_type text, p_categorie text, p_contenu text, p_visible boolean default true)
returns jsonb language plpgsql security definer set search_path = public as $$
declare e employes; rh boolean; d uuid; t int;
begin
  perform public.verifier_actif();
  select * into e from employes where id = p_employe;
  if e.id is null then raise exception 'Salarié introuvable.' using errcode = 'P0001'; end if;
  rh := public.mon_type() = 'entreprise' and public.est_membre(e.org_id);
  if not rh and e.user_id is distinct from auth.uid() then raise exception 'Vous n''avez pas accès à ce dossier.' using errcode = 'P0001'; end if;
  if p_contenu is null or length(p_contenu) < 4 then raise exception 'Fichier vide.' using errcode = 'P0001'; end if;
  t := (length(p_contenu) * 3) / 4;
  if length(p_contenu) > 2900000 then raise exception 'Fichier trop lourd : 2 Mo au plus.' using errcode = 'P0001'; end if;
  if p_categorie not in ('Contrat', 'Bulletin de paie', 'Attestation', 'Pièce d''identité', 'Diplôme', 'Justificatif', 'Autre') then p_categorie := 'Autre'; end if;
  insert into documents (employe_id, nom, type, categorie, taille, contenu, visible_salarie, ajoute_par)
  values (e.id, left(btrim(coalesce(p_nom, 'document')), 160), left(coalesce(p_type, ''), 100), p_categorie, greatest(1, least(2100000, t)), p_contenu,
          case when rh then coalesce(p_visible, true) else true end, auth.uid())
  returning id into d;
  if rh and coalesce(p_visible, true) then
    perform public.notifier(e.user_id, 'Nouveau document : ' || p_categorie, left(btrim(p_nom), 140), 'employe', d::text);
  elsif not rh then
    perform public.notifier_org(e.org_id, 'Document déposé par ' || e.nom, p_categorie || ' — ' || left(btrim(p_nom), 120), 'rh', e.id::text);
  end if;
  return jsonb_build_object('id', d);
end $$;

-- ---------- Export de mes données (droit d'accès) ----------
create or replace function public.exporter_mes_donnees()
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare u uuid := auth.uid();
begin
  if u is null then raise exception 'Connectez-vous d''abord.' using errcode = 'P0001'; end if;
  return jsonb_build_object(
    'exporte_le', now(),
    'compte', (select jsonb_build_object('id', id, 'email', email) from auth.users where id = u),
    'profil', (select to_jsonb(p) from profils p where id = u),
    'cv', (select to_jsonb(c) from cv c where user_id = u),
    'diplomes', coalesce((select jsonb_agg(to_jsonb(d)) from diplomes d where user_id = u), '[]'),
    'candidatures', coalesce((select jsonb_agg(to_jsonb(c) - 'sl_force' - 'rang') from candidatures c where user_id = u), '[]'),
    'messages', coalesce((select jsonb_agg(jsonb_build_object('candidature', m.candidature_id, 'cote', m.cote, 'texte', m.texte, 'le', m.cree_le) order by m.cree_le)
                          from messages m join candidatures c on c.id = m.candidature_id where c.user_id = u), '[]'),
    'rendez_vous', coalesce((select jsonb_agg(to_jsonb(r)) from rdv r join candidatures c on c.id = r.candidature_id where c.user_id = u), '[]'),
    'fiches_salarie', coalesce((select jsonb_agg(to_jsonb(e) - 'code') from employes e where user_id = u), '[]'),
    'conges', coalesce((select jsonb_agg(to_jsonb(g)) from conges g join employes e on e.id = g.employe_id where e.user_id = u), '[]'),
    'documents', coalesce((select jsonb_agg(jsonb_build_object('nom', d.nom, 'categorie', d.categorie, 'le', d.cree_le))
                           from documents d join employes e on e.id = d.employe_id where e.user_id = u and d.visible_salarie), '[]'),
    'notifications', coalesce((select jsonb_agg(jsonb_build_object('titre', titre, 'texte', texte, 'le', cree_le)) from notifications where user_id = u), '[]'));
end $$;

-- ---------- Espace administrateur ----------
create or replace function public.verifier_admin() returns void
language plpgsql stable security definer set search_path = public as $$
begin
  if not public.est_admin() then raise exception 'Réservé à l''administrateur.' using errcode = 'P0001'; end if;
end $$;

create or replace function public.admin_stats()
returns jsonb language plpgsql stable security definer set search_path = public as $$
begin
  perform public.verifier_admin();
  return jsonb_build_object(
    'comptes', (select count(*) from profils),
    'candidats', (select count(*) from profils where type = 'candidat'),
    'recruteurs', (select count(*) from profils where type = 'entreprise'),
    'ecoles_comptes', (select count(*) from profils where type = 'ecole'),
    'entreprises', (select count(*) from organisations where type = 'entreprise'),
    'ecoles', (select count(*) from organisations where type = 'ecole'),
    'offres_ouvertes', (select count(*) from offres where statut = 'ouverte'),
    'offres', (select count(*) from offres),
    'candidatures', (select count(*) from candidatures),
    'entretiens', (select count(*) from candidatures where scores is not null),
    'embauches', (select count(*) from employes where candidature_id is not null),
    'salaries', (select count(*) from employes),
    'diplomes_valides', (select count(*) from diplomes where statut = 'valide'),
    'bloques', (select count(*) from profils where bloque),
    'nouveaux_7j', (select count(*) from profils where cree_le > now() - interval '7 days'),
    'par_jour', coalesce((select jsonb_agg(jsonb_build_object('j', j, 'n', n) order by j) from
      (select to_char(d, 'YYYY-MM-DD') j, (select count(*) from profils where cree_le::date = d::date) n
       from generate_series(current_date - 13, current_date, interval '1 day') d) x), '[]'));
end $$;

create or replace function public.admin_comptes(p_q text default '')
returns jsonb language plpgsql stable security definer set search_path = public, auth as $$
declare q text := lower(btrim(coalesce(p_q, '')));
begin
  perform public.verifier_admin();
  return coalesce((select jsonb_agg(x order by x->>'cree_le' desc) from (
    select jsonb_build_object('id', p.id, 'nom', btrim(p.prenoms || ' ' || p.nom), 'type', p.type, 'email', u.email,
      'organisation', og.nom, 'bloque', p.bloque, 'cree_le', p.cree_le, 'admin', exists (select 1 from admins a where a.user_id = p.id)) x
    from profils p join auth.users u on u.id = p.id left join organisations og on og.id = p.org_id
    where q = '' or lower(p.prenoms || ' ' || p.nom || ' ' || coalesce(u.email, '') || ' ' || coalesce(og.nom, '')) like '%' || q || '%'
    order by p.cree_le desc limit 200) s), '[]'::jsonb);
end $$;

create or replace function public.admin_organisations()
returns jsonb language plpgsql stable security definer set search_path = public as $$
begin
  perform public.verifier_admin();
  return coalesce((select jsonb_agg(x order by x->>'cree_le' desc) from (
    select jsonb_build_object('id', o.id, 'nom', o.nom, 'type', o.type, 'ville', o.ville, 'secteur', o.secteur, 'suspendue', o.suspendue, 'cree_le', o.cree_le,
      'membres', (select count(*) from profils p where p.org_id = o.id),
      'offres', (select count(*) from offres f where f.org_id = o.id),
      'candidatures', (select count(*) from candidatures c join offres f on f.id = c.offre_id where f.org_id = o.id),
      'salaries', (select count(*) from employes e where e.org_id = o.id),
      'diplomes', (select count(*) from diplomes d where d.ecole_id = o.id)) x
    from organisations o) s), '[]'::jsonb);
end $$;

create or replace function public.admin_bloquer(p_user uuid, p_bloque boolean)
returns jsonb language plpgsql security definer set search_path = public, auth as $$
begin
  perform public.verifier_admin();
  if p_user = auth.uid() then raise exception 'Vous ne pouvez pas bloquer votre propre compte.' using errcode = 'P0001'; end if;
  update profils set bloque = coalesce(p_bloque, false) where id = p_user;
  if not found then raise exception 'Compte introuvable.' using errcode = 'P0001'; end if;
  -- Sur Supabase, le blocage empêche aussi la connexion.
  if exists (select 1 from information_schema.columns where table_schema = 'auth' and table_name = 'users' and column_name = 'banned_until') then
    execute 'update auth.users set banned_until = $1 where id = $2'
      using case when p_bloque then now() + interval '100 years' else null end, p_user;
  end if;
  return '{}'::jsonb;
end $$;

create or replace function public.admin_suspendre(p_org uuid, p_suspendue boolean)
returns jsonb language plpgsql security definer set search_path = public as $$
begin
  perform public.verifier_admin();
  update organisations set suspendue = coalesce(p_suspendue, false) where id = p_org;
  if not found then raise exception 'Organisation introuvable.' using errcode = 'P0001'; end if;
  if p_suspendue then
    perform public.notifier(p.id, 'Organisation suspendue', 'Contactez l''administrateur d''Excellent HR.', 'profil', p_org::text) from profils p where p.org_id = p_org;
  end if;
  return '{}'::jsonb;
end $$;

-- ---------- Droits ----------
revoke execute on all functions in schema public from anon, public;
grant execute on function public.accepter_cgu(), public.est_admin(), public.org_suspendue(uuid), public.verifier_actif(),
  public.postuler(uuid, jsonb), public.notifs_lues(uuid), public.nom_de(uuid), public.acces_candidature(uuid),
  public.envoyer_message(uuid, text), public.messages_lus(uuid), public.mes_conversations(),
  public.proposer_rdv(uuid, jsonb, int, text, text), public.choisir_rdv(uuid), public.annuler_rdv(uuid),
  public.ajouter_document(uuid, text, text, text, text, boolean), public.exporter_mes_donnees(),
  public.verifier_admin(), public.admin_stats(), public.admin_comptes(text), public.admin_organisations(),
  public.admin_bloquer(uuid, boolean), public.admin_suspendre(uuid, boolean)
  to authenticated;
-- Les fonctions des fichiers précédents restent utilisables par les comptes connectés.
grant execute on function public.creer_organisation(text, text, text), public.rejoindre_organisation(text),
  public.enregistrer_cv(jsonb, text, text), public.retirer_candidature(uuid), public.entretien_consentir(uuid), public.entretien_repondre(uuid, text),
  public.basculer_shortlist(uuid), public.valider_shortlist(uuid), public.refuser_candidature(uuid),
  public.embaucher(uuid, text, text, date, text), public.decider_diplome(uuid, boolean), public.valider_tous_diplomes(),
  public.lier_employe(text), public.demander_conge(uuid, date, date, text), public.decider_conge(uuid, boolean),
  public.stats_ecole(), public.supprimer_mon_compte(), public.jours_ouvres(date, date),
  public.mon_org(), public.mon_type(), public.est_membre(uuid), public.org_offre(uuid), public.org_employe(uuid),
  public.mon_employe(uuid), public.peut_voir_personne(uuid)
  to authenticated;
revoke execute on function public.notifier(uuid, text, text, text, text), public.notifier_org(uuid, text, text, text, text) from authenticated;
