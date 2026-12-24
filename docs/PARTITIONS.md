# Partitions de démonstration

## Chorals avec paroles

Ces trois partitions contiennent quatre voix réparties sur deux portées, avec les syllabes rattachées à la ligne du soprano. Les éditions ABC de The Open Hymnal Project indiquent le domaine public. Elles ont été converties en MusicXML avec abc2xml.

| Partition | Paroles | Source de l’édition |
| --- | --- | --- |
| *Amazing Grace* | Anglais. Cinq couplets alignés sur les notes. | Harmonisation d’Edwin Othello Excell (1900). [Édition Open Hymnal](https://openhymnal.org/Pdf/Amazing_Grace-New_Britain.pdf) · [Source ABC](https://github.com/ChurchApps/WorshipCommonsContent/blob/06610311f8edfef89f63549a217ee1b6cb4bf283/songs/en/amazing-grace-YxPfAFYWOaG/sources/tune.abc) |
| *Stille Nacht* | Allemand. Premier couplet de Josef Mohr, aligné sur les notes avec des prolongements de syllabes. | Harmonisation de *Concordia Kinderchöre* (1908). [Édition musicale Open Hymnal](https://openhymnal.org/Pdf/Silent_Night-Stille_Nacht.pdf) · [Source ABC](https://github.com/ChurchApps/WorshipCommonsContent/blob/06610311f8edfef89f63549a217ee1b6cb4bf283/songs/de/stille-nacht-CmGjWnGTSVW/sources/tune.abc) · [Texte allemand](https://hymnary.org/hymn/CYBER/13559) |
| *O Come, All Ye Faithful* | Anglais. Plusieurs couplets et un refrain partagé. | Mélodie *Adeste Fideles*, harmonisation de l’édition épiscopale de 1916. [Source ABC et mention de domaine public](https://github.com/ChurchApps/WorshipCommonsContent/blob/06610311f8edfef89f63549a217ee1b6cb4bf283/songs/la/adeste-fideles-yGo9po6GLcI/sources/tune.abc) |

## Aus meines Herzens Grunde, BWV 269

Choral de Johann Sebastian Bach pour soprano, alto, ténor et basse. Le dossier **Exemples** permet de l’ouvrir hors ligne et d’enregistrer une annotation de prononciation.

- L’encodage provient du [corpus Bach Chorales de DCMLab](https://github.com/DCMLab/bach_chorales#license), publié sous [CC0 1.0](https://creativecommons.org/publicdomain/zero/1.0/). [Fichier MuseScore source](https://github.com/DCMLab/bach_chorales/blob/b8169ca06d9e183c59f317cce3b3b1e369f70d78/MS3/001%20Aus%20meines%20Herzens%20Grunde.mscx).
- Le fichier a été converti en MusicXML avec quatre portées séparées. Les 230 notes encodées ont été comparées aux données du corpus pour chaque voix, mesure, hauteur et durée. Les liaisons, points d’orgue et la barre de reprise sont repris du fichier MuseScore.
- Le fichier source du corpus contient les notes seules. Cette démo sert à tester la séparation visuelle des voix.

## Hallelujah #1

Chœur SATB de Mark Feezell (2004), dédié au domaine public par son auteur en 2024 ([CC0 1.0](https://creativecommons.org/publicdomain/zero/1.0/)). C’est un export MuseScore non modifié : quatre portées, quatre pages, nuances, articulations et divisions ponctuelles des sopranos et des basses.

[Page de l’auteur](https://drfeezell.com/hallelujah-1-2003-choir/) · [Fichier MusicXML](https://github.com/ChurchApps/WorshipCommonsContent/blob/06610311f8edfef89f63549a217ee1b6cb4bf283/songs/en/hallelujah-no-1-p03wKSOvnvN/sources/score.musicxml)

## Exemple choral original

`MesPartitions/Resources/Exemple.musicxml` reste disponible pour les essais avec trois et deux notes sur une même portée, un unisson, un silence, une reprise et une voyelle tenue sur plusieurs notes.

Il figure aussi dans le dossier **Exemples**.

## Étude de pupitres

Page originale (CC0) à quatre portées, avec triolets, accords chiffrés et une syllabe par note. Elle reproduit la densité d’une page de chœur A4 courante et sert de gabarit pour régler la mise en page. `python3 Tools/generer_etude.py MesPartitions/Resources/EtudePupitres.musicxml` la régénère.
