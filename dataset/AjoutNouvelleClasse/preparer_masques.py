"""
Découpe les visages d'un dataset Roboflow de masques (export YOLOv8) et les range
par catégorie pour le prototype de personnalisation :
    <dest>/apprentissage/{avec,sans,mal_porte}/   ← split train
    <dest>/test/{avec,sans,mal_porte}/            ← splits valid + test (rien n'est entraîné ici,
                                                    donc valid ne sert à rien d'autre)
Chaque visage est élargi d'une marge (20 % par défaut) pour ressembler à la découpe
de la tête que fera l'application à partir de la boîte de la personne.
"""
import argparse
import random
from pathlib import Path

import yaml
from PIL import Image


def categorie(nom):
    """Range une classe du dataset dans avec / sans / mal_porte, d'après son nom."""
    n = nom.lower().replace("-", "_").replace(" ", "_")
    if any(m in n for m in ("incorrect", "improper", "wrong", "weared")):
        return "mal_porte"
    if any(m in n for m in ("without", "no_mask", "nomask", "unmasked")):
        return "sans"
    if "mask" in n:
        return "avec"
    return None


def lire_classes(source, forcer):
    noms = yaml.safe_load((source / "data.yaml").read_text(encoding="utf-8"))["names"]
    if isinstance(noms, dict):
        noms = [noms[k] for k in sorted(noms)]
    correspondance = {i: categorie(n) for i, n in enumerate(noms)}
    for paire in forcer:                       # ex. --forcer 2=mal_porte
        i, c = paire.split("=")
        correspondance[int(i)] = None if c == "ignorer" else c
    print("Classes du dataset :")
    for i, n in enumerate(noms):
        print(f"  {i} {n:30s} -> {correspondance[i] or 'ignorée'}")
    return correspondance


def candidats(source, split, correspondance, marge, taille_min):
    """Liste (image, boîte élargie, catégorie, nom) pour tous les visages d'un split."""
    dossier_img = source / split / "images"
    res = []
    for lbl in sorted((source / split / "labels").glob("*.txt")):
        img = next((p for e in (".jpg", ".jpeg", ".png") if (p := dossier_img / (lbl.stem + e)).exists()), None)
        if img is None:
            continue
        with Image.open(img) as im:
            W, H = im.size
        for k, ligne in enumerate(lbl.read_text().split("\n")):
            v = ligne.split()
            if len(v) < 5 or correspondance.get(int(v[0])) is None:
                continue
            cx, cy, w, h = (float(x) for x in v[1:5])
            w, h = w * W * (1 + 2 * marge), h * H * (1 + 2 * marge)
            if min(w, h) < taille_min:           # visage trop petit : inutilisable
                continue
            boite = (max(0, cx * W - w / 2), max(0, cy * H - h / 2),
                     min(W, cx * W + w / 2), min(H, cy * H + h / 2))
            res.append((img, boite, correspondance[int(v[0])], f"{lbl.stem[:40]}_{k}"))
    return res


def ranger(liste, dest, maximum, graine):
    random.Random(graine).shuffle(liste)
    compte = {}
    for img, boite, cat, nom in liste:
        if compte.get(cat, 0) >= maximum:
            continue
        sortie = dest / cat
        sortie.mkdir(parents=True, exist_ok=True)
        with Image.open(img) as im:
            im.convert("RGB").crop(boite).save(sortie / f"{nom}.jpg", quality=90)
        compte[cat] = compte.get(cat, 0) + 1
    return dict(sorted(compte.items()))


def main():
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument("--source", required=True, help="Dossier du dataset dézippé (avec data.yaml)")
    p.add_argument("--dest", default=".")
    p.add_argument("--marge", type=float, default=0.20)
    p.add_argument("--taille-min", type=int, default=40, help="Côté minimal d'un visage découpé, en pixels")
    p.add_argument("--max-apprentissage", type=int, default=300)
    p.add_argument("--max-test", type=int, default=100)
    p.add_argument("--graine", type=int, default=0)
    p.add_argument("--forcer", nargs="*", default=[], help="Corriger une classe : 2=mal_porte, 3=ignorer")
    a = p.parse_args()

    source, dest = Path(a.source), Path(a.dest)
    correspondance = lire_classes(source, a.forcer)
    splits_test = [s for s in ("valid", "test") if (source / s / "labels").exists()]

    for splits, sous_dossier, maximum in [(["train"], "apprentissage", a.max_apprentissage),
                                          (splits_test, "test", a.max_test)]:
        liste = [c for s in splits for c in candidats(source, s, correspondance, a.marge, a.taille_min)]
        compte = ranger(liste, dest / sous_dossier, maximum, a.graine)
        print(f"{sous_dossier} (depuis {' + '.join(splits)}) : {compte}")


if __name__ == "__main__":
    main()
