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
