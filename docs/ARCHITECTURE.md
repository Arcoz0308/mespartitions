# Architecture

## Composants

- `MesPartitions/Library` contient l’accueil, l’import via Fichiers et les modèles SwiftData `Score` et `ScoreGroup`. L’import vérifie qu’il s’agit d’un MusicXML `score-partwise` contenant des mesures. SwiftData conserve localement le document d’origine, son titre, son groupe éventuel et la fiche de prononciation. Le titre d’un import reprend le nom du fichier.
- `MesPartitions/Reader/ScoreReaderView.swift` relie l’interface SwiftUI à une `WKWebView`. Swift transmet les données à JavaScript avec des arguments structurés. Le lecteur reçoit le XML comme document et les dépendances sont chargées depuis le bundle.
- `MesPartitions/Resources/Renderer` contient le rendu SVG, OpenSheetMusicDisplay **2.3.0** et ses avis de licence. La largeur de gravure se déduit de la taille de portée et des marges du MusicXML. Les marges d’imprimante sont remplacées par une marge fine, pour que la musique garde à l’écran une taille proche du papier. L’affichage ajuste la page A4 entière à la largeur et à la hauteur disponibles sans demander une nouvelle gravure. Le projet utilise les sauts MusicXML quand ils sont fournis, et OSMD peut calculer des sauts supplémentaires selon la place disponible.
- L’annotation de prononciation est une chaîne éditable et sauvegardée avec `Score`. Au premier accès au choral du dossier **Exemples**, l’app en crée une copie locale pour que le lecteur puisse conserver ses annotations.

## Mise en avant d’une voix

- `voices.js` contient la règle musicale, sans DOM ni OSMD. À chaque attaque, il range les notes et les silences d’une portée du plus aigu au plus grave, que les pupitres soient écrits en accord ou en voix MusicXML séparées, puis attribue un emplacement à chaque pupitre. Un silence écrit reste un silence. Une voix absente vaut unisson.
- `reader.js` lit la partition gravée par OSMD, propose les voix à Swift, grise les autres éléments SVG et trace le guide. Il ne relance pas la gravure.
- Une voix est identifiée par `portée:pupitre/nombre de pupitres`, par exemple `1:0/2`. `Score` conserve ce choix. Le mode du guide (`gray`, `color` ou `none`) est un réglage de l’app, dans `UserDefaults`.
- Si la portée choisie n’a pas de paroles dans un système, celles de la portée la plus proche restent nettes.
- Au-delà de trois notes simultanées, l’attribution est une approximation à vérifier sur une partition réelle.

## Pour les jalons suivants

Conserver le MusicXML comme document source. Pour la navigation et la sélection, construire un index à partir de l’ordre et des numéros imprimés des mesures, des portées et des événements musicaux. Exposer ces repères et les positions SVG depuis une seule couche du lecteur. Le numéro imprimé sert à l’affichage et la position dans la partition sert à distinguer deux mesures portant le même numéro. Une annotation ou un saut ne doit pas dépendre d’un identifiant SVG généré.

Pour les rappels de prononciation et les liens, stocker l’identifiant de la partition et le repère musical. Pour l’encre PencilKit, stocker un dessin par page avec les coordonnées de cette page et une référence à la mise en page utilisée. Vérifier l’alignement après zoom et rotation avant d’ajouter des réglages de mise en page.

Pour les voix partagées, distinguer les notes d’un même accord des événements distribués entre plusieurs voix dans le MusicXML. Utiliser la portée, l’instant musical et la hauteur pour sélectionner les notes. Si un symbole représente l’unisson, l’attribuer aux trois pupitres. Colorer les têtes de notes sans redessiner la partition si le moteur fournit les éléments SVG nécessaires.

## Références

- [Options du moteur de gravure](https://github.com/opensheetmusicdisplay/opensheetmusicdisplay/blob/2.3.0/src/OpenSheetMusicDisplay/OSMDOptions.ts)
- [MusicXML — sauts de page et de système](https://www.w3.org/2021/06/musicxml40/musicxml-reference/elements/print/)
- [MusicXML — reprises, fins et indications de lecture](https://www.w3.org/2021/06/musicxml40/tutorial/midi-compatible-part/)
