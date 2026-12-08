/* Excellent HR — compléments de l'application :
   notifications, messagerie, rendez-vous d'entretien, documents RH, CVthèque, exports Excel,
   pages légales et export des données, espace administrateur, application installable, IA réelle.
   Nécessite la mise à jour supabase/mise-a-jour-app-complete.sql (sinon ces fonctions restent cachées). */
"use strict";

Object.assign(IC, {
  cloche: '<path d="M6 16V11a6 6 0 0 1 12 0v5l1.5 2h-15z"/><path d="M10 20a2 2 0 0 0 4 0"/>',
  bulle: '<path d="M4 5h16v11H10l-5 4v-4H4z"/>',
  agenda: '<rect x="3" y="5" width="18" height="16" rx="2"/><path d="M3 10h18M8 3v4M16 3v4"/><path d="M12 13v3l2 1"/>',
  telecharger: '<path d="M12 4v11M7 10l5 5 5-5"/><path d="M5 20h14"/>',
  bouclier: '<path d="M12 3l8 3v6c0 4.5-3.4 8.2-8 9-4.6-.8-8-4.5-8-9V6z"/><path d="M9 12l2 2 4-4"/>',
  trombone: '<path d="M8 12l6-6a3 3 0 0 1 4 4l-8 8a5 5 0 0 1-7-7l7-7"/>',
  installer: '<rect x="7" y="2" width="10" height="20" rx="2"/><path d="M12 8v6M9.5 11.5L12 14l2.5-2.5"/>',
  envoyer: '<path d="M4 12l16-8-6 16-2-7z"/>'
});

/* ============ Outils ============ */
const APP = { maj: false, ia: !!(window.EHR_CONFIG && window.EHR_CONFIG.ia) };
const dateHeure = (d) => { const t = new Date(d).toLocaleString("fr-FR", { weekday: "long", day: "numeric", month: "long", hour: "2-digit", minute: "2-digit" }); return t.charAt(0).toUpperCase() + t.slice(1); };
const ilya = (d) => { const s = (Date.now() - new Date(d)) / 1000; return s < 60 ? "à l'instant" : s < 3600 ? "il y a " + Math.floor(s / 60) + " min" : s < 86400 ? "il y a " + Math.floor(s / 3600) + " h" : s < 7 * 86400 ? "il y a " + Math.floor(s / 86400) + " j" : fr(d); };
function telecharger(nom, blob) {
  const a = document.createElement("a"); a.href = URL.createObjectURL(blob); a.download = nom;
  document.body.appendChild(a); a.click(); setTimeout(() => { URL.revokeObjectURL(a.href); a.remove(); }, 1500);
}
/* Fichier CSV lisible directement par Excel (séparateur « ; », accents conservés) */
function exporterCSV(nom, entetes, lignes) {
  const cell = (v) => { const t = v == null ? "" : String(v); return /[";\n\r]/.test(t) ? '"' + t.replace(/"/g, '""') + '"' : t; };
  const txt = "﻿" + [entetes, ...lignes].map((l) => l.map(cell).join(";")).join("\r\n");
  const fichier = nom.normalize("NFD").replace(/[\u0300-\u036f]/g, "").replace(/[^\w\- ]/g, "").trim().replace(/\s+/g, "-").toLowerCase();
  telecharger(fichier + "-" + new Date().toISOString().slice(0, 10) + ".csv", new Blob([txt], { type: "text/csv;charset=utf-8" }));
  toast("Fichier Excel téléchargé");
}
const btnExport = (action, texte) => `<button class="btn ghost" onclick="${action}">${ico("telecharger", 16)} ${texte || "Exporter (Excel)"}</button>`;

/* Zones qui se remplissent après l'affichage : <div data-charger="nom" data-id="…"> */
const CHARGEURS = {};
function chargerZones(racine) {
  (racine || document).querySelectorAll("[data-charger]").forEach((el) => {
    const f = CHARGEURS[el.dataset.charger]; if (!f || el.dataset.fait) return;
    el.dataset.fait = "1";
    Promise.resolve(f(el)).catch((e) => { el.innerHTML = `<p class="small muted">${esc(e.message || "Chargement impossible.")}</p>`; });
  });
}
const _apresRendu = apresRendu;
apresRendu = function () { _apresRendu(); chargerZones(); majBoutonsHaut(); }; // eslint-disable-line no-global-assign

/* Appelée à la fin de chargerMoi() */
async function completerMoi() {
  APP.maj = !!(ME && ME.profil && "cgu_le" in ME.profil);
  ME.admin = false;
  if (APP.maj) { try { ME.admin = !!(await SB.rpc("est_admin")); } catch (e) { ME.admin = false; } }
  if (APP.maj) demarrerNotifs(); else arreterNotifs();
}

/* ============ Notifications (cloche) ============ */
let NOTIF = { liste: [], t: null, vu: 0 };
function boutonsHaut() {
  if (!ME || !APP.maj) return "";
  const nl = NOTIF.liste.filter((n) => !n.lu), msg = nl.filter((n) => n.page === "messages").length, autres = nl.length - msg;
  const msgOk = ["candidat", "entreprise"].includes(ME.profil.type);
  return `${msgOk ? `<button class="haut-btn ${page === "messages" ? "on" : ""}" id="btn-messages" title="Messages" aria-label="Messages${msg ? ", " + msg + " non lu(s)" : ""}" onclick="go('messages')">${ico("bulle", 21)}${msg ? `<span class="badge">${msg > 9 ? "9+" : msg}</span>` : ""}</button>` : ""}
  <button class="haut-btn" id="btn-cloche" title="Notifications" aria-label="Notifications${autres ? ", " + autres + " non lue(s)" : ""}" onclick="ouvrirNotifs(event)">${ico("cloche", 21)}${autres ? `<span class="badge">${autres > 9 ? "9+" : autres}</span>` : ""}</button>`;
}
function majBoutonsHaut() {
  const z = $("#haut-notifs"); if (z) z.innerHTML = boutonsHaut();
}
async function chargerNotifs() {
  if (!ME || !APP.maj) return;
  try { NOTIF.liste = await SB.lire("notifications", "order=cree_le.desc&limit=40"); } catch (e) { return; }
  const neuves = NOTIF.liste.filter((n) => !n.lu && new Date(n.cree_le).getTime() > NOTIF.vu);
  if (NOTIF.vu && neuves.length && !document.hidden) toast(neuves[0].titre + (neuves[0].texte ? " — " + neuves[0].texte : ""));
  NOTIF.vu = Math.max(NOTIF.vu || 0, ...NOTIF.liste.map((n) => new Date(n.cree_le).getTime()), Date.now() - 1000);
  majBoutonsHaut();
  const p = $("#notif-panneau"); if (p) p.innerHTML = panneauNotifs();
}
function demarrerNotifs() { arreterNotifs(); NOTIF.vu = 0; chargerNotifs(); NOTIF.t = setInterval(() => { if (!document.hidden) chargerNotifs(); }, 30000); }
function arreterNotifs() { if (NOTIF.t) clearInterval(NOTIF.t); NOTIF = { liste: [], t: null, vu: 0 }; }
document.addEventListener("visibilitychange", () => { if (!document.hidden && NOTIF.t) chargerNotifs(); });
function panneauNotifs() {
  const l = NOTIF.liste;
  return `<div class="row" style="padding:12px 14px 8px"><b class="sp">Notifications</b>${l.some((n) => !n.lu) ? `<button class="btn ghost sm" onclick="toutLu()">Tout marquer comme lu</button>` : ""}</div>
  <div class="notif-liste">${l.length ? l.map((n) => `<button class="notif ${n.lu ? "" : "neuve"}" onclick="ouvrirNotif('${n.id}')"><span class="pt"></span><span class="sp"><b>${esc(n.titre)}</b>${n.texte ? `<span>${esc(n.texte)}</span>` : ""}<i>${ilya(n.cree_le)}</i></span></button>`).join("") : '<p class="small muted" style="padding:6px 14px 14px">Aucune notification pour le moment.</p>'}</div>`;
}
function ouvrirNotifs(ev) {
  if (ev) ev.stopPropagation();
  const deja = $("#notif-panneau"); if (deja) { deja.remove(); return; }
  const p = document.createElement("div"); p.id = "notif-panneau"; p.className = "notif-panneau"; p.innerHTML = panneauNotifs();
  document.body.appendChild(p);
  chargerNotifs();
}
document.addEventListener("click", (e) => { const p = $("#notif-panneau"); if (p && !p.contains(e.target) && !e.target.closest("#btn-cloche")) p.remove(); });
async function toutLu() { await SB.rpc("notifs_lues", { p_id: null }).catch(() => { }); NOTIF.liste.forEach((n) => (n.lu = true)); majBoutonsHaut(); const p = $("#notif-panneau"); if (p) p.innerHTML = panneauNotifs(); }
async function ouvrirNotif(id) {
  const n = NOTIF.liste.find((x) => x.id === id); if (!n) return;
  $("#notif-panneau")?.remove();
  if (!n.lu) { n.lu = true; SB.rpc("notifs_lues", { p_id: id }).catch(() => { }); }
  if (n.page === "messages") return ouvrirConversation(n.cle);
  if (n.page === "recruteur" && n.cle) offreChoisie = n.cle;
  go(n.page || pageDepart());
}

/* ============ Messagerie ============ */
let CONV = null, convChoisie = null, MSG_T = null;
function ouvrirConversation(candId) { convChoisie = candId; go("messages"); }
VIEWS.messages = async () => {
  if (!APP.maj) return pasEncore();
  const liste = await SB.rpc("mes_conversations");
  if (!convChoisie && liste.length && window.innerWidth > 900) convChoisie = liste[0].candidature; // sur ordinateur, la plus récente s'ouvre
  let c = liste.find((x) => x.candidature === convChoisie);
  if (convChoisie && !c) c = await infosConversation(convChoisie);
  CONV = { liste, c };
  const cand = ME.profil.type === "candidat";
  const gauche = `<div class="card conv-liste ${c ? "cache-mobile" : ""}"><h3>${cand ? "Mes candidatures" : "Conversations"}</h3>
   ${liste.length ? liste.map((x) => `<button class="conv ${c && x.candidature === c.candidature ? "on" : ""}" onclick="ouvrirConversation('${x.candidature}')"><div class="avatar sm">${esc(initiales(cand ? x.entreprise : x.candidat))}</div><span class="sp"><b>${esc(cand ? x.entreprise : x.candidat)}</b><span class="small muted">${esc(x.offre)}</span>${x.apercu ? `<span class="small">${esc(x.apercu)}</span>` : ""}</span>${x.non_lus ? `<span class="badge">${x.non_lus}</span>` : ""}</button>`).join("")
    : `<p class="small muted">${cand ? "Postulez à une offre : vous pourrez ensuite écrire au recruteur." : "Aucune conversation. Ouvrez une candidature puis « Écrire au candidat »."}</p>`}</div>`;
  const droite = c ? `<div class="card conv-fil"><div class="row conv-tete"><button class="btn ghost sm seul-mobile" onclick="convChoisie=null;render()">← Retour</button><div class="sp"><b>${esc(cand ? c.entreprise : c.candidat)}</b><div class="small muted">${esc(c.offre)} · ${esc(c.statut || "")}</div></div>
     ${!cand ? `<button class="btn ghost sm" onclick="formRdv('${c.candidature}')">${ico("agenda", 15)} Proposer un entretien</button>` : ""}</div>
    <div data-charger="rdv-fil" data-id="${c.candidature}"></div>
    <div class="fil" id="fil"><p class="small muted">Chargement…</p></div>
    ${c.avec_compte === false ? `<div class="alert gold small">Ce candidat n'a pas de compte Excellent HR : contactez-le par e-mail ou par téléphone.</div>` : `<div class="composer"><textarea id="msg-txt" maxlength="2000" placeholder="Écrivez votre message…" onkeydown="if(event.key==='Enter'&&(event.ctrlKey||event.metaKey)){envoyerMsg($('#btn-msg'))}"></textarea><button class="btn" id="btn-msg" onclick="envoyerMsg(this)">${ico("envoyer", 16)} Envoyer</button></div>
    <p class="small muted" style="margin:6px 0 0">Restez courtois. Ne partagez pas de mot de passe ni de coordonnées bancaires. Ctrl + Entrée pour envoyer.</p>`}</div>`
    : `<div class="card vide cache-mobile">${ico("bulle", 34)}<h3 style="margin-top:10px">Choisissez une conversation</h3><p class="small muted">${cand ? "Écrivez au recruteur d'une offre à laquelle vous avez postulé." : "Les échanges avec les candidats apparaissent ici."}</p></div>`;
  return `<div class="entete"><div><h1>Messages</h1><p class="sub">${cand ? "Échangez avec les recruteurs" : "Échangez avec les candidats"}</p></div></div><div class="msg-coque">${gauche}${droite}</div>`;
};
async function infosConversation(id) {
  const [cd] = await SB.lire("candidatures", "id=eq." + id + "&select=id,offre_id,user_id,statut,externe");
  if (!cd) return null;
  const [o] = await SB.lire("offres", "id=eq." + cd.offre_id + "&select=id,titre,org_id");
  const [og] = o ? await SB.lire("organisations", "id=eq." + o.org_id) : [];
  const [p] = cd.user_id ? await SB.lire("profils", "id=eq." + cd.user_id) : [];
  return { candidature: cd.id, offre: o?.titre || "", entreprise: og?.nom || "", statut: cd.statut, candidat: cd.externe ? cd.externe.nom : nomComplet(p), avec_compte: !!cd.user_id };
}
async function chargerFil(silencieux) {
  const c = CONV && CONV.c, f = $("#fil"); if (!c || !f) return;
  const l = await SB.lire("messages", "candidature_id=eq." + c.candidature + "&order=cree_le.asc");
  const moi = ME.profil.type === "candidat" ? "candidat" : "entreprise";
  const bas = f.scrollTop + f.clientHeight >= f.scrollHeight - 30;
  const sig = l.map((m) => m.id).join();
  if (silencieux && f.dataset.sig === sig) return;
  f.dataset.sig = sig;
  f.innerHTML = l.length ? l.map((m) => `<div class="msg ${m.cote === moi ? "moi" : ""}"><div class="bubble ${m.cote === moi ? "me" : ""}">${esc(m.texte).replace(/\n/g, "<br>")}</div><span class="small muted">${m.cote === moi ? "Vous" : m.cote === "entreprise" ? "Recruteur" : "Candidat"} · ${ilya(m.cree_le)}</span></div>`).join("")
    : `<p class="small muted" style="text-align:center;margin:30px 0">Aucun message. ${moi === "candidat" ? "Posez votre question au recruteur." : "Écrivez le premier message."}</p>`;
  if (!silencieux || bas) f.scrollTop = f.scrollHeight;
  if (l.some((m) => m.cote !== moi && !m.lu)) { await SB.rpc("messages_lus", { p_cand: c.candidature }).catch(() => { }); chargerNotifs(); }
}
async function envoyerMsg(b) {
  const t = $("#msg-txt").value.trim(); if (!t) return toast("Écrivez votre message.");
  await occupe(b, SB.rpc("envoyer_message", { p_cand: CONV.c.candidature, p_texte: t }));
  $("#msg-txt").value = ""; await chargerFil();
}
CHARGEURS["rdv-fil"] = async (el) => {
  await chargerFil();
  clearInterval(MSG_T);
  MSG_T = setInterval(() => { if (page !== "messages" || !CONV || !CONV.c) return clearInterval(MSG_T); if (!document.hidden) chargerFil(true).catch(() => { }); }, 10000);
  const l = (await SB.lire("rdv", "candidature_id=eq." + el.dataset.id + "&order=debut.asc")).filter((r) => r.statut !== "annulé" && new Date(r.debut) > Date.now() - 864e5);
  el.innerHTML = l.length ? `<div class="rdv-bandeau">${l.map((r) => ligneRdv(r, ME.profil.type === "candidat")).join("")}</div>` : "";
};

/* ============ Rendez-vous d'entretien ============ */
function ligneRdv(r, cand, nom) {
  const conf = r.statut === "confirmé";
  return `<div class="rdv ${conf ? "conf" : ""}"><span class="ic">${ico("agenda", 18)}</span><div class="sp"><b>${dateHeure(r.debut)}</b><div class="small muted">${nom ? esc(nom) + " · " : ""}${r.duree} min · ${esc(r.mode)}${r.lieu ? " · " + esc(r.lieu) : ""}</div></div>
   ${conf ? `<span class="pill p-green">Confirmé</span><button class="btn ghost sm" onclick="ics('${r.id}')" title="Ajouter à mon agenda">${ico("telecharger", 14)} Agenda</button><button class="btn ghost sm" onclick="annulerRdv('${r.id}',this)">Annuler</button>`
      : cand ? `<button class="btn sm bleu" onclick="choisirRdv('${r.id}',this)">Choisir ce créneau</button>` : `<span class="pill p-gold">Proposé</span>`}</div>`;
}
let RDV_CACHE = {};
function formRdv(candId) {
  const demain = new Date(Date.now() + 864e5); demain.setHours(9, 0, 0, 0);
  const val = (d) => new Date(d.getTime() - d.getTimezoneOffset() * 6e4).toISOString().slice(0, 16);
  modal(`<h2>Proposer un entretien</h2><p class="small muted">Proposez jusqu'à 5 créneaux : le candidat en choisit un depuis son espace et vous êtes prévenu(e). Pour un candidat sans compte, indiquez le seul créneau convenu avec lui.</p>
  <div id="creneaux">${[0, 1].map((i) => `<input type="datetime-local" class="creneau" value="${val(new Date(demain.getTime() + i * 864e5))}" style="margin-top:8px">`).join("")}</div>
  <button class="btn ghost sm" style="margin-top:8px" onclick="if(document.querySelectorAll('.creneau').length<5){const i=document.createElement('input');i.type='datetime-local';i.className='creneau';i.style.marginTop='8px';$('#creneaux').appendChild(i)}else toast('5 créneaux au plus')">+ Ajouter un créneau</button>
  <div class="grid" style="grid-template-columns:1fr 1fr;gap:10px;margin-top:12px">
   <div><label for="rdv-mode">Type</label><select id="rdv-mode"><option>Présentiel</option><option>Visio</option><option>Téléphone</option></select></div>
   <div><label for="rdv-duree">Durée</label><select id="rdv-duree">${[20, 30, 45, 60, 90, 120].map((d) => `<option value="${d}" ${d === 45 ? "selected" : ""}>${d} min</option>`).join("")}</select></div>
  </div>
  <label for="rdv-lieu" style="margin-top:10px">Lieu, lien de visio ou numéro</label><input type="text" id="rdv-lieu" maxlength="300" placeholder="${esc(ME.org?.ville ? "Siège, " + ME.org.ville : "Adresse ou lien")}">
  <div class="row" style="margin-top:14px"><span class="sp"></span><button class="btn ghost" onclick="closeModal()">Annuler</button><button class="btn" onclick="envoyerRdv('${candId}',this)">Envoyer</button></div>`);
}
async function envoyerRdv(candId, b) {
  const cr = [...document.querySelectorAll(".creneau")].map((i) => i.value).filter(Boolean).map((v) => new Date(v));
  if (!cr.length) return toast("Indiquez au moins un créneau.");
  if (cr.some((d) => isNaN(d) || d < new Date())) return toast("Un créneau est déjà passé.");
  await occupe(b, SB.rpc("proposer_rdv", { p_cand: candId, p_creneaux: cr.map((d) => d.toISOString()), p_duree: Number(valeur("rdv-duree")), p_mode: valeur("rdv-mode"), p_lieu: valeur("rdv-lieu") }), cr.length > 1 ? "Créneaux envoyés au candidat" : "Rendez-vous enregistré");
  closeModal(); render();
}
async function choisirRdv(id, b) { await occupe(b, SB.rpc("choisir_rdv", { p_rdv: id }), "Rendez-vous confirmé : le recruteur est prévenu"); render(); }
async function annulerRdv(id, b) {
  if (!b.dataset.ok) { b.dataset.ok = 1; b.textContent = "Confirmer l'annulation"; return; }
  await occupe(b, SB.rpc("annuler_rdv", { p_rdv: id }), "Rendez-vous annulé"); closeModal(); render();
}
async function ics(id) {
  const [r] = RDV_CACHE[id] ? [RDV_CACHE[id]] : await SB.lire("rdv", "id=eq." + id);
  const f = (d) => new Date(d).toISOString().replace(/[-:]/g, "").replace(/\.\d+/, "");
  const fin = new Date(new Date(r.debut).getTime() + r.duree * 6e4);
  const t = ["BEGIN:VCALENDAR", "VERSION:2.0", "PRODID:-//Excellent HR//FR", "BEGIN:VEVENT", "UID:" + r.id + "@excellent-hr", "DTSTAMP:" + f(new Date()), "DTSTART:" + f(r.debut), "DTEND:" + f(fin),
    "SUMMARY:Entretien d'embauche (Excellent HR)", "LOCATION:" + (r.mode + (r.lieu ? " - " + r.lieu : "")).replace(/[,;]/g, " "), "DESCRIPTION:Rendez-vous confirmé sur Excellent HR", "END:VEVENT", "END:VCALENDAR"].join("\r\n");
  telecharger("entretien.ics", new Blob([t], { type: "text/calendar" }));
}
/* Espace candidat : créneaux proposés et entretiens confirmés */
CHARGEURS["rdv-candidat"] = async (el) => {
  const l = (await SB.lire("rdv", "order=debut.asc")).filter((r) => r.statut !== "annulé" && new Date(r.debut) > Date.now() - 36e5);
  if (!l.length) { el.remove(); return; }
  l.forEach((r) => (RDV_CACHE[r.id] = r));
  const cands = CAND ? CAND.candidatures : [];
  const nom = (r) => { const c = cands.find((x) => x.id === r.candidature_id), o = c && CAND.toutes.find((y) => y.id === c.offre_id); return o ? o.titre + " — " + nomOrg(o.org_id) : ""; };
  const prop = l.filter((r) => r.statut === "proposé"), conf = l.filter((r) => r.statut === "confirmé");
  el.innerHTML = `<div class="card" style="margin-bottom:16px"><div class="row" style="margin-bottom:6px"><h3 class="sp" style="margin:0">${ico("agenda", 18)} Mes entretiens</h3>${prop.length ? `<span class="pill p-gold">${new Set(prop.map((r) => r.candidature_id)).size} à choisir</span>` : ""}</div>
   ${prop.length ? `<p class="small muted" style="margin:0 0 6px">Choisissez le créneau qui vous convient : le recruteur sera prévenu aussitôt.</p>` : ""}
   ${[...prop, ...conf].map((r) => ligneRdv(r, true, nom(r))).join("")}</div>`;
};
/* Tableau de bord entreprise : prochains entretiens */
CHARGEURS["rdv-entreprise"] = async (el) => {
  const l = (await SB.lire("rdv", "statut=eq." + encodeURIComponent("confirmé") + "&order=debut.asc")).filter((r) => new Date(r.debut) > Date.now() - 36e5).slice(0, 6);
  const prop = (await SB.lire("rdv", "statut=eq." + encodeURIComponent("proposé") + "&select=candidature_id")).length;
  l.forEach((r) => (RDV_CACHE[r.id] = r));
  let noms = {};
  if (l.length) {
    const cs = await SB.lire("candidatures", "id=" + inListe([...new Set(l.map((r) => r.candidature_id))]) + "&select=id,user_id,externe,offre_id");
    const ps = cs.filter((c) => c.user_id).length ? await SB.lire("profils", "id=" + inListe(cs.map((c) => c.user_id).filter(Boolean))) : [];
    cs.forEach((c) => { noms[c.id] = c.externe ? c.externe.nom : nomComplet(ps.find((p) => p.id === c.user_id)); });
  }
  el.innerHTML = `<h3>Prochains entretiens</h3>${l.length ? l.map((r) => `<div class="ligne"><span class="ic">${ico("agenda", 16)}</span><div class="sp"><b>${esc(noms[r.candidature_id] || "")}</b><div class="small muted">${dateHeure(r.debut)} · ${esc(r.mode)}</div></div><button class="ico-btn" title="Ajouter à l'agenda" onclick="ics('${r.id}')">${ico("telecharger", 15)}</button></div>`).join("") : '<p class="small muted">Aucun entretien confirmé. Proposez des créneaux depuis l\'analyse d\'un candidat.</p>'}
   ${prop ? `<p class="small muted" style="margin:8px 0 0">${prop} créneau(x) en attente de réponse des candidats.</p>` : ""}`;
};
/* Fiche d'un candidat (recruteur) : rendez-vous + actions */
CHARGEURS["rdv-detail"] = async (el) => {
  const l = (await SB.lire("rdv", "candidature_id=eq." + el.dataset.id + "&order=debut.asc")).filter((r) => r.statut !== "annulé");
  l.forEach((r) => (RDV_CACHE[r.id] = r));
  el.innerHTML = l.length ? `<h3 style="margin-top:14px">Entretien</h3>${l.map((r) => ligneRdv(r, false)).join("")}` : "";
};
function actionsDetail(c) {
  if (!APP.maj) return "";
  return `<div class="row" style="margin-top:12px;gap:8px">${c.user_id ? `<button class="btn ghost sm" onclick="closeModal();ouvrirConversation('${c.id}')">${ico("bulle", 15)} Écrire au candidat</button>` : ""}
   ${c.statut !== "Non retenu(e)" ? `<button class="btn ghost sm" onclick="formRdv('${c.id}')">${ico("agenda", 15)} Proposer un entretien</button>` : ""}
   ${APP.ia && c.scores && !c.ia_reelle ? `<button class="btn ghost sm" onclick="noterIA('${c.id}',this)">${ico("idee", 15)} Noter l'entretien avec l'IA</button>` : ""}
   ${c.ia_reelle ? '<span class="pill p-navy">Noté par l\'IA</span>' : ""}</div><div data-charger="rdv-detail" data-id="${c.id}"></div>`;
}

/* ============ Notation des entretiens par une vraie IA (fonction Supabase « noter-entretien ») ============ */
async function noterIA(id, b) {
  await occupe(b, SB.fonction("noter-entretien", { candidature: id }), "Entretien noté par l'IA : score mis à jour");
  closeModal(); render();
}
function lancerNotationIA(id) {
  if (!APP.ia) return;
  SB.fonction("noter-entretien", { candidature: id }).catch(() => { /* le score simulé reste en place */ });
}

/* ============ Documents RH ============ */
const CATEGORIES = ["Contrat", "Bulletin de paie", "Attestation", "Pièce d'identité", "Diplôme", "Justificatif", "Autre"];
const taille = (o) => o > 1e6 ? (o / 1e6).toFixed(1).replace(".", ",") + " Mo" : Math.max(1, Math.round(o / 1e3)) + " Ko";
function lireFichier(f) {
  return new Promise((ok, ko) => { const r = new FileReader(); r.onload = () => ok(String(r.result).split(",")[1] || ""); r.onerror = () => ko(new Error("Lecture impossible.")); r.readAsDataURL(f); });
}
async function telechargerDoc(id, b) {
  const [d] = await occupe(b, SB.lire("documents", "id=eq." + id));
  const bin = atob(d.contenu), u = new Uint8Array(bin.length); for (let i = 0; i < bin.length; i++) u[i] = bin.charCodeAt(i);
  telecharger(d.nom, new Blob([u], { type: d.type || "application/octet-stream" }));
}
async function supprimerDoc(id, b) {
  if (!b.dataset.ok) { b.dataset.ok = 1; b.textContent = "Confirmer"; return; }
  await occupe(b, SB.supprimer("documents", "id=eq." + id), "Document supprimé"); render();
}
async function deposerDoc(empId, rh, inp) {
  const f = inp.files[0]; inp.value = ""; if (!f) return;
  if (f.size > 2e6) return toast("Fichier trop lourd : 2 Mo au plus. Réduisez-le ou numérisez-le en PDF.");
  const cat = $("#doc-cat-" + empId)?.value || (rh ? "Autre" : "Justificatif");
  const vis = rh ? !!$("#doc-vis-" + empId)?.checked : true;
  const lab = inp.closest("label"); if (lab) lab.classList.add("occupe");
  try {
    const b64 = await lireFichier(f);
    await occupe(null, SB.rpc("ajouter_document", { p_employe: empId, p_nom: f.name.slice(0, 160), p_type: f.type || "", p_categorie: cat, p_contenu: b64, p_visible: vis }), "Document ajouté" + (rh && vis ? " : le salarié est prévenu" : ""));
    render();
  } catch (e) { if (lab) lab.classList.remove("occupe"); }
}
function listeDocs(docs, rh) {
  return docs.length ? docs.map((d) => `<div class="ligne"><span class="ic">${ico("trombone", 16)}</span><div class="sp"><b>${esc(d.nom)}</b><div class="small muted">${esc(d.categorie)} · ${taille(d.taille)} · ${fr(d.cree_le)}${rh && !d.visible_salarie ? " · visible par les RH seulement" : ""}</div></div>
   <button class="btn ghost sm" onclick="telechargerDoc('${d.id}',this)">${ico("telecharger", 14)} Ouvrir</button>${rh ? `<button class="ico-btn" title="Supprimer" onclick="supprimerDoc('${d.id}',this)">${ico("croix", 15)}</button>` : ""}</div>`).join("")
    : `<p class="small muted">${rh ? "Aucun document déposé. Ajoutez le contrat signé, les bulletins de paie, les pièces du dossier…" : "Aucun document pour le moment. Votre service RH y déposera vos bulletins de paie et attestations."}</p>`;
}
CHARGEURS["docs-rh"] = async (el) => {
  const e = RH.employes.find((x) => x.id === el.dataset.id) || {};
  const docs = await SB.lire("documents", "employe_id=eq." + el.dataset.id + "&select=id,nom,type,categorie,taille,visible_salarie,cree_le&order=cree_le.desc");
  el.innerHTML = `<div class="row" style="gap:8px;margin-bottom:10px">
    <button class="btn sm" onclick="attestation('${e.id}')">${ico("doc", 15)} Attestation de travail</button>
    <button class="btn sm ghost" onclick="docRH('${e.id}','contrat')">${ico("doc", 15)} ${e.contrat === "Stage" ? "Convention de stage" : "Contrat de travail"}</button>
    <button class="btn sm ghost" onclick="docRH('${e.id}','certificat')">${ico("doc", 15)} Certificat de travail</button></div>
   <h4 style="margin:14px 0 6px">Pièces du dossier</h4>${listeDocs(docs, true)}
   <div class="depot-doc"><select id="doc-cat-${e.id}">${CATEGORIES.map((c) => `<option>${c}</option>`).join("")}</select>
    <label class="check"><input type="checkbox" id="doc-vis-${e.id}" checked> Visible par le salarié</label>
    <label class="btn sm" style="cursor:pointer">${ico("plus", 15)} Ajouter un fichier<input type="file" hidden accept=".pdf,.jpg,.jpeg,.png,.doc,.docx,.xls,.xlsx" onchange="deposerDoc('${e.id}',true,this)"></label></div>
   <p class="small muted" style="margin:6px 0 0">PDF, image, Word ou Excel · 2 Mo au plus par fichier.</p>`;
};
CHARGEURS["docs-salarie"] = async (el) => {
  const docs = await SB.lire("documents", "employe_id=eq." + el.dataset.id + "&select=id,nom,type,categorie,taille,visible_salarie,cree_le&order=cree_le.desc");
  el.innerHTML = `<div class="card" style="margin-top:14px"><h3>Mes documents</h3>${listeDocs(docs, false)}
   <div class="depot-doc"><select id="doc-cat-${el.dataset.id}"><option>Justificatif</option><option>Pièce d'identité</option><option>Diplôme</option><option>Autre</option></select>
   <label class="btn sm ghost" style="cursor:pointer">${ico("plus", 15)} Envoyer un document aux RH<input type="file" hidden accept=".pdf,.jpg,.jpeg,.png" onchange="deposerDoc('${el.dataset.id}',false,this)"></label></div></div>`;
};
/* Modèles de documents imprimables (à faire relire, puis signer) */
function docRH(id, quoi) {
  const e = RH.employes.find((x) => x.id === id), o = ME.org, d = new Date().toLocaleDateString("fr-FR");
  const debut = e.debut ? fr(e.debut) : fr(e.cree_le), sal = e.salaire ? Number(e.salaire).toLocaleString("fr-FR") + " FCFA" : "……………… FCFA";
  const sign = `<div class="row" style="margin-top:34px;align-items:flex-start"><div class="sp"><b>L'employeur</b><br><span class="small">${esc(nomComplet(ME.profil))}, pour ${esc(o.nom)}</span><br><br><i class="small">Signature et cachet</i></div><div class="sp" style="text-align:right"><b>${e.contrat === "Stage" ? "Le/la stagiaire" : "Le/la salarié(e)"}</b><br><span class="small">${esc(e.nom)}</span><br><br><i class="small">« Lu et approuvé », signature</i></div></div>`;
  let corps;
  if (quoi === "certificat") corps = `<h2 style="text-align:center">CERTIFICAT DE TRAVAIL</h2>
   <p>Je soussigné(e), ${esc(nomComplet(ME.profil))}, agissant pour le compte de <b>${esc(o.nom)}</b>${o.ville ? ", sise à " + esc(o.ville) : ""}, certifie que <b>${esc(e.nom)}</b> a été employé(e) dans notre entreprise du <b>${debut}</b> au <b>${e.fin ? fr(e.fin) : "……/……/………"}</b>, en qualité de <b>${esc(e.poste || "—")}</b>${e.service ? " (service " + esc(e.service) + ")" : ""}.</p>
   <p>${esc(e.nom)} nous quitte libre de tout engagement envers notre entreprise.</p><p>Le présent certificat est délivré pour servir et valoir ce que de droit.</p>
   <p style="text-align:right">Fait à ${esc(o.ville || "Abidjan")}, le ${d}<br><br><i>Signature et cachet</i></p>`;
  else if (e.contrat === "Stage") corps = `<h2 style="text-align:center">CONVENTION DE STAGE</h2>
   <p><b>Entre</b> ${esc(o.nom)}${o.ville ? ", " + esc(o.ville) : ""}, représentée par ${esc(nomComplet(ME.profil))}, ci-après « l'entreprise d'accueil »,<br><b>et</b> ${esc(e.nom)}, ci-après « le/la stagiaire ».</p>
   <p><b>Article 1 — Objet.</b> Stage de formation pratique en qualité de <b>${esc(e.poste || "—")}</b>${e.service ? ", service " + esc(e.service) : ""}.</p>
   <p><b>Article 2 — Durée.</b> Du ${debut} au ${e.fin ? fr(e.fin) : "……/……/………"}.</p>
   <p><b>Article 3 — Gratification.</b> ${e.salaire ? "Le/la stagiaire perçoit une gratification mensuelle de " + sal + "." : "Montant éventuel : ……………… FCFA par mois."}</p>
   <p><b>Article 4 — Obligations.</b> Le/la stagiaire respecte le règlement intérieur, les consignes d'hygiène et de sécurité et la confidentialité des informations de l'entreprise. L'entreprise désigne un tuteur et délivre une attestation de stage en fin de période.</p>
   <p><b>Article 5 — Établissement de formation.</b> ……………………………………… (signature et cachet si la convention est tripartite).</p>${sign}`;
  else corps = `<h2 style="text-align:center">CONTRAT DE TRAVAIL À DURÉE ${e.contrat === "CDI" ? "INDÉTERMINÉE" : "DÉTERMINÉE"}</h2>
   <p><b>Entre</b> ${esc(o.nom)}${o.ville ? ", " + esc(o.ville) : ""}, représentée par ${esc(nomComplet(ME.profil))}, ci-après « l'employeur »,<br><b>et</b> ${esc(e.nom)}, ci-après « le/la salarié(e) ».</p>
   <p>Il a été convenu ce qui suit, dans le respect du Code du travail de Côte d'Ivoire et de la convention collective applicable.</p>
   <p><b>Article 1 — Engagement.</b> Le/la salarié(e) est engagé(e) en qualité de <b>${esc(e.poste || "—")}</b>${e.service ? ", au sein du service " + esc(e.service) : ""}, à compter du <b>${debut}</b>.</p>
   <p><b>Article 2 — Durée.</b> ${e.contrat === "CDI" ? "Le présent contrat est conclu pour une durée indéterminée." : "Le présent contrat est conclu pour une durée déterminée, jusqu'au <b>" + (e.fin ? fr(e.fin) : "……/……/………") + "</b>. Motif du recours : ………………………………"}</p>
   <p><b>Article 3 — Période d'essai.</b> ……… mois, renouvelable une fois dans les conditions prévues par la loi.</p>
   <p><b>Article 4 — Rémunération.</b> Salaire mensuel brut de <b>${sal}</b>, versé chaque mois, auquel s'ajoutent les primes et indemnités prévues par la convention collective.</p>
   <p><b>Article 5 — Durée du travail.</b> Selon l'horaire collectif de l'entreprise, dans la limite de la durée légale.</p>
   <p><b>Article 6 — Lieu de travail.</b> ${esc(o.ville || "…………………")}.</p>
   <p><b>Article 7 — Congés.</b> Le/la salarié(e) bénéficie des congés payés prévus par la loi ; ses demandes se font sur Excellent HR.</p>
   <p><b>Article 8 — Obligations.</b> Le/la salarié(e) respecte le règlement intérieur, les consignes d'hygiène, de sécurité et d'environnement, et la confidentialité.</p>${sign}`;
  modal(`<div class="doc"><img src="assets/logo.png" style="height:46px" alt="">${corps}<p class="small muted no-print" style="margin-top:18px">Modèle généré à partir du dossier : relisez-le, complétez les pointillés et faites-le valider (juriste ou inspection du travail) avant signature.</p></div>
  <div class="row no-print" style="margin-top:12px"><span class="sp"></span><button class="btn ghost" onclick="closeModal()">Fermer</button><button class="btn" onclick="window.print()">Imprimer / PDF</button></div>`);
}

/* ============ CVthèque (entreprise) ============ */
let CVT = null, filtreCVT = { q: "", offre: "", min: 0, ville: "" };
VIEWS.cvtheque = async () => {
  const offres = await SB.lire("offres", "org_id=eq." + ME.org.id + "&select=id,titre,statut&order=cree_le.desc");
  const cands = offres.length ? await SB.lire("candidatures", "offre_id=" + inListe(offres.map((o) => o.id)) + "&order=cree_le.desc") : [];
  const uids = [...new Set(cands.map((c) => c.user_id).filter(Boolean))];
  const [profils, cvs] = uids.length ? await Promise.all([SB.lire("profils", "id=" + inListe(uids)), SB.lire("cv", "user_id=" + inListe(uids)).catch(() => [])]) : [[], []];
  const P = Object.fromEntries(profils.map((p) => [p.id, p])), CVS = Object.fromEntries(cvs.map((c) => [c.user_id, c]));
  const pers = new Map();
  cands.forEach((c) => {
    const k = c.user_id || "ext:" + c.id;
    if (!pers.has(k)) {
      const brut = c.cv || (c.user_id && CVS[c.user_id] ? Object.assign({}, CVS[c.user_id].contenu, { modele: (CVS[c.user_id].contenu.mise || {}).modele || CVS[c.user_id].modele, couleur: (CVS[c.user_id].contenu.mise || {}).couleur || CVS[c.user_id].couleur }) : null);
      const p = P[c.user_id], cv = brut ? cvNormaliser(brut) : null;
      const nom = c.externe ? c.externe.nom : nomComplet(p);
      pers.set(k, { k, nom, p, cv, brut, cands: [], ville: (cv && cv.contact.ville) || (p && p.ville) || "", tel: (p && p.telephone) || (c.externe && c.externe.telephone) || "", email: (c.externe && c.externe.email) || (cv && cv.contact.email) || "" });
    }
    pers.get(k).cands.push(c);
  });
  const L = [...pers.values()].map((x) => Object.assign(x, { score: Math.max(-1, ...x.cands.map((c) => c.score_global ?? c.score_cv ?? -1)), texte: nrm([x.nom, x.ville, x.p?.formation, x.cv ? texteCV(x.cv) + " " + (x.cv.langues || []).map((l) => l.langue + " " + (l.niveau || "")).join(" ") + " " + (x.cv.interets || []).join(" ") : "", ...x.cands.flatMap((c) => (c.analyse_cv?.competences?.trouvees || []))].join(" ")) }));
  CVT = { offres, L };
  const villes = [...new Set(L.map((x) => x.ville).filter(Boolean))].sort();
  return `<div class="entete"><div><h1>CVthèque</h1><p class="sub">${L.length} candidat(e)s · tous les CV reçus par ${esc(ME.org.nom)}</p></div>${btnExport("exporterCVT()")}</div>
  <div class="card filtres-cvt">
   <input type="search" id="cvt-q" placeholder="Compétence, diplôme, logiciel, nom… (ex. : HSE Excel anglais)" value="${esc(filtreCVT.q)}" oninput="filtreCVT.q=this.value;majCVT()">
   <select onchange="filtreCVT.offre=this.value;majCVT()"><option value="">Toutes les offres</option>${offres.map((o) => `<option value="${o.id}" ${filtreCVT.offre === o.id ? "selected" : ""}>${esc(o.titre)}</option>`).join("")}</select>
   <select onchange="filtreCVT.ville=this.value;majCVT()"><option value="">Toutes les villes</option>${villes.map((v) => `<option ${filtreCVT.ville === v ? "selected" : ""}>${esc(v)}</option>`).join("")}</select>
   <select onchange="filtreCVT.min=+this.value;majCVT()">${[0, 40, 50, 60, 70, 80].map((s) => `<option value="${s}" ${filtreCVT.min === s ? "selected" : ""}>${s ? "Score ≥ " + s : "Tous les scores"}</option>`).join("")}</select>
  </div>
  <div id="cvt">${listeCVT()}</div>`;
};
function filtrerCVT() {
  const mots = nrm(filtreCVT.q).split(/\s+/).filter((m) => m.length > 1);
  return CVT.L.filter((x) => mots.every((m) => x.texte.includes(m)) && (!filtreCVT.offre || x.cands.some((c) => c.offre_id === filtreCVT.offre)) && (!filtreCVT.ville || x.ville === filtreCVT.ville) && (!filtreCVT.min || x.score >= filtreCVT.min))
    .sort((a, b) => b.score - a.score);
}
function listeCVT() {
  const l = filtrerCVT(), tit = (id) => CVT.offres.find((o) => o.id === id)?.titre || "";
  if (!l.length) return `<div class="card vide">${CVT.L.length ? "Aucun CV ne correspond à cette recherche." : "Les CV reçus (candidatures et CV ajoutés à la main) apparaîtront ici."}</div>`;
  return `<p class="small muted">${l.length} résultat(s)${l.length > 60 ? " · 60 premiers affichés : affinez la recherche" : ""}</p><div class="grid cvt-grille">${l.slice(0, 60).map((x) => {
    const comp = (x.cv?.competences || []).slice(0, 6), c0 = x.cands[0];
    return `<div class="card cvt-carte"><div class="row" style="align-items:flex-start">${carre(x.score >= 0 ? x.score : null)}<div class="sp"><b>${esc(x.nom)}</b><div class="small muted">${esc([x.cv?.titre || x.p?.formation, x.ville].filter(Boolean).join(" · ") || "—")}</div></div></div>
     ${comp.length ? `<div class="puces-cv">${comp.map((k) => `<span class="pc">${esc(k)}</span>`).join("")}</div>` : ""}
     <div class="small" style="margin-top:8px">${x.cands.map((c) => `<span class="pill p-gray" style="margin:2px 4px 2px 0">${esc(tit(c.offre_id))}</span>`).join("")}</div>
     <div class="row" style="margin-top:10px;gap:6px">${x.brut ? `<button class="btn sm" onclick="voirCVT('${x.k}')">${ico("cv", 14)} Voir le CV</button>` : '<span class="small muted">Pas de CV détaillé</span>'}
      <button class="btn sm ghost" onclick="offreChoisie='${c0.offre_id}';go('recruteur')">Candidature</button>
      ${APP.maj && c0.user_id ? `<button class="ico-btn" title="Écrire" onclick="ouvrirConversation('${c0.id}')">${ico("bulle", 15)}</button>` : ""}</div></div>`;
  }).join("")}</div>`;
}
function majCVT() { $("#cvt").innerHTML = listeCVT(); }
function voirCVT(k) {
  const x = CVT.L.find((y) => y.k === k); if (!x || !x.brut) return;
  const html = rendreCV(x.cv, miseDe({ modele: x.brut.modele, couleur: x.brut.couleur, forme: x.brut.forme }), x.nom);
  const m = modal(`<div class="row" style="margin-bottom:10px"><h2 class="sp" style="margin:0">${esc(x.nom)}</h2><button class="btn sm" id="btn-imprimer-cv">Imprimer / PDF</button><button class="btn ghost sm" onclick="closeModal()">Fermer</button></div><div class="cv-apercu">${html}</div>`);
  m.querySelector(".modal").classList.add("large");
  m.querySelector("#btn-imprimer-cv").onclick = () => imprimerCV(html);
  ajusterApercus();
}
function exporterCVT() {
  const tit = (id) => CVT.offres.find((o) => o.id === id)?.titre || "";
  exporterCSV("cvtheque-" + ME.org.nom, ["Nom", "Titre / formation", "Ville", "Téléphone", "E-mail", "Meilleur score", "Compétences", "Offres"],
    filtrerCVT().map((x) => [x.nom, x.cv?.titre || x.p?.formation || "", x.ville, x.tel, x.email, x.score >= 0 ? x.score : "", (x.cv?.competences || []).join(", "), x.cands.map((c) => tit(c.offre_id)).join(" | ")]));
}

/* ============ Exports Excel ============ */
function exporterCandidatures() {
  const o = PRE.o;
  exporterCSV("candidatures-" + o.titre, ["Rang", "Nom", "Téléphone", "E-mail", "Score global", "Score CV", "Entretien", "Statut", "Short-list", "Diplôme vérifié", "Compétences trouvées", "Compétences manquantes", "Années d'expérience", "Reçu le"],
    PRE.toutes.slice().sort((a, b) => (a.rang ?? 999) - (b.rang ?? 999)).map((c) => { const p = PRE.profils[c.user_id], a = c.analyse_cv || {}; return [c.rang ?? "", nomCand(c), p?.telephone || c.externe?.telephone || "", c.externe?.email || "", scoreCand(c) ?? "", c.score_cv ?? "", c.scores ? scoreDe(c, o.poids) : "", c.statut, c.shortlist ? "oui" : "", PRE.verifies.has(c.user_id) ? "oui" : "", (a.competences?.trouvees || []).join(", "), (a.competences?.manquantes || []).join(", "), a.experience ? String(a.experience.annees).replace(".", ",") : "", fr(c.cree_le)]; }));
}
function exporterPersonnel() {
  exporterCSV("personnel-" + ME.org.nom, ["Nom", "Poste", "Service", "Contrat", "Entrée", "Fin du contrat", "Solde de congés (j)", "Salaire", "Compte relié", "Recruté via Excellent HR"],
    RH.employes.map((e) => [e.nom, e.poste, e.service, e.contrat, fr(e.debut || e.cree_le), e.fin ? fr(e.fin) : "", e.solde, e.salaire ?? "", e.user_id ? "oui" : "non", e.candidature_id ? "oui" : "non"]));
}
function exporterConges() {
  const nomE = (id) => RH.employes.find((e) => e.id === id)?.nom || "";
  exporterCSV("conges-" + ME.org.nom, ["Salarié", "Du", "Au", "Jours ouvrés", "Motif", "Statut", "Demandé le", "Décidé le"],
    RH.conges.map((c) => [nomE(c.employe_id), fr(c.du), fr(c.au), c.jours, c.motif, c.statut, fr(c.cree_le), c.decide_le ? fr(c.decide_le) : ""]));
}
async function exporterDiplomes(b) {
  const d = await occupe(b, SB.lire("diplomes", "ecole_id=eq." + ME.org.id + "&order=cree_le.desc"));
  const ids = [...new Set(d.map((x) => x.user_id))], p = ids.length ? await SB.lire("profils", "id=" + inListe(ids)) : [];
  const P = Object.fromEntries(p.map((x) => [x.id, x]));
  exporterCSV("diplomes-" + ME.org.nom, ["Nom", "Téléphone", "Diplôme", "Filière", "Année", "Statut", "Déclaré le"],
    d.map((x) => [nomComplet(P[x.user_id]), P[x.user_id]?.telephone || "", x.intitule, x.filiere, x.annee || "", x.statut === "valide" ? "Validé" : x.statut === "refuse" ? "Non reconnu" : "En attente", fr(x.cree_le)]));
}

/* ============ Pages légales, consentement, mes données ============ */
const CONTACT = () => (window.EHR_CONFIG && window.EHR_CONFIG.contact) || "";
const RESPONSABLE = () => (window.EHR_CONFIG && window.EHR_CONFIG.responsable) || "Excellent HR (Kouadio N'goran Henri-Joel), Abidjan, Côte d'Ivoire";
function piedLegal() {
  return `<p class="small muted pied-legal"><a href="#" onclick="go('cgu');return false">Conditions d'utilisation</a> · <a href="#" onclick="go('confidentialite');return false">Confidentialité et données personnelles</a>${CONTACT() ? ` · <a href="mailto:${esc(CONTACT())}">Contact</a>` : ""}</p>`;
}
const retourLegal = () => `<button class="btn ghost sm" onclick="go(ME ? 'profil' : 'accueil')">← Retour</button>`;
VIEWS.cgu = async () => `<div class="legal card">${retourLegal()}
<h1>Conditions générales d'utilisation</h1><p class="small muted">Version du 7 décembre 2026</p>
<h3>1. Objet</h3><p>Excellent HR est une plateforme qui met en relation des diplômés et étudiants, des écoles et universités, et des entreprises, pour le recrutement puis la gestion du personnel. Les présentes conditions encadrent l'utilisation de la plateforme. Créer un compte vaut acceptation de ces conditions.</p>
<h3>2. Éditeur</h3><p>${esc(RESPONSABLE())}.${CONTACT() ? ` Contact : <a href="mailto:${esc(CONTACT())}">${esc(CONTACT())}</a>.` : ""}</p>
<h3>3. Comptes</h3><p>Chaque utilisateur crée un compte personnel avec une adresse e-mail valide et un mot de passe qu'il garde secret. Les informations saisies doivent être exactes. Un compte entreprise ou école agit pour le compte de son organisation : la personne qui le crée déclare en avoir le droit.</p>
<h3>4. Règles d'usage</h3><ul><li>Publier uniquement des offres réelles, conformes à la loi, sans critère discriminatoire (sexe, âge, origine, religion, handicap, opinions, apparence…).</li><li>Ne pas déclarer de faux diplôme, ni de fausses expériences.</li><li>Utiliser les CV et coordonnées des candidats uniquement pour le recrutement concerné, jamais pour démarcher ou revendre.</li><li>Rester courtois dans la messagerie ; ne jamais demander d'argent à un candidat.</li></ul>
<p>En cas d'abus, l'administrateur peut suspendre un compte ou une organisation.</p>
<h3>5. Entretien assisté par l'IA et analyse des CV</h3><p>Les scores (analyse du CV, entretien) sont des aides à la décision. Ils ne prennent en compte que le contenu écrit des réponses et des CV. Aucun candidat n'est rejeté automatiquement : chaque décision est prise par un recruteur, qui reste responsable de ses choix.</p>
<h3>6. Diplômes vérifiés</h3><p>Le badge « Diplôme vérifié » signifie que l'école désignée a confirmé le diplôme déclaré. L'école est seule responsable de cette vérification.</p>
<h3>7. Gestion du personnel</h3><p>Les modèles de documents (contrats, attestations, certificats) sont fournis à titre d'aide : l'employeur les relit, les complète et en reste responsable. Les règles de congés appliquées (jours ouvrés, jours fériés fixes) ne remplacent pas la convention collective de l'entreprise.</p>
<h3>8. Disponibilité</h3><p>La plateforme est fournie en l'état. Nous faisons le nécessaire pour qu'elle reste disponible et sûre, sans pouvoir garantir l'absence totale d'interruption.</p>
<h3>9. Suppression du compte</h3><p>Chacun peut supprimer son compte à tout moment depuis son Profil. Les données sont alors effacées, sauf celles que la loi oblige à conserver.</p>
<h3>10. Droit applicable</h3><p>Les présentes conditions sont soumises au droit ivoirien. En cas de litige, une solution amiable est recherchée avant toute action devant les juridictions d'Abidjan.</p>
${ME && APP.maj && !ME.profil.cgu_le ? `<button class="btn" onclick="accepterCGU(this)">J'accepte les conditions d'utilisation</button>` : ""}</div>`;
VIEWS.confidentialite = async () => `<div class="legal card">${retourLegal()}
<h1>Confidentialité et données personnelles</h1><p class="small muted">Version du 7 décembre 2026</p>
<h3>Responsable du traitement</h3><p>${esc(RESPONSABLE())}.${CONTACT() ? ` Pour exercer vos droits : <a href="mailto:${esc(CONTACT())}">${esc(CONTACT())}</a>.` : " Pour exercer vos droits, utilisez votre Profil (export, suppression) ou écrivez à l'éditeur."}</p>
<p>Ce traitement est soumis à la loi n° 2013-450 du 19 juin 2013 relative à la protection des données à caractère personnel. L'autorité de protection est l'ARTCI (Autorité de Régulation des Télécommunications/TIC de Côte d'Ivoire).</p>
<h3>Données collectées</h3><ul><li><b>Compte :</b> nom, prénoms, e-mail, téléphone, ville, type de compte.</li><li><b>Candidats :</b> CV (parcours, expériences, compétences, photo si vous l'ajoutez), diplômes déclarés, candidatures, réponses à l'entretien écrit, messages, rendez-vous.</li><li><b>Salariés :</b> poste, contrat, congés, documents déposés par l'employeur ou par vous.</li><li><b>Technique :</b> session de connexion gardée sur votre appareil. Aucun cookie publicitaire, aucun traceur.</li></ul>
<h3>Pourquoi</h3><p>Permettre la candidature et le recrutement, la vérification des diplômes par les écoles, puis la gestion administrative du personnel (congés, documents). Base : votre consentement à l'inscription et l'exécution du service demandé.</p>
<h3>Qui voit vos données</h3><ul><li>Une entreprise voit votre profil et votre CV <b>seulement si vous avez postulé chez elle</b>.</li><li>Une école voit les informations du diplôme que vous lui avez déclaré.</li><li>Votre employeur voit votre dossier salarié.</li><li>Aucune donnée n'est vendue ni cédée à des tiers. Les règles d'accès sont appliquées par la base de données elle-même.</li></ul>
<h3>Hébergement</h3><p>Les données sont stockées chez Supabase (base PostgreSQL), dans la région choisie pour le projet. Si la notation des entretiens par l'IA est activée, le texte des réponses est transmis au fournisseur d'IA uniquement pour calculer le score, sans votre nom.</p>
<h3>Durée de conservation</h3><p>Tant que votre compte existe. Les candidatures sont supprimées avec le compte. Les documents RH sont conservés par l'employeur selon ses obligations légales.</p>
<h3>Vos droits</h3><p>Accès, rectification, opposition et suppression. Depuis votre Profil : modifier vos informations, <b>télécharger toutes vos données</b> (fichier JSON), supprimer votre compte. Vous pouvez aussi saisir l'ARTCI.</p>
<h3>Sécurité</h3><p>Connexion chiffrée (HTTPS), mots de passe jamais visibles, cloisonnement entre entreprises, écoles et candidats, journalisation des décisions importantes.</p></div>`;
async function accepterCGU(b) { await occupe(b, SB.rpc("accepter_cgu"), "Merci, conditions acceptées"); ME.profil.cgu_le = new Date().toISOString(); go(pageDepart()); }
function bandeauCGU() {
  if (!ME || !APP.maj || ME.profil.cgu_le || ["cgu", "confidentialite"].includes(page)) return "";
  return `<div class="alert gold" style="margin-bottom:14px"><div class="row"><div class="sp"><b>Nouvelles conditions d'utilisation</b><div class="small">Merci de lire et d'accepter les <a href="#" onclick="go('cgu');return false">conditions d'utilisation</a> et la <a href="#" onclick="go('confidentialite');return false">politique de confidentialité</a>.</div></div><button class="btn sm" onclick="accepterCGU(this)">J'accepte</button></div></div>`;
}
async function exporterMesDonnees(b) {
  const d = await occupe(b, SB.rpc("exporter_mes_donnees"), "Vos données sont téléchargées");
  telecharger("mes-donnees-excellent-hr-" + new Date().toISOString().slice(0, 10) + ".json", new Blob([JSON.stringify(d, null, 2)], { type: "application/json" }));
}
function carteDonnees() {
  return `<div class="card" style="margin-top:14px"><h3>Mes données et l'application</h3>
   ${APP.maj ? `<p class="small muted" style="margin-top:0">Téléchargez tout ce qu'Excellent HR garde sur vous (profil, CV, candidatures, messages, congés…).</p><button class="btn ghost sm" onclick="exporterMesDonnees(this)">${ico("telecharger", 15)} Télécharger mes données</button>` : ""}
   <div class="row" style="margin-top:10px;gap:8px"><button class="btn ghost sm" onclick="installerApp()">${ico("installer", 15)} Installer l'application</button></div>
   ${piedLegal()}</div>`;
}

/* ============ Compte bloqué / mise à jour manquante ============ */
function pasEncore() {
  return `<div class="card vide"><h3>Fonction bientôt disponible</h3><p class="small muted">L'administrateur doit lancer une fois <b>supabase/mise-a-jour-app-complete.sql</b> dans Supabase (SQL Editor).</p></div>`;
}
function ecranBloque() {
  return `<div class="phone"><div class="card" style="text-align:center">${ico("bouclier", 38)}<h2>Compte suspendu</h2><p class="muted">Votre compte a été suspendu par l'administrateur d'Excellent HR. ${CONTACT() ? `Écrivez à <a href="mailto:${esc(CONTACT())}">${esc(CONTACT())}</a> pour en savoir plus.` : ""}</p><button class="btn ghost" onclick="deconnexion()">Se déconnecter</button></div></div>`;
}

/* ============ Espace administrateur ============ */
let ADM = { onglet: "comptes", q: "" };
VIEWS.admin = async () => {
  if (!ME.admin) return `<div class="card vide">Réservé à l'administrateur.</div>`;
  const [s, comptes, orgs] = await Promise.all([SB.rpc("admin_stats"), SB.rpc("admin_comptes", { p_q: ADM.q }), SB.rpc("admin_organisations")]);
  ADM.comptes = comptes; ADM.orgs = orgs;
  const max = Math.max(1, ...s.par_jour.map((x) => x.n));
  const T = { candidat: "Candidat", entreprise: "Entreprise", ecole: "École" };
  return `<div class="entete"><div><h1>Administration</h1><p class="sub">Vue d'ensemble d'Excellent HR</p></div>${btnExport("exporterAdmin()")}</div>
  <div class="grid g4">${tuile(s.comptes, "comptes (" + s.nouveaux_7j + " cette semaine)", "profil")}${tuile(s.entreprises + " / " + s.ecoles, "entreprises / écoles", "orga")}${tuile(s.offres_ouvertes, "offres ouvertes", "offres")}${tuile(s.embauches, "recrutements", "coche")}</div>
  <div class="grid g-tdb" style="margin-top:16px">
   <div class="card"><h3>Inscriptions des 14 derniers jours</h3><div class="histo">${s.par_jour.map((x) => `<div title="${fr(x.j)} : ${x.n}"><i style="height:${Math.round(x.n / max * 100)}%"></i><span>${x.j.slice(8)}</span></div>`).join("")}</div></div>
   <div class="card"><h3>Activité</h3>
    <div class="ligne"><span class="sp">Candidats / recruteurs / écoles</span><b>${s.candidats} / ${s.recruteurs} / ${s.ecoles_comptes}</b></div>
    <div class="ligne"><span class="sp">Candidatures · entretiens passés</span><b>${s.candidatures} · ${s.entretiens}</b></div>
    <div class="ligne"><span class="sp">Diplômes vérifiés</span><b>${s.diplomes_valides}</b></div>
    <div class="ligne"><span class="sp">Salariés gérés</span><b>${s.salaries}</b></div>
    <div class="ligne"><span class="sp">Comptes bloqués</span><b style="color:${s.bloques ? "var(--red)" : "inherit"}">${s.bloques}</b></div></div>
  </div>
  <div class="card" style="margin-top:16px">
   <div class="onglets"><button class="${ADM.onglet === "comptes" ? "on" : ""}" onclick="ADM.onglet='comptes';render()">Comptes</button><button class="${ADM.onglet === "orgs" ? "on" : ""}" onclick="ADM.onglet='orgs';render()">Organisations</button></div>
   ${ADM.onglet === "comptes" ? `<div class="barre-recherche" style="margin:10px 0"><input type="search" id="adm-q" placeholder="Nom, e-mail, organisation…" value="${esc(ADM.q)}" onkeydown="if(event.key==='Enter'){ADM.q=this.value.trim();render()}"><button class="btn" onclick="ADM.q=$('#adm-q').value.trim();render()">Rechercher</button></div>
   <div style="overflow-x:auto"><table><tr><th>Nom</th><th>E-mail</th><th>Type</th><th>Organisation</th><th>Inscrit le</th><th></th></tr>${comptes.map((c) => `<tr><td><b>${esc(c.nom || "—")}</b>${c.admin ? ' <span class="pill p-navy">admin</span>' : ""}${c.bloque ? ' <span class="pill p-red">bloqué</span>' : ""}</td><td class="small">${esc(c.email || "")}</td><td>${T[c.type] || c.type}</td><td class="small">${esc(c.organisation || "")}</td><td class="small">${fr(c.cree_le)}</td><td>${c.id === ME.id ? "" : `<button class="btn sm ${c.bloque ? "ghost" : "red"}" onclick="bloquer('${c.id}',${!c.bloque},this)">${c.bloque ? "Débloquer" : "Bloquer"}</button>`}</td></tr>`).join("")}</table>${comptes.length >= 200 ? '<p class="small muted">200 comptes affichés au plus : utilisez la recherche.</p>' : ""}</div>`
    : `<div style="overflow-x:auto;margin-top:10px"><table><tr><th>Organisation</th><th>Type</th><th>Membres</th><th>Offres</th><th>Candidatures</th><th>Salariés / diplômes</th><th></th></tr>${orgs.map((o) => `<tr><td><b>${esc(o.nom)}</b>${o.suspendue ? ' <span class="pill p-red">suspendue</span>' : ""}<div class="small muted">${esc([o.ville, o.secteur].filter(Boolean).join(" · "))} · ${fr(o.cree_le)}</div></td><td>${o.type === "ecole" ? "École" : "Entreprise"}</td><td>${o.membres}</td><td>${o.offres}</td><td>${o.candidatures}</td><td>${o.type === "ecole" ? o.diplomes : o.salaries}</td><td><button class="btn sm ${o.suspendue ? "ghost" : "red"}" onclick="suspendre('${o.id}',${!o.suspendue},this)">${o.suspendue ? "Réactiver" : "Suspendre"}</button></td></tr>`).join("")}</table></div>`}
  </div>
  <p class="small muted" style="margin-top:12px">Bloquer un compte l'empêche de se connecter et d'agir. Suspendre une organisation masque ses offres et bloque les nouvelles publications. Ajoutez un autre administrateur dans Supabase (voir README).</p>`;
};
async function bloquer(id, oui, b) {
  if (oui && !b.dataset.ok) { b.dataset.ok = 1; b.textContent = "Confirmer le blocage"; return; }
  await occupe(b, SB.rpc("admin_bloquer", { p_user: id, p_bloque: oui }), oui ? "Compte bloqué" : "Compte débloqué"); render();
}
async function suspendre(id, oui, b) {
  if (oui && !b.dataset.ok) { b.dataset.ok = 1; b.textContent = "Confirmer"; return; }
  await occupe(b, SB.rpc("admin_suspendre", { p_org: id, p_suspendue: oui }), oui ? "Organisation suspendue" : "Organisation réactivée"); render();
}
function exporterAdmin() {
  if (ADM.onglet === "orgs") return exporterCSV("organisations", ["Nom", "Type", "Ville", "Secteur", "Membres", "Offres", "Candidatures", "Salariés", "Diplômes", "Suspendue", "Créée le"], ADM.orgs.map((o) => [o.nom, o.type, o.ville, o.secteur, o.membres, o.offres, o.candidatures, o.salaries, o.diplomes, o.suspendue ? "oui" : "", fr(o.cree_le)]));
  exporterCSV("comptes", ["Nom", "E-mail", "Type", "Organisation", "Bloqué", "Inscrit le"], ADM.comptes.map((c) => [c.nom, c.email, c.type, c.organisation || "", c.bloque ? "oui" : "", fr(c.cree_le)]));
}

/* ============ Application installable (PWA) ============ */
let invitationInstall = null;
window.addEventListener("beforeinstallprompt", (e) => { e.preventDefault(); invitationInstall = e; });
function installerApp() {
  if (invitationInstall) { invitationInstall.prompt(); invitationInstall.userChoice.finally(() => (invitationInstall = null)); return; }
  if (window.matchMedia && window.matchMedia("(display-mode: standalone)").matches) return toast("L'application est déjà installée sur cet appareil.");
  const ios = /iphone|ipad|ipod/i.test(navigator.userAgent);
  modal(`<h2>Installer Excellent HR</h2>${ios ? `<p>Sur iPhone ou iPad, dans Safari : touchez <b>Partager</b> (le carré avec une flèche), puis <b>« Sur l'écran d'accueil »</b>.</p>` : `<p>Dans Chrome ou Edge : ouvrez le menu <b>⋮</b> puis <b>« Installer l'application »</b> ou <b>« Ajouter à l'écran d'accueil »</b>.</p>`}<p class="small muted">L'icône Excellent HR apparaît ensuite sur votre écran d'accueil et l'application s'ouvre en plein écran, comme une application du store.</p><div class="row"><span class="sp"></span><button class="btn" onclick="closeModal()">Compris</button></div>`);
}
if ("serviceWorker" in navigator && (location.protocol === "https:" || location.hostname === "localhost")) {
  window.addEventListener("load", () => navigator.serviceWorker.register("sw.js").catch(() => { }));
}
