# vouched

Attrape les mauvaises mesures d'un capteur avant qu'elles n'atteignent tes moyennes, tes
graphiques et tes alertes.

Un capteur saute, se fige, se tait, ou écrit `-999` quand on le débranche. Une seule valeur
de ce genre suffit à fausser une moyenne, à créer un faux record ou à déclencher une alerte
pour rien.

`vouched` apprend ce qui est normal pour chaque capteur à partir de ses propres mesures. Il
marque ce qui ne colle pas, donne la raison, et calcule la moyenne sans ces valeurs.
D'habitude, il n'y a rien à régler. Il fonctionne sur des données que tu as déjà, ou en
direct dans ton application.

[Read in English](README.md)

![Trois jours simulés dans une serre : un saut, une valeur figée 6 heures, un trou de 5 heures et un code -999, chacun nommé. La moyenne de tout donne 20,3 degrés, celle des bonnes valeurs 21,9.](https://raw.githubusercontent.com/gotflo/vouched/main/packages/vouched/doc/images/signal_fr.png)

## Ce que ça change

Voici un fichier public, le jeu Air Quality du dépôt UCI Machine Learning Repository :
environ un an dans une ville d'Italie, où une valeur manquante est écrite -200. `vouched` a
reçu le fichier, sans aucune option.

| Moyenne sur l'année | Le fichier tel quel | Avec `vouched` | Codes écartés à la main |
|---|---:|---:|---:|
| monoxyde de carbone, mg/m³ | -34,2 | 2,14 | 2,15 |
| température, °C | 9,8 | 18,3 | 18,3 |
| humidité relative, % | 39,5 | 49,2 | 49,2 |

Il a trouvé le code dans les 13 colonnes, et a demandé si c'était bien ça. La commande et sa
sortie sont dans [les résultats](doc/results.md#air-quality).

## Ce qu'il fait pour ton application

| Quand ton application | `vouched` |
|---|---|
| affiche une moyenne ou un record | les calcule sans les valeurs qu'il a marquées, et dit quelle part du temps a vraiment été mesurée |
| envoie une alerte | marque un saut isolé trois mesures plus tard : l'alerte peut attendre ce verdict |
| trace un graphique | donne à chaque valeur un verdict, pour la montrer ou la cacher, et la raison quand elle est marquée |
| lit un capteur dont il ne sait rien | apprend son rythme, son bruit et sa résolution |
| garde des fichiers ou les envoie | écrit un numéro de qualité à côté de chaque valeur |

Il tourne partout où Dart tourne : un téléphone, un navigateur, un serveur. Il ne dépend
d'aucun autre paquet et n'utilise jamais le réseau : les mesures restent où elles sont. Sur
mon ordinateur, il contrôle environ un demi-million de mesures par seconde.

## Commencer

```dart
import 'package:vouched/vouched.dart';

final audit = Audit.of(samples, source: 'thermometer'); // (DateTime, double?)
print(audit.report());
```

```text
thermometer
100 samples over 2 h, 98% good
81.7% of the time was really measured

Found
  gap: 1, 21 min in all
  placeholder code: 1
  spike: 1

Without what was found
  mean: 20.4 instead of 19.1
  highest: 23.1 instead of 37.2
  lowest: 18 instead of -127

Look here first
  2026-03-01T08:30:00.000Z  mean: 19.6 instead of 21.3, highest: 19.9 instead of 37.2

What it can see here
  a spike of 0.883 or more, 9 times out of 10
  two or three wrong values in a row, from 2.95
  a value stuck for 6 samples
  a gap of more than 2.5 min
  never a slow drift, nor a steady error
```

Le rapport est en anglais. Il dit ce qui a été trouvé, ce que cela change à la moyenne, où
regarder d'abord, et ce que le contrôle peut voir. La suite liste les réglages :
déclarés, appris ou coupés, avec la raison.

## Dans ton code

**Chaque valeur a un verdict.** Une valeur refusée est `null`, jamais zéro. Une valeur
suspecte garde son nombre, et reste hors de la moyenne. Ce que le capteur a dit reste dans
`raw`.

```dart
final r = audit[30];
r.raw;     // 37.2
r.quality; // Quality.suspect
r.reasons; // [Reason.spike]
```

**La moyenne dit sur quoi elle repose.** Chaque valeur compte pour le temps qu'elle couvre,
et un trou ne compte pas. Si moins de la moitié du temps est mesurée, il n'y a pas de
moyenne.

```dart
final s = audit.summary();
s.mean.value; // 20.44
s.coverage;   // 0.82
```

`audit.windows(const Duration(days: 1))` donne à chaque jour sa moyenne, son maximum, son
minimum et la part du temps mesurée.

**Il dit à partir de quelle taille il voit un défaut**, dans l'unité de ton signal. Tu sais
donc ce que vaut un rapport sans défaut.

```dart
audit.sight.spike; // 0.883 : un saut de cette taille est vu 9 fois sur 10
audit.sight.stuck; // 6 mesures égales de suite
```

**Où regarder d'abord.** `audit.toReview()` donne les périodes, en général des jours, dont la
moyenne, le maximum ou le minimum dépend d'une valeur marquée. `audit.excursions` donne les
séjours loin du niveau habituel, trop longs pour être des sauts : un capteur sorti de l'eau,
ou un vrai événement. Ces valeurs sont gardées, car un capteur seul ne permet pas de
trancher.

**Les mêmes contrôles, en direct.** Un `Gate` apprend à mesure que les valeurs arrivent.

```dart
flux.transform(Gate(source: 'ceinture', min: 20, max: 250)).listen(print);
```

Chaque verdict arrive trois mesures plus tard, car un saut ne se voit qu'une fois le signal
revenu. Il faut un `Gate` par capteur. Avec `flushAfter`, les dernières valeurs sortent même
si le capteur s'arrête.

**Des questions, quand les données ne suffisent pas.** `audit.rules.questions` contient ce que
toi seul peux savoir : -200 est-il un code du fabricant ? L'horloge était-elle réglée ?
Ajoute ce que tu sais avec `copyWith`, et garde les règles avec `toJson`.

```dart
final regles = audit.rules.copyWith(min: -20, max: 50);
```

## Sur un fichier

```shell
dart pub global activate vouched
vouched donnees.csv
```

Sans Dart, une image de conteneur fait la même chose :

```shell
docker run --rm -v "${PWD}:/data:ro" ghcr.io/gotflo/vouched donnees.csv
```

Pour écrire un fichier avec `--flags`, enlève `:ro`.

![Le rapport de la commande sur la même serre simulée : ce qu'elle a trouvé, où regarder d'abord, et ce qu'elle peut voir.](https://raw.githubusercontent.com/gotflo/vouched/main/packages/vouched/doc/images/report.png)

La commande trouve seule le séparateur, le signe des décimales et la colonne du temps. Si
03/04/2026 ou 00:12 peut se lire de deux façons, elle s'arrête et nomme l'option à ajouter.

| Option | Ce qu'elle fait |
|---|---|
| `--range 20:250` | La plage physiquement possible |
| `--only capteur=A` | Lit seulement les lignes où cette colonne contient ce mot |
| `--nothing -200` | Une valeur qui veut dire « rien » pour ce capteur |
| `--flags sortie.csv` | Écrit chaque valeur, son numéro et sa raison dans un nouveau fichier |
| `--json` | Écrit le rapport pour un programme |
| `--good 95` | Se termine avec le code 1 sous 95 % de bonnes valeurs |

`vouched --help` donne les autres. Les numéros suivent QARTOD (Quality Assurance/Quality
Control of Real-Time Oceanographic Data), les manuels américains des données océaniques :
1 bon, 2 non contrôlé, 3 suspect, 4 mauvais, 9 manquant.

## Essayé sur de vrais capteurs

85 capteurs dans une rivière et dans le sol d'un verger, 15,5 millions de mesures. Des
personnes avaient marqué les défauts à la main. `vouched` a été comparé à deux filtres
courants : une limite de 3 écarts-types autour de la moyenne de la série, et le filtre de
Hampel, qui compare chaque valeur à la médiane de ses voisines.

| | 3 écarts-types | filtre de Hampel | vouched |
|---|---:|---:|---:|
| défauts d'une seule valeur trouvés, rivière | 3 % | 69 % | 67 % |
| défauts d'une seule valeur trouvés, verger | 0 % | 89 % | 90 % |
| valeurs saines écartées, rivière | 0,46 % | 2,25 % | 0,29 % |
| valeurs saines écartées, verger | 0,40 % | 6,24 % | 0,66 % |

Il trouve à peu près autant de défauts que le filtre de Hampel dans ses réglages habituels, et
écarte 8 à 9 fois moins de valeurs saines. Réglé à la main sur ces capteurs, le filtre de
Hampel fait à peu près aussi bien. `vouched` y arrive sans aucun réglage. En direct, il trouve
66 % des défauts d'une seule valeur dans la rivière, et 85 % dans le verger.

Ce qui compte à la fin, c'est le résultat du jour : sa moyenne, son maximum et son minimum.
Les jours avec un défaut, il s'écartait de plus d'un dixième de l'étendue habituelle d'une
journée dans 63 % des cas dans la rivière, sans contrôle. Avec `vouched`, il est faux ou absent
dans 20 % des cas. Dans le verger : 82 %, puis 35 %.

**Une courte liste à lire.** `toReview()` donne 14 jours par an pour un capteur de la rivière,
et 19 dans le verger. Si quelqu'un corrige ces jours sans se tromper, les jours faussés par des
défauts courts passent de 484 à 62 dans la rivière, et de 385 à 82 dans le verger.

**Il trouve les codes sans en inventer.** Dans la rivière, 8 630 mesures valaient 7999, et des
personnes les avaient toutes marquées. `vouched` les a toutes prises pour un code. Sur les
cinq jeux essayés, il n'a rien pris d'autre pour un code, à part le -200 plus haut.

![Deux semaines de la conductivité de la rivière. Deux valeurs tombent à 7,8 et 11,6 microsiemens par centimètre parmi des valeurs proches de 390. Le minimum vaut 7,8 sans contrôle, et 380 une fois contrôlé.](https://raw.githubusercontent.com/gotflo/vouched/main/packages/vouched/doc/images/river_fr.png)

Pendant ces deux semaines, des techniciens avaient corrigé deux valeurs. `vouched` marque les
deux mêmes, et aucune autre.

**Il sait jusqu'où il voit.** Pour chaque signal, il annonce la taille du saut qu'il voit
9 fois sur 10, ou dit qu'il ne cherche pas les sauts. La rivière et le verger avaient aidé à
choisir les règles. J'ai donc vérifié ce point une seule fois sur trois jeux publics qui
n'avaient jamais servi. J'y ai ajouté des sauts de cette taille : 90 à 91 % ont été vus, dans
286 séries.

[Tous les résultats](doc/results.md) (en anglais) sont publiés, les bons et les autres, avec
leurs marges, la méthode et la source des données.

## Comment il décide

| Contrôle | Une valeur est marquée quand |
|---|---|
| Saut | elle est trop loin de la médiane de ses 3 voisines de chaque côté (filtre de Hampel). La limite suit le bruit du signal |
| Sauts de suite | deux ou trois valeurs partent ensemble, 4 fois plus loin que ce qu'il faut à une valeur seule |
| Valeur figée | elle se répète plus longtemps que le hasard ne le permet, et 3 fois plus que la plus longue suite habituelle |
| Trou | rien n'est venu pendant 2,5 intervalles habituels, ou plus si le rythme est irrégulier |
| Code | c'est un code connu comme -999, ou une valeur extrême qui revient sans cesse de très loin |
| Temps | son heure se répète ou recule |
| Plage | elle sort de ce que tu as déclaré |

`methods` donne la source de chaque règle, ou dit que le chiffre est mon choix.

## Bon à savoir

- Il marque et explique. Il ne lisse pas le signal et ne remplit pas les trous.
- Sur les jeux nouveaux que j'ai essayés, il a écarté jusqu'à 2 % des valeurs saines.
  Elles ne sont pas effacées : elles restent dans `raw`, et `toReview()` montre les périodes
  où cela compte.
- Les signaux faits de pics pointus, comme la pluie ou un électrocardiogramme, sont les plus
  difficiles pour lui. Regarde la liste avant de te fier à un maximum.
- Au-delà de trois valeurs fausses de suite, il ne voit plus un saut. `audit.excursions` donne
  les plus grands de ces séjours.
- Un capteur seul ne permet pas de voir une dérive lente. Pour cela, compare-le à un autre.
- Il lui faut 30 mesures pour apprendre d'un fichier, et 60 avant de juger en direct.
- Il n'est pas fait pour des décisions médicales ou de sécurité.

Il lit mal ton capteur ? Ouvre un ticket avec le rapport. Quelques lignes du fichier aident
aussi, sans nom ni lieu.

## Licence

BSD 3-Clause.
