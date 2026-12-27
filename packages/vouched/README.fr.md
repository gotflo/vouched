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
3. **Les mêmes contrôles en direct.** `Gate` apprend en route et suit un signal
   qui change. Avec les mêmes règles, le direct et l'après-coup donnent les mêmes
   verdicts, sauf un : en direct, une valeur figée ne se remarque qu'une fois
   qu'elle a duré, alors que l'après-coup la marque depuis le début. Un verdict
   arrive trois mesures plus tard, car un saut ne se voit qu'au retour du
   signal. Si le capteur s'arrête, `flushAfter` remet les dernières. Utilise un
   gate par capteur.
4. **Une question quand les données ne peuvent pas trancher.** Ce 0 isolé est-il
   un vrai zéro ? Cette valeur constante vient-elle d'un capteur figé ? L'horloge
   était-elle réglée ?
5. **Des règles à garder.** `toJson` et `fromJson` conservent ce qui a été appris,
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

## Limites connues

- Il ne répare rien : ni lissage, ni remplissage.
- Il ne voit pas une dérive lente, ni un capteur faux de façon régulière. Un
  capteur seul ne peut pas le dire.
- Il manque les sauts proches de la taille du bruit, et quatre grands sauts sur
  dix dans un électrocardiogramme (ECG), dont les pics se ressemblent.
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
- Il est jeune : à part un vrai enregistrement de 11 minutes, tous les essais
  utilisent des signaux simulés.

Les mesures de performance et la façon de décider sont dans la
[version anglaise](README.md#what-it-finds-measured).

## Licence

BSD 3 clauses. L'application du même dépôt a sa propre licence.
