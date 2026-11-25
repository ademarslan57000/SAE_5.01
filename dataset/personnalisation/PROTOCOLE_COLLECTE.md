# Protocole de collecte : ajout d'un équipement personnalisé (masque)

Ce protocole décrit comment photographier et annoter un **nouvel équipement** pour l'ajouter au modèle. Il sert à la fonctionnalité de personnalisation demandée par le sujet : l'utilisateur ajoute une catégorie à partir de ses propres photos. L'équipement retenu pour la démonstration est le **masque de protection**.

Il s'appuie sur ce que nos tests ont montré :
- ajouter 36 photos prises dans nos conditions a fait passer la détection du casque de 51 % à 100 % (run4) ;
- les erreurs restantes venaient de gros plans, de personnes trop loin et d'un contre-jour.

## 1. Équipement retenu : le masque

| Critère | Masque |
|---|---|
| Absent du modèle actuel | Oui. Les classes `no_mask` et `no_hearing_protection` avaient été retirées en v1 faute de données |
| Cité par le sujet | Oui (masque respiratoire) |
| Facile à trouver | Oui : masque chirurgical ou FFP2, en pharmacie |
| Bien visible | Oui : sur le visage, visible de face comme de profil |
| Risque de confusion | Faible : aucune classe existante ne se trouve sur le bas du visage |

- **Nom de la classe** : `mask`.
- **Identifiant** : 6, **ajouté à la fin** de la liste (`person, helmet, vest, gloves, boots, goggles, mask`). Les identifiants 0 à 5 ne changent pas, ce qui évite de casser l'application et la logique de décision.

## 2. Quantités

| Type de photo | Minimum | Objectif |
|---|---|---|
| Masque porté | 40 | 60 |
| Sans masque (mêmes personnes, mêmes décors) | 8 | 12 |
| Pièges (ressemblent à un masque sans en être un) | 8 | 12 |
| **Total** | **56** | **84** |

- **Au moins 4 personnes différentes.**
- **Le jeu de test est séparé par personne** : toutes les photos d'une des personnes sont mises à part et ne servent **jamais** à l'entraînement. Les photos d'une même personne se ressemblent trop (même pièce, même pose) : mélangées, elles gonfleraient le score. C'est la même méthode que pour le test maison V2.

## 3. Plan de prise de vue, par personne (15 photos)

| # | Masque | Pose | Distance | Ce que ça apprend ou teste |
|---|---|---|---|---|
| 1 | Porté | De face | 1 m | Masque de près |
| 2 | Porté | De face | 2 m | Distance de la démo |
| 3 | Porté | De face, en entier | 3 m | Masque petit dans l'image |
| 4 | Porté | Trois quarts gauche | 2 m | Angle |
| 5 | Porté | Trois quarts droit | 2 m | Angle |
| 6 | Porté | Profil gauche | 1,5 m | Masque vu de côté |
| 7 | Porté | Profil droit | 1,5 m | Masque vu de côté |
| 8 | Porté | De face, lumière faible | 2 m | Robustesse à la lumière |
| 9 | Porté | De face, près d'une fenêtre | 2 m | Lumière forte |
| 10 | Porté | Avec un autre EPI (casque ou gant) | 2 m | Plusieurs EPI en même temps |
| 11 | Porté | Autre décor, trois quarts | 3 m | Ne pas apprendre le décor |
| 12 | Sans | De face | 2 m | Ne rien détecter quand il n'y a rien |
| 13 | Sans | Trois quarts | 2 m | Idem |
| 14 | **Piège** | Masque baissé sous le menton | 2 m | Un masque mal porté ne doit pas compter |
| 15 | **Piège** | Écharpe, cache-cou ou col remonté sur le nez | 2 m | Ne pas confondre avec un masque |

Si plusieurs modèles de masques sont disponibles (chirurgical bleu, FFP2 blanc), alternez-les entre les personnes.

## 4. Règles de prise de vue

- **Format** : JPG, portrait, sans filtre ni zoom numérique.
- **Cadrage** : la tête toujours entière dans l'image. Pas de photo où le masque est coupé par le bord.
- **Décors** : au moins 3 décors différents sur l'ensemble de la séance.
- **Personnes** : uniquement des membres de l'équipe, avec leur accord, sans personne extérieure en arrière-plan.
- **Nommage** : `pm_<prenom>_<numéro>.jpg`, par exemple `pm_chouaib_14.jpg`. Le numéro renvoie au tableau de la section 3.

## 5. Annotation (Label Studio, export YOLO)

- **Classes** : les 7 classes, dans l'ordre `person, helmet, vest, gloves, boots, goggles, mask`.
- **Tout ce qui est visible est annoté** : la personne et **chaque EPI présent**, y compris le casque ou les gants de la photo 10. Un équipement visible mais non annoté serait appris comme du fond.
- **Boîte `mask`** : serrée sur la partie du masque qui couvre le visage, du nez au menton, sans les élastiques.
- **Un masque est annoté seulement s'il est correctement porté**, c'est-à-dire qu'il couvre le nez et la bouche. Un masque baissé sous le menton (photo 14) n'est **pas** annoté : la logique d'accès le comptera comme manquant.
- **Les pièges ne sont jamais annotés** comme `mask`.

## 6. Après la collecte

1. **Ranger** les photos de la personne de test dans `dataset/personnalisation/test/`, les autres dans `dataset/personnalisation/train/`.
2. **Vérifier les images existantes.** Construction-PPE et nos photos ne contiennent pas d'annotation `mask` : si des masques y apparaissent, ils seraient appris comme du fond. Après un premier entraînement, lancer le modèle sur les images d'entraînement existantes, relire celles où il voit un masque, et annoter celles qui en contiennent vraiment.
3. **Fusionner** avec le dataset du run4 (train enrichi, val et test inchangés) pour obtenir le dataset du run5.
4. **Entraîner** avec les mêmes réglages que le run4 (YOLO11n, 640 px), puis exporter en TFLite. Pour l'export int8, calibrer la quantification sur notre dataset, et non sur `coco8.yaml`.
5. **Évaluer** sur deux jeux :
   - la **personne de test** : rappel de `mask` (masques trouvés) et nombre de pièges pris pour un masque (objectif : 0) ;
   - le **split test d'internet** : les 6 classes existantes ne doivent pas reculer (référence run4 : mAP50 de 0,833).
6. **Mettre à jour l'application** : ajouter `mask` à la fin de `projet/assets/labels.txt` et remplacer `best.tflite`.

## 7. Consignes affichées dans l'application (capture guidée)

Version courte pour l'écran « Ajouter un équipement ». L'application affiche une consigne par photo et enregistre le numéro dans le nom du fichier, pour faciliter l'annotation.

| Photo | Consigne |
|---|---|
| 1/20 | De face, à 2 m, masque porté |
| 2/20 | De face, à 1 m, masque porté |
| 3/20 | De face, en entier, à 3 m, masque porté |
| 4/20 | Trois quarts gauche, à 2 m, masque porté |
| 5/20 | Trois quarts droit, à 2 m, masque porté |
| 6/20 | Profil gauche, à 1,5 m, masque porté |
| 7/20 | Profil droit, à 1,5 m, masque porté |
| 8/20 | Regard vers le bas, à 2 m, masque porté |
| 9/20 | Regard vers le haut, à 2 m, masque porté |
| 10/20 | Lumière faible, de face, à 2 m, masque porté |
| 11/20 | Près d'une fenêtre, de face, à 2 m, masque porté |
| 12/20 | Autre décor, de face, à 2 m, masque porté |
| 13/20 | Autre décor, trois quarts, à 3 m, masque porté |
| 14/20 | Avec un autre équipement (casque ou gants), à 2 m, masque porté |
| 15/20 | Mains visibles devant soi, à 2 m, masque porté |
| 16/20 | Assis ou penché, à 2 m, masque porté |
| 17/20 | Sans masque, de face, à 2 m |
| 18/20 | Sans masque, trois quarts, à 2 m |
| 19/20 | Masque baissé sous le menton, de face, à 2 m |
| 20/20 | Écharpe ou col remonté sur le nez, de face, à 2 m |

Une séquence de 20 photos d'une seule personne ne suffit pas à elle seule : il faut la répéter avec plusieurs personnes pour atteindre les quantités de la section 2.

## 8. Limites connues

- **Les masques utilisés** sont chirurgicaux ou FFP2, pas des masques respiratoires industriels à cartouches : le modèle risque de ne pas reconnaître ces derniers.
- **Le volume reste faible** (environ 60 photos) : les résultats donneront une tendance, pas une preuve statistique.
- **Le réentraînement se fait sur ordinateur** (Colab), pas sur le téléphone : entraîner YOLO sur un téléphone demanderait trop de calcul et de batterie. L'application collecte les photos, le modèle mis à jour est ensuite réinstallé dans l'application.

## Checklist de la séance

- [ ] Masques réunis (au moins un par personne)
- [ ] Objets pièges : écharpe, cache-cou ou col roulé
- [ ] Un autre EPI pour la photo 10 (casque ou gant)
- [ ] 15 photos par personne, 4 personnes minimum
- [ ] Fichiers nommés `pm_<prenom>_<numéro>.jpg`
- [ ] Personne de test choisie avant l'annotation, et ses photos rangées à part
- [ ] Annotation des 7 classes dans Label Studio, export YOLO
