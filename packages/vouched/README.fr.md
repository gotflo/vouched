# vouched

Des mesures de capteurs qui disent ce qu'elles valent.

Un capteur a des ratés : il saute, se fige, se tait, ou écrit `-999` quand on le
débranche. La moyenne cache tout cela. `vouched` regarde les données, apprend ce
qui est normal pour ce capteur, puis donne à chaque valeur un verdict et une
raison. Il n'y a rien à régler.

Il sert à tout ce qui se mesure dans le temps : température, électricité, qualité
de l'air, vibration, fréquence cardiaque, niveau d'eau.

[Read in English](README.md)

![Trois jours simulés dans une serre : un saut, une valeur figée 6 heures, un trou de 5 heures et un code -999, chacun nommé. La moyenne de tout donne 20,3 degrés, celle des bonnes valeurs 21,9.](https://raw.githubusercontent.com/gotflo/vouched/main/packages/vouched/doc/images/signal_fr.png)

Il a été essayé sur 15,5 millions de vraies valeurs, dont des personnes avaient corrigé
les erreurs à la main : voir [Sur de vrais capteurs](#sur-de-vrais-capteurs).

## Commencer

```dart
import 'package:vouched/vouched.dart';

final audit = Audit.of(mesures, source: 'thermomètre'); // (DateTime, double?)
print(audit.report());
```

Le rapport donne la part des bonnes valeurs, ce qui a été trouvé, et chaque
réglage : appris, donné ou coupé, avec sa raison. Il est écrit en anglais, comme
le reste du paquet.

## Ce que tu obtiens

1. **Chaque valeur avec son verdict.** Une valeur refusée est `null`, jamais zéro.
   Ce que le capteur a dit reste dans `raw`.
2. **Une moyenne qui sait sur quoi elle repose.** Chaque valeur compte pour le
   temps qu'elle couvre, jamais pour un trou. Sous la moitié de la période, il
   n'y a pas de moyenne.
3. **Ce que les défauts auraient changé.** `audit.impact()` compare la moyenne, le
   maximum et le minimum, avec tout ce que le capteur a dit puis sans ce qui a été
   trouvé : par exemple « lowest: 20.5 instead of -127 ».
4. **Les mêmes contrôles en direct.** `Gate` apprend en route et suit un signal
   qui change. Avec les mêmes règles, le direct et l'après-coup donnent les mêmes
   verdicts, sauf un : en direct, une valeur figée ne se remarque qu'une fois
   qu'elle a duré, alors que l'après-coup la marque depuis le début. Un verdict
   arrive trois mesures plus tard, car un saut ne se voit qu'au retour du
   signal. Si le capteur s'arrête, `flushAfter` remet les dernières. Utilise un
   gate par capteur.
5. **Une question quand les données ne peuvent pas trancher.** Ce 0 isolé est-il
   un vrai zéro ? Cette valeur constante vient-elle d'un capteur figé ? L'horloge
   était-elle réglée ?
6. **Des règles à garder.** `toJson` et `fromJson` conservent ce qui a été appris,
   `copyWith` y ajoute ce que toi seul sais.

## La commande

```shell
dart pub global activate vouched
vouched donnees.csv
```

Sans Dart, une petite image de conteneur fait la même chose. Elle ne voit que le
dossier que tu lui donnes.

```shell
docker run --rm -v "$PWD:/data:ro" ghcr.io/gotflo/vouched donnees.csv
```

Pour écrire un fichier avec `--flags`, retire `:ro` et ajoute `--user "$(id -u)"`.

![Le rapport de la commande sur la même serre simulée : ce qu'elle a trouvé, ce qu'elle a appris, et où.](doc/images/report.png)

Elle trouve seule le séparateur, la virgule décimale, les milliers, la colonne du
temps et son format, puis dit en première ligne ce qu'elle a compris et ce qu'elle
a laissé de côté. Quand 03/04/2026, 1.200 ou 05:12 se lisent de deux façons et que
rien ne tranche, elle s'arrête et nomme l'option à ajouter.

| Option | Ce qu'elle fait |
|---|---|
| `--range 20:250` | Ce qui est physiquement possible |
| `--time <titre>` | La colonne du temps, si elle en a choisi une autre |
| `--day-first`, `--decimal ,`, `--clock mm:ss`, `--unit ms` | La réponse à ses questions |
| `--flags sortie.csv` | Chaque valeur, son drapeau et sa raison |
| `--json` | Le rapport, pour un programme |
| `--good 95` | Code de sortie 1 sous 95 % de bonnes valeurs |

`vouched --help` donne toutes les options.

Les drapeaux sont ceux de QARTOD, la référence des données océaniques : 1 bon,
2 non contrôlé, 3 suspect, 4 mauvais, 9 manquant.

## Sur de vrais capteurs

Deux jeux publics où des personnes ont corrigé les erreurs à la main, 85 séries et
15,5 millions de valeurs en tout :

- **rivière** : l'eau de la Logan River, en Utah, 5 grandeurs à 5 endroits, toutes
  les 15 minutes de 2020 à 2024 (Kahrizi et Horsburgh, 2026) ;
- **verger** : le sol d'un verger de pacaniers, au Texas, toutes les 5 minutes de
  2021 à 2023 (Jin et Darrouzet-Nardi, 2026).

| Rivière | sans contrôle | 3 écarts-types | Hampel | Hampel aidé | vouched |
|---|---:|---:|---:|---:|---:|
| jours avec un défaut, résultat faux | 63 % | 60 % | 23 % | 24 % | 22 % |
| jours sains, résultat changé | 0 % | 0,3 % | 2,6 % | 1,8 % | 1,9 % |
| bonnes valeurs écartées | 0 % | 0,46 % | 2,25 % | 0,12 % | 0,26 % |
| grands défauts trouvés | 0 % | 2 % | 80 % | 74 % | 76 % |
| petits défauts trouvés | 0 % | 9 % | 25 % | 17 % | 24 % |

| Verger | sans contrôle | 3 écarts-types | Hampel | Hampel aidé | vouched |
|---|---:|---:|---:|---:|---:|
| jours avec un défaut, résultat faux | 82 % | 82 % | 36 % | 31 % | 37 % |
| jours sains, résultat changé | 0 % | 0,3 % | 10,9 % | 2,0 % | 2,0 % |
| bonnes valeurs écartées | 0 % | 0,40 % | 6,24 % | 0,43 % | 0,58 % |
| grands défauts trouvés | 0 % | 0 % | 94 % | 93 % | 93 % |
| petits défauts trouvés | 0 % | 0 % | 69 % | 63 % | 63 % |

- **3 écarts-types** : à plus de 3 écarts-types de la moyenne de la série.
- **Hampel** : le filtre avec ses réglages habituels, 3 voisines de chaque côté et une
  limite de 3.
- **Hampel aidé** : le même, avec une limite de 4 et le pas habituel de la série comme
  plancher. C'est une ligne de plus, et sans elle la comparaison ne serait pas juste.

Ce que cela dit :

- Sans contrôle, la plupart des jours avec un défaut donnent un résultat faux. Avec
  `vouched`, c'est environ un sur cinq dans la rivière, et plus d'un sur trois dans le
  verger.
- Le filtre de Hampel habituel sauve autant de jours, mais jette 9 à 11 fois plus de
  bonnes valeurs.
- Aidé, ce filtre fait aussi bien dans la rivière et mieux dans le verger, et écarte
  moins de bonnes valeurs dans les deux. Si tu ne cherches que des sauts, il suffit.
  `vouched` voit aussi les valeurs figées, les trous et les codes, dit pourquoi, et
  fonctionne en direct.

![Deux semaines de conductivité de la rivière. Deux valeurs tombent à 7,8 et 11,6 microsiemens par centimètre parmi des valeurs proches de 390. Le minimum est de 7,8 sans contrôle, et de 380 une fois vérifié.](https://raw.githubusercontent.com/gotflo/vouched/main/packages/vouched/doc/images/river_fr.png)

Un exemple, dans la rivière : les techniciens ont corrigé deux valeurs pendant ces
deux semaines. `vouched` marque les deux mêmes, et aucune autre.

Comment c'est compté :

- Un défaut est une suite de 1 à 3 valeurs que des personnes ont retirées ou
  corrigées, à au moins 5 fois le bruit habituel de leurs voisines. Il est grand
  au-delà de 20 fois.
- Un résultat est faux quand le maximum, le minimum ou la moyenne du jour s'écarte de
  plus d'un dixième de l'étendue d'une journée habituelle, par rapport au même jour
  sans ses défauts. La rivière a 774 jours avec un défaut, et le verger 454.
- Trois défauts du verger sur quatre viennent d'un seul capteur.
- Les deux jeux ont aidé à choisir les règles : attends-toi à un peu moins sur tes
  propres capteurs.
- La référence est ce que des personnes ont décidé, ce qui ne prouve pas que chaque
  valeur était fausse.

`dart run tool/field.dart` refait ces chiffres à partir des fichiers publics. Les
sources complètes et les essais simulés sont dans la
[version anglaise](README.md#on-simulated-signals).

## Limites connues

- Il ne répare rien : ni lissage, ni remplissage.
- Il ne voit pas une dérive lente, ni un capteur faux de façon régulière. Un
  capteur seul ne peut pas le dire.
- Il manque les sauts proches de la taille du bruit, et trois grands sauts sur
  dix dans un électrocardiogramme (ECG), dont les pics se ressemblent.
- Sur un signal dont les sommets ne durent que quelques mesures, comme la pluie, de
  vrais sommets sont écartés. Regarde `Where` dans le rapport avant de te fier à un maximum.
- Un signal calme et un capteur figé peuvent se ressembler. Un seul long palier
  est marqué suspect quand le bruit habituel disparaît, et une valeur suspecte
  sort des moyennes. Si ton signal est aussi calme, augmente `stuckAfter` dans les
  règles.
- Un capteur qui meurt sur sa valeur de repos, comme 0 pour la pluie, n'est
  jamais vu : cette valeur peut durer autant qu'elle veut.
- Il lui faut 30 mesures pour apprendre après coup, et 60 en direct. Avant, les
  valeurs sont « non contrôlées ».
- En direct, il apprend un nouveau rythme en 60 mesures, et un nouveau bruit en
  trois mille environ. D'ici là, quelques bonnes valeurs peuvent être marquées.
- Ce n'est pas un appareil médical, et il ne dit rien sur la sécurité.
- Il est jeune. S'il se trompe sur ton capteur, le rapport et quelques lignes du
  fichier sont le meilleur signalement.

La façon de décider est expliquée dans la [version anglaise](README.md#how-it-decides).

## Licence

BSD 3 clauses. L'application du même dépôt a sa propre licence.
