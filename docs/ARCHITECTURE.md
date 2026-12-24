# Architecture

## Composants

- `MesPartitions/Library` contient l’accueil, l’import via Fichiers et les modèles SwiftData `Score` et `ScoreGroup`. L’import vérifie qu’il s’agit d’un MusicXML `score-partwise` contenant des mesures. `ZipArchive` extrait la partition d’un `.mxl` : seul le XML est conservé. SwiftData conserve localement le document d’origine, son titre, son groupe éventuel et la fiche de prononciation. Le titre d’un import reprend le nom du fichier.
- `MesPartitions/Reader` contient l’écran de lecture et relie l’interface SwiftUI à une `WKWebView`. Swift transmet les données à JavaScript avec des arguments structurés. Le lecteur reçoit le XML comme document et les dépendances sont chargées depuis le bundle.
- `MesPartitions/Resources/Renderer` contient le rendu SVG, OpenSheetMusicDisplay **2.3.0** et ses avis de licence. La largeur de gravure se déduit de la taille de portée et des marges du MusicXML. Les marges d’imprimante sont remplacées par une marge fine, pour que la musique garde à l’écran une taille proche du papier. L’affichage ajuste la page A4 entière à la largeur et à la hauteur disponibles sans demander une nouvelle gravure. Le projet utilise les sauts MusicXML quand ils sont fournis, et OSMD peut calculer des sauts supplémentaires selon la place disponible.
- Les notes de prononciation du morceau sont une chaîne éditable et sauvegardée avec `Score`. Au premier accès au choral du dossier **Exemples**, l’app en crée une copie locale pour que le lecteur puisse conserver ses annotations.

## Mise en avant d’une voix

- `voices.js` contient la règle musicale, sans DOM ni OSMD. À chaque attaque, il range les notes et les silences d’une portée du plus aigu au plus grave, que les pupitres soient écrits en accord ou en voix MusicXML séparées, puis attribue un emplacement à chaque pupitre. Un silence écrit reste un silence. Une voix absente vaut unisson.
- Une partie sans paroles qui porte un nom d’instrument (piano, orgue…) n’est pas proposée comme voix.
- `reader.js` lit la partition gravée par OSMD, propose les voix à Swift, grise les autres éléments SVG et trace le guide. Il ne relance pas la gravure.
- Une voix est identifiée par `portée:pupitre/nombre de pupitres`, par exemple `1:0/2`. `Score` conserve ce choix. Le mode du guide (`gray`, `color` ou `none`) est un réglage de l’app, dans `UserDefaults`.
- Si la portée choisie n’a pas de paroles dans un système, celles de la portée la plus proche restent nettes.
- Au-delà de trois notes simultanées, l’attribution est une approximation à vérifier sur une partition réelle.

## Pages, mesures et repères

- `ReaderController` relie SwiftUI à la page web. Les pages sont côte à côte, une par écran en portrait et deux en paysage, et le défilement de la `WKWebView` les tourne. Avec un zoom, le défilement redevient libre.
- `reader.js` indexe les mesures gravées : numéro imprimé, page et position. Une mesure est désignée par son rang dans la partition, car deux mesures peuvent porter le même numéro. `ScoreMark` enregistre ce rang, jamais un identifiant SVG. Des mesures de silence regroupées ne forment qu’une mesure gravée, qui garde leurs numéros pour la recherche.
- Si iPadOS arrête le processus web, `ReaderController` recharge la partition à la même page.
- Les numéros de mesure et les repères sont dessinés au-dessus de la musique, sans relancer la gravure ni changer la mise en page.
- Les gestes sont reçus par Swift, qui demande à `reader.js` ce qui se trouve sous le doigt : les toiles d’encre recouvrent la page web.

## Encre

`InkLayer` pose une toile PencilKit transparente par page, pour la page affichée et ses voisines. Les traits sont enregistrés dans `PageInk` pour une page large de 1 000 points, ce qui les garde en place après zoom et rotation. Changer la mise en page gravée (marges, taille de musique, version d’OSMD) déplacerait la musique sous l’encre existante : prévoir une migration avant d’ajouter un tel réglage.

## Écoute

- `Voices.playback` transforme la ligne d’un pupitre en notes datées en secondes : tempo de chaque mesure, liaisons de tenue, unissons joués une fois. Sans tempo dans le fichier, la noire est à 90.
- `VoicePlayer` assemble toute la voix à partir de 18 notes enregistrées (`SampledPiano`, dossier `Resources/Piano`), puis la joue avec `AVAudioPlayer`. Les notes voisines sont transposées d’un demi-ton au plus. Changer le tempo recalcule le son, sans changer la hauteur.
- La musique est jouée dans l’ordre écrit : ni reprises, ni sauts, ni points d’orgue, ni nuances. Un changement de tempo s’applique à partir d’une mesure entière.

## Listes de concert et sauvegarde

- Une liste de concert est un `ScoreGroup` avec `isSetlist`. Ses `SetlistEntry` pointent vers les partitions, qui gardent leur dossier.
- `LibraryBackup` écrit une liste de propriétés binaire avec un numéro de version. À la restauration, une partition est reconnue à sa date d’import, un exemple à son identifiant. Si elle est déjà présente, ses annotations ne sont complétées que si elle n’en a aucune.
- L’app n’a qu’une fenêtre : deux fenêtres sur le même morceau écraseraient l’encre l’une de l’autre.

## Ordre de la bibliothèque

`position` enregistre l’ordre manuel des dossiers et des partitions. Le tri alphabétique ne change que l’affichage. Les dossiers fixes et les exemples ne sont pas des dossiers SwiftData : leur place est dans les réglages de l’app.

## Pour le jalon suivant

Lire les reprises et les sauts du MusicXML, et ne créer un lien que si la destination est unique. Réutiliser l’index des mesures et l’affichage des repères.

## Références

- [Options du moteur de gravure](https://github.com/opensheetmusicdisplay/opensheetmusicdisplay/blob/2.3.0/src/OpenSheetMusicDisplay/OSMDOptions.ts)
- [MusicXML — sauts de page et de système](https://www.w3.org/2021/06/musicxml40/musicxml-reference/elements/print/)
- [MusicXML — reprises, fins et indications de lecture](https://www.w3.org/2021/06/musicxml40/tutorial/midi-compatible-part/)
