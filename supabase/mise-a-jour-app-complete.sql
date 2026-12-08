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
