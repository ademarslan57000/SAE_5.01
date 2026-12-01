# Données du prototype de personnalisation (masque)

## Source

| | |
|---|---|
| Dataset | Face Mask Detection, version 1 (Roboflow Universe) |
| Auteur | data-science-20250215 (utilisateur Roboflow) |
| Lien | https://universe.roboflow.com/data-science-20250215/face-mask-detection-e5n5w/dataset/1 |
| Licence | CC BY 4.0 (réutilisation libre, avec citation de la source) |
| Téléchargé le | 01/12/2026, export YOLOv8 |
| Contenu | 838 images (586 train, 169 valid, 83 test), 3 classes |

## Classes et correspondance

| Classe du dataset | Boîtes (train / valid / test) | Catégorie utilisée |
|---|---|---|
| with_mask | 2 107 / 646 / 394 | avec |
| without_mask | 487 / 154 / 72 | sans |
| mask_weared_incorrect | 92 / 18 / 10 | mal_porte (compte comme « sans » pour l'accès) |

## Préparation (preparer_masques.py)

- Chaque visage annoté est découpé, élargi de 20 % de chaque côté pour ressembler à la découpe de la tête que fera l'application.
- Les visages de moins de 40 pixels de côté (après élargissement) sont écartés : trop petits pour être exploitables.
- Tirage aléatoire avec une graine fixe (0), au maximum 300 visages par catégorie pour l'apprentissage et 100 pour le test.
- Apprentissage : split train. Test : splits valid et test réunis, jamais utilisés pour l'apprentissage (aucun modèle n'est entraîné, le split valid n'a pas d'autre usage).

| | avec | sans | mal_porte |
|---|---|---|---|
| apprentissage | 300 | 246 | 65 |
| test | 100 | 100 | 24 |

Commande : `python preparer_masques.py --source brut --dest .`

## Limites

- Photos de rue, souvent de faible résolution : la taille médiane d'un visage découpé est de 68 pixels.
- Masques variés (chirurgicaux, tissu, FFP2) : le prototype valide la méthode sur le masque en général. Dans l'application, l'administrateur apprendra le masque avec nos propres FFP2, devant la caméra.
- Visages découpés à partir des annotations, alors que l'application découpera la tête à partir de la boîte de la personne trouvée par YOLO.
