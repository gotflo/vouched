# vouched_chart

[![essais](https://img.shields.io/github/actions/workflow/status/gotflo/vouched/paquets.yml?branch=main&label=essais)](https://github.com/gotflo/vouched/actions/workflows/paquets.yml)
[![note pub.dev](https://img.shields.io/pub/points/vouched_chart?label=note%20pub.dev)](https://pub.dev/packages/vouched_chart/score)
[![version](https://img.shields.io/pub/v/vouched_chart?label=version&color=blue)](https://pub.dev/packages/vouched_chart)

Un graphique Flutter qui montre ce qu'un capteur a vraiment mesuré.

La plupart des graphiques dessinent un saut, un capteur figé et un `-999` comme
n'importe quelle valeur, et relient les deux bords d'un trou par un trait.
Celui-ci nomme chaque défaut et te dit pourquoi. Ce qui est sûrement faux est
écarté de la moyenne. Ce qui est seulement douteux compte encore, et le graphique
le dit.

C'est un graphique en courbes pour les séries temporelles de capteurs et d'objets
connectés (Internet des objets, IoT), en direct ou après coup, par exemple dans un
tableau de bord de surveillance. Il prend tout nombre qui vient avec une heure. La
détection des valeurs aberrantes et des anomalies vient de
[`vouched`](https://pub.dev/packages/vouched), qui apprend dans tes données ce qui
est normal.

[Read in English](https://github.com/gotflo/vouched/blob/main/packages/vouched_chart/README.md)

![Trois jours simulés d'une serre. Un saut, une valeur figée pendant 5,8 heures, un trou de 5,2 heures et un code -999 sont nommés sur la courbe. La moyenne est de 22,2 degrés, valeurs douteuses comprises, et la moyenne brute de 19,7.](https://raw.githubusercontent.com/gotflo/vouched/main/packages/vouched_chart/doc/images/chart_fr.png)

## Plateformes

| | Android | iOS | macOS | Web | Linux | Windows |
|---|:---:|:---:|:---:|:---:|:---:|:---:|
| Prise en charge | ✅ | ✅ | ✅ | ✅ | ✅ | ✅ |

## Commencer

```shell
flutter pub add vouched_chart
```

```dart
import 'package:vouched_chart/vouched_chart.dart';

// Une fois, hors de build. Les mesures sont des (DateTime, double?).
final audit = Audit.of(samples, source: 'Serre');

// Puis, où tu veux dans la page.
VouchedChart(audit, unit: '°C', labels: const VouchedLabels.fr())
```

Il n'y a rien à régler. Le graphique prend les couleurs et la police de ton
thème, clair ou sombre.

Si ton application utilise `material_ui`, le paquet Material pour Flutter 3.47 et
plus, entoure le graphique de son `MaterialUiCompatibilityBridge`. Sans lui, le
graphique ne voit pas ton thème. Ce pont est temporaire, et Flutter le marque
comme déprécié.

- Touche un défaut, ou utilise les flèches du clavier, pour savoir pourquoi c'en
  est un. Un appui ailleurs, ou la souris, donne une valeur et son heure.
- Marque pleine : la valeur est écartée de la moyenne. Marque creuse : elle
  compte encore.
- L'échelle suit les bonnes valeurs. Un triangle marque un défaut trop loin pour
  y tenir.

Si ton capteur se trompe souvent, `Audit.of(samples, leaveOut: LeaveOut.marked)`
écarte tous les défauts de la moyenne.

## Avec un vrai brassard

Quatorze minutes de vraie fréquence cardiaque, mesurée par un brassard optique. Trois fois, il
n'a rien pu lire et a envoyé 0, pendant deux minutes en tout.

![Une vraie fréquence cardiaque sur 14 minutes. Trois passages à 0 sont nommés hors limites sur la courbe, le plus long dure 1,5 minute. La moyenne est de 64 bpm, la brute de 55.](https://raw.githubusercontent.com/gotflo/vouched/main/packages/vouched_chart/doc/images/heart_rate_fr.png)

Une moyenne ordinaire donne 55 bpm. Le graphique donne 64, et une ceinture portée en même temps
donne 65 sur les mêmes secondes. Il suffit de dire ce qui est possible pour un cœur :

```dart
Audit.of(samples, source: 'Fréquence cardiaque', min: 20, max: 250)
```

L'enregistrement et le code sont dans l'[exemple de vouched](https://github.com/gotflo/vouched/blob/main/packages/vouched/example/heart_rate.dart).

## En direct

```dart
final gate = LiveGate(gate: Gate(min: 20, max: 250)); // un par capteur
gate.follow(capteur); // un Stream<Sample>, ou gate.add(heure, valeur)

VouchedChart.live(
  gate,
  unit: 'bpm',
  window: const Duration(minutes: 2),
  labels: const VouchedLabels.fr(),
)
```

Les 60 premières mesures sont plus pâles : le contrôle apprend encore. Les trois
dernières sont en pointillé : un saut ne se voit qu'une fois le signal revenu.
Appelle `gate.dispose()` dans le `dispose` de ta page.

Trois réglages de `LiveGate` à connaître :

- `silentAfter` : un capteur qui s'arrête se voit alors comme un trou qui
  grandit. Sans lui, le graphique attend.
- `keep` : combien de mesures sont gardées, 20 000 par défaut. La fenêtre ne peut
  pas remonter plus loin.
- `follow(capteur, onError: ...)` : une erreur du flux t'arrive. Le graphique
  continue avec la suite.

## À ta façon

```dart
VouchedChart(
  audit,
  labels: const VouchedLabels.fr(spike: 'Pic'),
  hide: const {VouchedPart.grid, VouchedPart.ribbon},
  style: const VouchedStyle(
    line: Colors.teal,
    trace: VouchedTrace.area,
    marker: VouchedMarker.diamond,
    band: VouchedBand.hatched,
  ),
)
```

| Pour changer | Utilise |
|---|---|
| La couleur du signal, du texte, de la carte et de chaque défaut | `VouchedStyle` |
| La police, la taille, le trait, les coins, l'espace autour | `VouchedStyle` |
| Trait, points ou aire. Rond, losange ou carré. Plein, hachures ou contour | `trace`, `marker`, `band` |
| Le nom des défauts | `VouchedLabels.fr(spike: 'Pic')` |
| N'importe quel autre mot | Étends `VouchedFrench` ou `VouchedEnglish` |
| Une autre langue | Étends `VouchedLabels` |
| Ce qui est montré | `hide` |
| La partie montrée, avec sa propre moyenne | `from`, `to` |
| Ce qui se passe quand un défaut est choisi | `onSelected` |

Les mots sont en anglais par défaut. `VouchedLabels.fr()` les met en français.

Pour donner le même style à tous les graphiques, mets-le dans ton thème :
`ThemeData(extensions: const [VouchedStyle(line: Colors.teal)])`. Avec
`material_ui`, le thème ne peut pas le porter : donne le même `style` à chaque
graphique.

Une couleur trop proche du fond est un peu renforcée, juste assez pour se lire.
`keepReadable: false` l'interdit.

## Dans une liste

```dart
VouchedRibbon(audit, title: 'Serre', unit: '°C', labels: const VouchedLabels.fr())
```

Une bande fine pour tout un signal, avec la part de bonnes valeurs et la moyenne.
`VouchedRibbon.live(gate)` suit un capteur et donne sa dernière bonne valeur.

## Pour tout le monde

- Quand les noms ne tiennent pas, des numéros et une liste prennent le relais.
  Après neuf défauts, ou s'ils sont trop proches, la liste les compte par sorte,
  et chaque appui mène au suivant.
- Un lecteur d'écran dit combien il y a de défauts de chaque sorte, puis les
  parcourt un à un, avec la raison de chacun. Essayé avec TalkBack, le
  lecteur d'écran d'Android.
- Le texte suit la taille choisie sur l'appareil, et rien n'est animé quand il
  demande moins de mouvement.

## Limites connues

- Un seul signal par graphique, et pas de zoom à deux doigts : donne `from` et
  `to`.
- Une longue série se prépare sur le fil principal. Un million de mesures passe,
  avec une pause au premier affichage.
- Le graphique et la bande ne peuvent pas se placer directement dans un
  `IntrinsicHeight`, un `IntrinsicWidth` ou un `AlertDialog`. Un `Dialog` convient.
- Il faut 30 mesures pour apprendre ce qui est normal. Avec moins, il refuse
  seulement une valeur vide ou infinie, un code que tu as donné, une valeur hors
  de tes limites, ou une heure qui recule.
- Il n'a pas encore été essayé sur un iPhone.
- Il dit ce que `vouched` a trouvé, rien de plus. Un défaut qui ressemble à une
  valeur normale ne se voit pas.

## Licence

BSD 3-Clause.
