# Applique une mise à jour envoyée sous forme de fichier compressé (outils/maj/patch.b64).
# Chaque fichier est vérifié par son empreinte avant et après : à la moindre différence, rien n'est modifié.
# Types de changements : "ops" (modification d'un fichier texte), "full" (texte complet), "bin" (fichier binaire, ex. image).
import base64, gzip, json, re, hashlib, os, sys

P = json.loads(gzip.decompress(base64.b64decode(open("outils/maj/patch.b64").read())))
morceaux = lambda t: re.split(r"(?<=\n)|(?<=\],)", t)
empreinte = lambda t: hashlib.sha256(t.encode()).hexdigest()[:16]
empreinte_bin = lambda b: hashlib.sha256(b).hexdigest()[:16]
nouveaux = {}
for f, p in P.items():
    if "bin" in p:
        b = base64.b64decode(p["bin"])
        if empreinte_bin(b) != p["sha"]:
            sys.exit("Résultat incorrect : " + f)
        nouveaux[f] = b
        continue
    if "full" in p:
        b = p["full"]
    else:
        a = open(f, encoding="utf8", newline="").read()
        if empreinte(a) != p["base"]:
            sys.exit("Fichier différent de celui attendu : " + f)
        t = morceaux(a)
        for i1, i2, texte in reversed(p["ops"]):
            t[i1:i2] = [texte]
        b = "".join(t)
    if empreinte(b) != p["sha"]:
        sys.exit("Résultat incorrect : " + f)
    nouveaux[f] = b
for f, b in nouveaux.items():
    os.makedirs(os.path.dirname(f) or ".", exist_ok=True)
    if isinstance(b, bytes):
        open(f, "wb").write(b)
    else:
        open(f, "w", encoding="utf8", newline="").write(b)
    print("mis à jour :", f)
os.remove("outils/maj/patch.b64")
