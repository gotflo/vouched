# vouched

[![essais](https://img.shields.io/github/actions/workflow/status/gotflo/vouched/paquets.yml?branch=main&label=essais)](https://github.com/gotflo/vouched/actions/workflows/paquets.yml)
[![note pub.dev](https://img.shields.io/pub/points/vouched?label=note%20pub.dev)](https://pub.dev/packages/vouched/score)
[![version](https://img.shields.io/pub/v/vouched?label=version&color=blue)](https://pub.dev/packages/vouched)

`vouched` repère les mauvaises mesures d'un capteur avant qu'elles atteignent tes moyennes, tes
graphiques et tes alertes.

Un capteur saute, se fige, se tait, ou écrit `-999` quand on le débranche. Une seule valeur
de ce genre suffit à fausser une moyenne, à créer un faux record ou à déclencher une alerte
pour rien.

`vouched` apprend ce qui est normal pour chaque capteur à partir de ses propres mesures. Il
écarte ce qui est sûrement faux et garde ce qui est seulement douteux, avec une marque. Chaque
fois, il donne la raison. D'habitude, il n'y a rien à régler.

Utilise-le pour la détection de valeurs aberrantes, la détection d'anomalies et le contrôle
qualité des séries temporelles de capteurs et d'objets connectés (Internet des objets, IoT) :
température, humidité, pression, qualité de l'air et de l'eau, énergie. Ton code peut lire les
mesures dans un fichier ou une base de données, ou les recevoir en direct par Bluetooth ou MQTT.
`vouched` a seulement besoin de chaque mesure et de son heure.

[Read in English](README.md)

![Trois jours simulés dans une serre : un saut, une valeur figée 6 heures, un trou de 5 heures et un code -999, chacun nommé. La moyenne vaut 20,3 degrés sans contrôle, et 21,5 une fois contrôlée.](https://raw.githubusercontent.com/gotflo/vouched/main/packages/vouched/doc/images/signal_fr.png)

## Ce que ça change

Voici un fichier public, le jeu de données Air Quality, de l'UCI Machine Learning Repository :
environ un an dans une ville d'Italie, où une valeur manquante est écrite -200. J'ai donné le
fichier à `vouched`, sans aucune option.

| Moyenne sur l'année | Le fichier tel quel | Avec `vouched` | Codes écartés à la main |
|---|---:|---:|---:|
| monoxyde de carbone, mg/m³ | -34,2 | 2,15 | 2,15 |
| température, °C | 9,8 | 18,3 | 18,3 |
| humidité relative, % | 39,5 | 49,2 | 49,2 |

Il a pris -200 pour un code dans les 13 colonnes, l'a écarté, et a demandé une confirmation. La
commande et sa sortie sont dans [les résultats](doc/results.md#air-quality).

## Ce qu'il fait pour ton application

| Quand ton application | `vouched` |
|---|---|
| affiche une moyenne, un maximum ou un minimum | écarte ce qui est sûrement faux, dit quand le résultat repose sur un doute, et quelle part du temps a vraiment été mesurée |
| envoie une alerte | juge un saut isolé trois mesures plus tard : l'alerte peut attendre ce verdict |
| trace un graphique | donne à chaque valeur un verdict, pour la montrer ou la cacher, et la raison quand elle est marquée |
| lit un capteur inconnu | apprend son rythme, son bruit et sa résolution |
| garde des fichiers ou les envoie | écrit un numéro de qualité à côté de chaque valeur |

Il tourne partout où Dart tourne : un téléphone, un navigateur, un serveur. Il ne dépend
d'aucun autre paquet et n'utilise jamais le réseau : les mesures restent où elles sont. Sur
mon ordinateur, il contrôle après coup environ 400 000 mesures par seconde.

## Plateformes

| | Android | iOS | macOS | Web | Linux | Windows |
|---|:---:|:---:|:---:|:---:|:---:|:---:|
| Prise en charge | ✅ | ✅ | ✅ | ✅ | ✅ | ✅ |

## Commencer

```shell
dart pub add vouched
```

```dart
import 'package:vouched/vouched.dart';

// samples : des paires (DateTime, double?) dans l'ordre de lecture, null si la valeur manque
final audit = Audit.of(samples, source: 'thermometer');
print(audit.report());
```

```text
thermometer
100 samples over 2 h, 98% good
81.7% of the time was really measured

Found
  gap: 1, 21 min in all
  placeholder code: 1
  spike: 1, left out

Without what was left out
  mean: 20.4 instead of 19.1
  highest: 23.1 instead of 37.2
  lowest: 18 instead of -127

Look here first: what changes if the marked values are wrong
  2026-03-01T08:30:00.000Z  mean: 19.6 instead of 21.3, highest: 19.9 instead of 37.2

What it can see here
  a spike of 0.883 or more, 9 times out of 10
  two or three wrong values in a row, from 2.95
  a value stuck for 6 samples
  a gap of more than 2.5 min
  never a slow drift, nor a steady error
```

Le rapport est en anglais. Il dit ce qui a été trouvé, ce que cela change à la moyenne, où
regarder d'abord, et ce que le contrôle peut voir. La suite du rapport liste les réglages :
déclarés, appris ou coupés, avec la raison. Les mesures sont dans
[l'exemple](example/vouched_example.dart). Avec un fichier CSV,
[une seule commande](#sur-un-fichier) fait la même chose.

## Dans ton code

**Chaque valeur a un verdict.** Une valeur sûrement fausse est écartée : son verdict est
`refused`, et elle vaut `null`, jamais zéro. Une valeur douteuse reste : son verdict est
`suspect`, elle garde son nombre et compte dans la moyenne, sauf si son heure se répète. La mesure
d'origine est toujours dans `raw`.

```dart
final r = audit[30];
r.raw;     // 37.2
r.quality; // Quality.refused
r.reasons; // [Reason.spike]
```

Tu as le dernier mot : `LeaveOut.marked` écarte aussi les valeurs douteuses, et
`LeaveOut.nothing` garde toutes les valeurs, sauf un code connu, une valeur hors de ta plage
ou un temps qui recule.

**La moyenne dit sur quoi elle repose.** Chaque valeur compte pour le temps qu'elle couvre,
et un trou ne compte pas. Si moins de la moitié du temps est mesurée, il n'y a pas de
moyenne. Si des valeurs douteuses couvrent plus d'un vingtième du temps mesuré, ou déplacent
nettement la moyenne, celle-ci reçoit aussi le verdict `suspect`.

```dart
final s = audit.summary();
s.mean.value; // 20.44
s.coverage;   // 0.82
```

`audit.windows(const Duration(days: 1))` donne à chaque jour sa moyenne, son maximum, son
minimum et la part du temps mesurée.

**Il dit à partir de quelle taille il voit un défaut**, dans l'unité de ton signal. Tu sais
donc ce que vaut un rapport qui n'a rien trouvé.

```dart
audit.sight.spike; // 0.883 : un saut de cette taille est vu 9 fois sur 10
audit.sight.stuck; // 6 mesures égales de suite
```

**Où regarder d'abord.** `audit.toReview()` donne les périodes, en général des jours, dont la
moyenne, le maximum ou le minimum dépend d'une valeur marquée. `audit.excursions` donne les
moments où le signal reste loin de son niveau habituel, trop longtemps pour un saut : un
capteur sorti de l'eau, ou un vrai événement. Ces valeurs sont gardées, car un capteur seul ne
permet pas de trancher.

**Les mêmes contrôles, en direct.** Un `Gate` apprend à mesure que les valeurs arrivent.

```dart
Gate(source: 'ceinture', min: 20, max: 250).bind(flux).listen(print);
```

Chaque verdict arrive trois mesures plus tard, car un saut ne se voit qu'une fois le signal
revenu. Il faut un `Gate` par capteur. Avec `flushAfter`, les dernières valeurs sortent même
si le capteur s'arrête.

**Des questions, quand les données ne suffisent pas.** `audit.rules.questions` contient les
questions auxquelles toi seul peux répondre : -200 est-il un code du fabricant ? Ces pics
courts sont-ils une panne, ou une porte qui s'ouvre ? Ajoute ce que tu sais avec `copyWith`, et
garde les règles avec `toJson`.

```dart
final regles = audit.rules.copyWith(
  max: 50,
  placeholders: {...audit.rules.placeholders, -200},
);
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

Pour écrire un fichier avec `--flags`, enlève `:ro`. Sous Linux, ajoute aussi
`--user "$(id -u)"`.

![Le rapport de la commande sur la même serre simulée : ce qu'elle a trouvé, où regarder d'abord, et ce qu'elle peut voir.](https://raw.githubusercontent.com/gotflo/vouched/main/packages/vouched/doc/images/report.png)

La commande trouve seule le séparateur, le séparateur décimal et la colonne du temps. Si
03/04/2026 ou 00:12 peut se lire de deux façons, elle s'arrête et nomme l'option à ajouter.

| Option | Ce qu'elle fait |
|---|---|
| `--range 20:250` | La plage physiquement possible |
| `--only capteur=A` | Lit seulement les lignes où cette colonne vaut exactement ce mot |
| `--nothing -200` | Une valeur qui veut dire « rien » pour ce capteur |
| `--leave-out marked` | Écarte aussi les valeurs douteuses |
| `--flags sortie.csv` | Écrit chaque valeur, son numéro et sa raison dans un nouveau fichier. Une valeur refusée reste vide |
| `--json` | Écrit le rapport pour un programme |
| `--good 95` | Se termine avec le code 1 sous 95 % de bonnes valeurs |

`vouched --help` donne les autres. Les numéros de qualité sont ceux de Quality Assurance/Quality
Control of Real-Time Oceanographic Data (QARTOD), les manuels américains des données océaniques :
1 bon, 2 non contrôlé, 3 suspect, 4 mauvais, 9 manquant.

## Essayé sur de vrais capteurs

85 capteurs dans une rivière et dans le sol d'un verger, 15,5 millions de mesures. Puis 154
capteurs d'une autre rivière, 4,9 millions de mesures, que je n'ai ouvertes qu'une fois les
règles fixées. Des personnes avaient signalé les défauts. On appelle saine une valeur loin de
tous ces défauts.

`vouched` a été comparé à deux filtres courants : une limite de 3 écarts-types autour de la
moyenne de la série, et le filtre de Hampel, qui compare chaque valeur à la médiane de ses
voisines.

| | 3 écarts-types | filtre de Hampel | vouched |
|---|---:|---:|---:|
| défauts d'une seule valeur trouvés, rivière | 3 % | 69 % | 67 % |
| défauts d'une seule valeur trouvés, verger | 0 % | 89 % | 90 % |
| défauts d'une seule valeur trouvés, nouvelle rivière | 6 % | 73 % | 63 % |
| valeurs saines marquées, rivière | 0,46 % | 2,25 % | 0,29 % |
| valeurs saines marquées, verger | 0,40 % | 6,24 % | 0,66 % |
| valeurs saines marquées, nouvelle rivière | 0,34 % | 2,66 % | 0,43 % |

Sans aucun réglage, il marque 6 à 9 fois moins de valeurs saines que le filtre de Hampel avec ses
réglages habituels. Il trouve à peu près autant de défauts dans les deux premiers jeux, qui ont
servi à choisir ses règles, et moins dans la nouvelle rivière. Réglé à la main sur les deux
premiers, le filtre de Hampel fait à peu près aussi bien que `vouched` sur les trois. En direct,
`vouched` trouve 66 %, 85 % et 59 % de ces défauts.

Ce qui compte à la fin, c'est le résultat du jour : sa moyenne, son maximum et son minimum. On
compare chaque jour à ce qu'il serait sans les défauts. Il est faux quand l'un des trois s'en
écarte de plus d'un dixième de l'étendue habituelle d'un jour, ou quand la moitié de ses valeurs
ont disparu. Seuls les défauts de 1 à 3 valeurs
comptent ici.

| Jours au résultat faux | Rivière | Verger | Nouvelle rivière |
|---|---:|---:|---:|
| sans contrôle | 484 | 385 | 4 832 |
| filtre de Hampel, réglages habituels | 1 280 | 4 359 | 4 674 |
| `vouched`, tel quel | 410 | 386 | 4 741 |
| `vouched`, avec `LeaveOut.marked` | 1 099 | 1 084 | 3 789 |
| `vouched`, une fois les jours de sa liste corrigés par une personne | 62 | 82 | 952 |

Tel quel, `vouched` n'écarte que ce qui est sûrement faux, et touche moins d'un jour sain sur
500. Cela convient aux capteurs dont les défauts sont rares. Le filtre de
[SaQC](https://git.ufz.de/rdm-software/saqc), un paquet Python, fait aussi bien sur les deux
premiers jeux une fois réglé à la main sur eux, et fait mieux dans la nouvelle rivière.

**Il pose la question quand de grands sauts reviennent toujours du même côté.** Sont-ils réels,
ou le capteur se trompe-t-il souvent, parce qu'il s'encrasse par exemple ? Dans la nouvelle
rivière, il l'a posée pour 40 capteurs sur 154 : les 18 sondes de turbidité en faisaient
partie, et aucun thermomètre. Si on répond « il se trompe souvent » pour ces 40 capteurs seulement, avec
`LeaveOut.marked`, il reste 3 860 jours faux au lieu de 4 741. Je l'ai compté après coup. Seule
une personne qui connaît le capteur peut répondre : sur les jeux plus anciens, la même réponse
aurait ajouté 145 jours faux.

**Une liste à vérifier.** `toReview()` donne les jours dont le résultat peut être faux : 14 par an
pour un capteur de la rivière, 19 dans le verger, 47 dans la nouvelle rivière. La dernière ligne
du tableau suppose que la personne ne se trompe jamais. Avec la liste du filtre de Hampel réglé à
la main, il resterait 94, 73 et 889 jours faux.

**Il trouve les codes.** Dans la rivière, 8 630 mesures valaient 7999, et des
personnes les avaient toutes signalées. `vouched` les a toutes prises pour un code. Sur les six
jeux essayés, il n'a rien pris d'autre pour un code, à part le -200 plus haut. Une vraie valeur
qui revient toujours pareille, loin des autres, peut quand même être prise pour un code : il
l'écarte et pose la question.

![Deux semaines de la conductivité de la rivière. Deux valeurs tombent à 7,8 et 11,6 microsiemens par centimètre parmi des valeurs proches de 390. Le minimum vaut 7,8 sans contrôle, et 380 une fois contrôlé.](https://raw.githubusercontent.com/gotflo/vouched/main/packages/vouched/doc/images/river_fr.png)

Pendant ces deux semaines, des techniciens avaient corrigé deux valeurs. `vouched` marque les
deux mêmes, et aucune autre.

**Dis-lui ce qui est possible, et le 0 d'un signal perdu ne compte plus dans la moyenne.** Voici
14 minutes de vraie fréquence cardiaque, mesurée par un brassard optique. Trois fois, il n'a rien pu
lire et a envoyé 0, pendant deux minutes en tout. Une moyenne ordinaire donne 54,9 bpm. Avec
`min: 20, max: 250`, `vouched` donne 63,8, et une ceinture portée en même temps donne 64,8 sur les
mêmes secondes. Sans réglage, `vouched` garde les zéros et demande ce qu'ils veulent dire.

![Une vraie fréquence cardiaque sur 14 minutes. Trois passages à 0 sont nommés hors limites sur la courbe, le plus long dure 1,5 minute. La moyenne est de 64 bpm, la brute de 55.](https://raw.githubusercontent.com/gotflo/vouched/main/packages/vouched_chart/doc/images/heart_rate_fr.png)

L'image est dessinée par [vouched_chart](https://pub.dev/packages/vouched_chart), pour Flutter. L'enregistrement et le code sont dans
[l'exemple](https://github.com/gotflo/vouched/blob/main/packages/vouched/example/heart_rate.dart).

**Il sait jusqu'où il voit.** Pour chaque signal, il annonce la taille du saut qu'il voit
9 fois sur 10, ou dit qu'il ne cherche pas les sauts. Je l'ai vérifié une seule fois sur trois
jeux publics qui n'avaient jamais servi, en y ajoutant des sauts de cette taille : 90 à 91 % ont
été vus, dans 286 séries. Dans la nouvelle rivière : 93 %, dans 153 séries. Les vrais défauts
sont plus difficiles à voir : 79 % de ceux d'au moins cette taille y ont été vus.

[Tous les résultats](doc/results.md) (en anglais) sont publiés, les bons et les autres, avec
leurs marges, la méthode et la source des données.

## Comment il décide

| Contrôle | Une valeur est marquée quand |
|---|---|
| Saut | elle est trop loin de la médiane de ses 3 voisines de chaque côté (filtre de Hampel). La limite suit le bruit du signal |
| Sauts de suite | deux ou trois valeurs de suite s'éloignent ensemble, 4 fois plus loin qu'il ne le faut pour une valeur seule |
| Valeur figée | elle se répète trop longtemps pour que ce soit un hasard, et 3 fois plus que la plus longue suite habituelle |
| Trou | rien n'est venu pendant 2,5 intervalles habituels, ou plus si le rythme est irrégulier |
| Code | c'est un code connu comme -999, ou une valeur extrême, très loin des autres, qui revient sans cesse |
| Temps | son heure se répète ou recule |
| Plage | elle sort de ce que tu as déclaré |

**Ce qui est écarté**, si tu ne choisis pas autre chose : un code connu ou une valeur qui y
ressemble, une valeur hors de ta plage, une heure qui recule, et un saut sûrement faux. Un
tel saut va 5 fois au-delà de sa limite, loin de toutes les valeurs voisines, revient aussitôt,
et ne se répète pas souvent. Tout le reste est gardé dans les résultats, avec une marque.

Pour les cinq premiers contrôles, `methods` donne la source de la règle, ou dit que le chiffre
est mon choix.

## Bon à savoir

- Il marque et explique. Il ne lisse pas le signal et ne remplit pas les trous.
- Sur de nouveaux jeux de données, il a marqué jusqu'à 2 % des valeurs saines. Presque toutes
  restent dans les résultats, et `toReview()` montre les périodes où cela compte.
- Un événement rare, vu sur une seule mesure, ressemble à une panne. Si ton capteur sert
  justement à voir ces événements (un choc, la pluie, une porte qui s'ouvre), utilise
  `LeaveOut.nothing`. Ceux qui reviennent au moins 3 fois, et plus d'une fois sur 2 000 mesures,
  sont gardés, et `vouched` pose la question.
- Cinq valeurs fausses de suite, ou plus, ne sont pas vues comme un saut. Quand il y en a quatre,
  il en rate une partie. Quand elles s'éloignent beaucoup, `audit.excursions` les donne.
- Un capteur seul ne permet pas de voir une dérive lente. Pour cela, compare-le à un autre.
- Il lui faut 30 mesures pour apprendre d'un fichier, et 60 avant de juger en direct.
- Il n'a pas encore été essayé sur un iPhone.
- Il n'est pas fait pour des décisions médicales ou de sécurité.

Il juge mal les mesures de ton capteur ? Ouvre un ticket avec le rapport. Quelques lignes du
fichier aident aussi, sans nom ni lieu.

## Licence

BSD 3-Clause.
