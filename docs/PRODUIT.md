# Produit

Mes Partitions est un lecteur personnel pour les répétitions de chœur sur iPad Air 13 pouces et Apple Pencil Pro. La préparation des partitions se fait sur Mac. Le lecteur et la bibliothèque fonctionnent hors ligne.

## Lecture

- Afficher une page A4 portrait, respecter les sauts de ligne et de page de l’édition si le MusicXML les contient, et conserver des paroles lisibles. Le zoom doit agrandir la page sans déplacer les notes les unes par rapport aux autres.
- Utiliser le Liquid Glass des composants SwiftUI pour la navigation et les commandes. La partition garde un fond uni, avec de la place pour les paroles et les annotations.
- Choisir une portée et, sur une portée partagée, un pupitre. Les notes de sa ligne restent bien contrastées. Les autres lignes restent visibles en gris. Les paroles utiles restent nettes.
- Activer un guide fin et désactivable qui relie les têtes de notes dans l’ordre musical. Le guide s’interrompt à un silence et à un changement de système ou de page.
- Ouvrir et fermer rapidement un morceau et retrouver la liste du groupe, identifié par un nom et une couleur.

## Règle pour une portée partagée

Appliquer la règle du répertoire de l’utilisateur sur la portée choisie. Pour un morceau qui donne déjà une portée par voix, la sélection se fait directement par portée.

| Notes écrites ensemble | Ténor | Baryton | Basse |
| --- | --- | --- | --- |
| 1 | Unisson | Unisson | Unisson |
| 2 | La plus haute | La plus haute | La plus basse |
| 3 | La plus haute | Celle du milieu | La plus basse |

Au-delà de trois notes ou si les rythmes des voix sont indépendants, valider le comportement sur une partition réelle avant de généraliser cette règle. Un fichier dont l’affectation de voix est incertaine doit pouvoir être corrigé pendant la préparation sur Mac.

## Annotations et navigation

- Écrire des rappels manuscrits à l’Apple Pencil. Le doigt reste disponible pour faire défiler ou toucher un lien.
- Saisir un rappel écrit de prononciation pour les passages difficiles. La base offre une fiche par partition avec des numéros de mesure saisis librement. Le jalon annotations ajoute des rappels rattachés à une mesure. Les paroles imprimées restent visibles.
- Aller à une mesure par son libellé. Un lien manuel comporte un départ, une destination et un libellé, par exemple « 2e fois à B ».
- Rendre cliquables les reprises dont le MusicXML fournit une destination claire. L’utilisateur déclenche le saut au toucher. La vue souligne brièvement la mesure d’arrivée.

Le périmètre initial couvre le MusicXML préparé sur Mac. La lecture audio, les enregistrements de prononciation et le partage peuvent venir après les essais en répétition.
