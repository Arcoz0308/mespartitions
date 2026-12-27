# Mes Partitions

Lecteur de partitions chorales pour iPad, conçu pour la répétition hors ligne. La page garde une présentation proche du papier. Le lecteur fait ressortir ta voix et te permet de suivre son contour sans perdre les paroles ni les autres pupitres.

## État du projet

Les dossiers et les partitions apparaissent en deux colonnes de tuiles carrées. Les dossiers créés et les partitions importées peuvent avoir une description et une couverture choisie dans Photos. Le dossier **Exemples** contient cinq partitions SATB libres et deux pages originales : une étude à quatre portées et un extrait où ténor, baryton et basse partagent la même portée.

Tu peux importer un ou plusieurs MusicXML (`.musicxml`, `.xml` ou `.mxl`) depuis Fichiers, ou en ouvrir un directement avec Mes Partitions, et créer des dossiers colorés. Un appui long permet de modifier une tuile, de déplacer un morceau ou de le supprimer. Le lecteur affiche des pages A4 portrait, avec une taille de musique proche du papier : une page par écran en portrait, deux en paysage. Il rouvre chaque morceau à la dernière page lue et garde l’écran allumé.

Le menu **Ma voix** met un pupitre en avant : ses notes restent noires, les autres passent en gris et un guide fin relie ses notes. La voix est mémorisée pour chaque morceau. Le même menu règle le guide pour toutes les partitions : gris, couleur (bleu quand la voix monte, rouge quand elle descend) ou sans.

Dans la bibliothèque :

- **Modifier :** le bouton **…** d’un dossier ou d’une partition change son titre, sa description et son image. Un dossier a aussi une couleur.
- **Affichage :** tuiles ou liste compacte, ordre choisi à la main ou alphabétique. Passer en ordre alphabétique n’efface pas l’ordre choisi, qui se modifie avec **Réorganiser…**.
- **Rechercher :** le champ de l’accueil cherche dans les titres, les descriptions et les noms de dossier.
- **Listes de concert :** **+ → Nouvelle liste de concert** range des partitions dans l’ordre du programme, sans les sortir de leur dossier. Dans le lecteur, tourner après la dernière page ouvre le morceau suivant.
- **Remplacer le fichier :** le bouton **…** d’une partition importe une nouvelle version en gardant la voix, les repères et l’encre. Il peut aussi exporter le MusicXML.
- **Sauvegarde :** le bouton en forme de disque enregistre toute la bibliothèque, annotations comprises, dans un fichier `.mespartitions`. La restauration ajoute ce qui manque et ne remplace rien.

Dans le lecteur :

- **Tourner les pages :** glisse, touche le bord gauche ou droit de l’écran, utilise les flèches en haut ou une pédale Bluetooth. Le numéro de page s’affiche entre les flèches et ouvre la liste des pages.
- **Numéros de mesure :** le bouton **#** les affiche tous, puis les masque.
- **Repères :** un appui long sur une mesure ajoute un rappel ou un lien vers une autre mesure. Toucher un lien mène à l’arrivée, brièvement surlignée. Le bouton **Repères** liste le tout, va à une mesure par son numéro et contient les notes de prononciation du morceau.
- **Écouter :** le bouton piano joue ta voix, ou toutes les voix si aucune n’est choisie. La mesure en cours est teintée et la page tourne seule. Touche une mesure pour partir de là ; le tempo se règle de 50 à 120 %.
- **Annoter :** l’Apple Pencil écrit directement sur la page. Le bouton **Annoter** affiche la palette d’outils.

La détection automatique des reprises est décrite dans le plan.

## Lancer l’app

1. Ouvre [Xcode](https://developer.apple.com/xcode/) (26 ou plus récent) et termine sa configuration initiale.
2. Ouvre `MesPartitions.xcodeproj` et sélectionne le schéma **MesPartitions**.
3. Choisis un simulateur iPad avec iPadOS 26 ou plus récent, puis lance avec **⌘R**. Le runtime iOS est disponible dans **Xcode → Settings → Components**.
4. Pour ton iPad, sélectionne-le comme destination, puis choisis ton équipe dans **Signing & Capabilities**. Au même endroit, adapte l’identifiant `com.mespartitions.reader.arcoz.dev` si Xcode te le demande.

Le moteur de rendu est inclus dans le projet. Xcode suffit pour compiler. Pour essayer le flux complet, importe `MesPartitions/Resources/Exemple.musicxml` depuis Fichiers, ouvre la copie importée, ajoute une note dans **Repères → Notes de prononciation**, ferme la partition puis rouvre-la.

## Tests

La règle d’attribution des notes aux pupitres se teste avec Node, sans dépendance :

```bash
node --test Tests/
```

L’import, la sauvegarde, les listes de concert et l’écoute se testent dans Xcode avec **⌘U**, sur un simulateur iPad.

## Documentation

- [Produit](docs/PRODUIT.md) — usage, périmètre et règles musicales.
- [Architecture](docs/ARCHITECTURE.md) — composants et coordination entre SwiftUI et le rendu.
- [Plan](docs/PLAN.md) — ordre des jalons et critères de validation.
- [Préparer une partition](docs/IMPORT.md) — du papier au fichier à lire sur l’iPad.
- [Partitions de démonstration](docs/PARTITIONS.md) — provenance de l’édition CC0 et contenu des exemples.

## Licence

Le code est sous [licence MIT](LICENSE). Les éléments tiers gardent leur propre licence :

- **OpenSheetMusicDisplay** : [avis de licence](MesPartitions/Resources/Renderer/OSMD-LICENSE.txt).
- **Partitions d’exemple** : [provenance et droits](docs/PARTITIONS.md).
- **Son de piano** : [Salamander Grand Piano](https://github.com/Tonejs/audio/tree/master/salamander) d’Alexander Holm, sous licence [CC BY 3.0](https://creativecommons.org/licenses/by/3.0/).
