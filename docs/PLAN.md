# Plan de réalisation

| Jalon | Contenu | Critère de validation |
| --- | --- | --- |
| **0. Socle** ✅ | Projet Xcode, import MusicXML non compressé, stockage local, exemple original sur deux pages, fiche de prononciation par morceau. | Compiler et ouvrir l’exemple. Importer le même fichier, enregistrer une note, relancer et retrouver le document et la note. |
| **1. Lecture de la voix** (codé, à valider sur le répertoire) | Comparer le rendu au papier, choisir une portée ou un pupitre, griser les autres et afficher le guide. | Tester sur deux pages du répertoire et sur l’exemple original. Vérifier le baryton avec deux puis trois notes, l’unisson et l’interruption du guide aux silences et retours à la ligne. |
| **2. Repères et annotations** (codé, à valider avec l’Apple Pencil) | Accès direct à une mesure, lien manuel, surlignage de la destination, rappels de prononciation par mesure et encre PencilKit. | Préparer « 2e fois à B », toucher le repère, reconnaître le départ exact, puis vérifier la position et la persistance des annotations après zoom, rotation et réouverture. |
| **3. Répertoire et reprises** | Les dossiers et partitions sont déjà affichés en deux colonnes de tuiles. Les dossiers créés et les imports acceptent une description et une couverture facultatives. Ajouter la détection des reprises explicites et des sauts associés à un repère unique. | Retrouver et ouvrir un morceau d’un dossier en répétition. Tester une barre de reprise et un saut manuel, et vérifier qu’une destination ambiguë reste à renseigner. |

## Reste à valider pour le jalon 1

- Essayer deux pages du répertoire réel exportées depuis MuseScore, sur l’iPad.
- Comparer la taille de la musique à la feuille, partition posée à côté de l’écran.

## Reste à valider pour le jalon 2

- Écrire à l’Apple Pencil sur l’iPad : tracé, gomme, paume posée sur l’écran, pages tournées au doigt. Le simulateur ne teste l’encre qu’à la souris.
- Essayer une pédale Bluetooth.
- Vérifier que l’écran reste allumé pendant toute une lecture.

## Extraits de référence

- **Bach, BWV 269.** Choral de démonstration à quatre portées (soprano, alto, ténor et basse) dans le dossier **Exemples**. [Provenance de l’édition](PARTITIONS.md).
- **Exemple original fourni.** Accords de trois et deux notes, unisson, silence, reprise et voyelle tenue après un saut de page.
- **Extrait de travail privé.** Mesures 11 à 15 de *Baba Yetu* pour tester les syllabes rapprochées sur plusieurs portées et le passage au « Oo ». Ajouter au moins un exemple du répertoire où ténor, baryton et basse partagent la même portée.

## Après les premiers essais en répétition

Envisager la lecture d’une note ou de sa voix seule, une boucle sur une phrase et un enregistrement de prononciation rattaché à une mesure. Les essais à tempo réel aideront à choisir l’ordre.
