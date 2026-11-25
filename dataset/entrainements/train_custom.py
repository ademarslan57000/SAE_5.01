import argparse
from pathlib import Path

import ultralytics
from ultralytics import YOLO

VERSION_ATTENDUE = "8.4.192"


def lire_arguments():
    p = argparse.ArgumentParser(description="Entraîne, exporte et évalue le modèle EPI.")
    p.add_argument("--data", required=True, help="Chemin du data.yaml du dataset")
    p.add_argument("--name", required=True, help="Nom du run, par exemple run4")
    p.add_argument("--project", default="/content/drive/MyDrive/Modele_EPI",
                   help="Dossier où ranger les runs (sur le Drive, pour ne rien perdre)")
    p.add_argument("--model", default="yolo11n.pt", help="Modèle de départ")
    p.add_argument("--imgsz", type=int, default=640, help="Taille des images (640 conseillé après tests)")
    p.add_argument("--epochs", type=int, default=50)
    p.add_argument("--patience", type=int, default=40, help="Arrêt si plus de progrès pendant n epochs")
    p.add_argument("--batch", type=int, default=16)
    p.add_argument("--seed", type=int, default=0, help="Graine aléatoire (0, comme pour le run 4)")
    return p.parse_args()


def verifier_version():
    version = ultralytics.__version__
    print(f"Ultralytics {version}")
    if version != VERSION_ATTENDUE:
        print(f"ATTENTION : le dernier run effectif a été fait avec la version {VERSION_ATTENDUE}. "
              f"Si votre version est infèrieure : pip install ultralytics=={VERSION_ATTENDUE}")


def entrainer(args):
    print(f"\n--- 1. Entraînement : {args.model}, {args.imgsz} px ---")
    modele = YOLO(args.model)
    modele.train(data=args.data, epochs=args.epochs, patience=args.patience, imgsz=args.imgsz,
                 batch=args.batch, seed=args.seed, project=args.project, name=args.name)
    dossier = Path(modele.trainer.save_dir)
    print(f"Run enregistré dans {dossier}")
    return dossier


def exporter(best_pt, args):
    print("\n--- 2. Export pour le téléphone ---")
    modele = YOLO(str(best_pt))
    float32 = Path(modele.export(format="tflite", imgsz=args.imgsz))
    int8 = Path(modele.export(format="tflite", imgsz=args.imgsz, int8=True, data=args.data))
    return float32, int8


def evaluer(chemin, args, nom):
    print(f"\n--- 3. Évaluation de {chemin.name} sur le split test ---")
    resultats = YOLO(str(chemin)).val(data=args.data, split="test", imgsz=args.imgsz,
                                       project=args.project, name=f"{args.name}_eval_{nom}")
    return resultats.box.map50, resultats.box.map


def main():
    args = lire_arguments()
    if not Path(args.data).exists():
        raise FileNotFoundError(f"data.yaml introuvable : {args.data}")
    verifier_version()

    dossier = entrainer(args)
    best_pt = dossier / "weights" / "best.pt"
    float32, int8 = exporter(best_pt, args)

    lignes = []
    for nom, fichier in [("pt", best_pt), ("float32", float32), ("int8", int8)]:
        map50, map5095 = evaluer(fichier, args, nom)
        taille = fichier.stat().st_size / 1e6
        lignes.append(f"| {nom} | {fichier.name} | {taille:.1f} Mo | {map50:.3f} | {map5095:.3f} |")

    resume = "\n".join([
        f"# Résumé du run {args.name}",
        "",
        f"Ultralytics {ultralytics.__version__}, {args.model}, {args.imgsz} px, seed {args.seed}, "
        f"patience {args.patience}, dataset {args.data}",
        "",
        "| Version | Fichier | Taille | mAP50 (test) | mAP50-95 (test) |",
        "|---|---|---|---|---|",
        *lignes,
    ])
    (dossier / "resume.md").write_text(resume, encoding="utf-8")
    print("\n" + resume)
    print(f"\nFichiers pour l'application : {float32.name} et {int8.name}, dans {float32.parent}")


if __name__ == "__main__":
    main()
