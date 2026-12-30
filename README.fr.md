# vouched

[![essais](https://img.shields.io/github/actions/workflow/status/gotflo/vouched/paquets.yml?branch=main&label=essais)](https://github.com/gotflo/vouched/actions/workflows/paquets.yml)
[![pub](https://img.shields.io/pub/v/vouched?label=vouched&color=blue)](https://pub.dev/packages/vouched)
[![pub](https://img.shields.io/pub/v/vouched_chart?label=vouched_chart&color=blue)](https://pub.dev/packages/vouched_chart)
[![npm](https://img.shields.io/npm/v/%40gotflo%2Fvouched?label=npm)](https://www.npmjs.com/package/@gotflo/vouched)

`vouched` repère les mauvaises mesures d'un capteur avant qu'elles atteignent tes moyennes, tes
graphiques et tes alertes.

Il apprend ce qui est normal pour chaque capteur, écarte ce qui est sûrement faux, garde ce qui
est seulement douteux avec une marque, et donne la raison chaque fois.

Utilise-le pour la détection de valeurs aberrantes, la détection d'anomalies et le contrôle
qualité des séries temporelles de capteurs et d'objets connectés (Internet des objets, IoT) :
température, humidité, pression, qualité de l'air et de l'eau, énergie. Ton code peut lire les
mesures dans un fichier ou une base de données, ou les recevoir en direct par Bluetooth ou MQTT.
`vouched` a seulement besoin de chaque mesure et de son heure.

**[Essaie-le dans ton navigateur](https://gotflo.github.io/vouched/)** avec un de tes fichiers, ou avec
l'exemple. Ton fichier est lu sur ton ordinateur et n'est envoyé nulle part.

[Read in English](README.md)

![Trois jours simulés dans une serre : un saut, une valeur figée, un trou et un code -999, chacun nommé par vouched.](packages/vouched/doc/images/signal_fr.png)

## Les paquets

| Paquet | Pour | Installation |
|---|---|---|
| [`vouched`](packages/vouched/README.fr.md) | Dart et Flutter | `dart pub add vouched` |
| La commande `vouched` | Les fichiers CSV, sans rien programmer | `dart pub global activate vouched` |
| [`vouched_chart`](packages/vouched_chart/README.fr.md) | Flutter, pour voir chaque défaut nommé sur un graphique | `flutter pub add vouched_chart` |
| [`@gotflo/vouched`](packages/vouched_js/README.fr.md) | JavaScript et TypeScript, dans Node et dans le navigateur | `npm install @gotflo/vouched` |

Le paquet JavaScript est compilé depuis le code Dart, puis comparé à lui valeur par valeur.
La commande existe aussi en [image de conteneur](https://github.com/users/gotflo/packages/container/package/vouched).

## Ce qu'il vaut

Sur 15,5 millions de vraies mesures, il trouve à peu près autant de défauts isolés que le filtre
de Hampel avec ses réglages habituels, et marque 8 à 9 fois moins de valeurs saines, sans aucun
réglage.

Ces mesures ont servi à choisir ses règles, et un filtre de Hampel réglé à la main sur elles fait
à peu près aussi bien. Dans une rivière qui n'avait pas servi, il en trouve moins (63 % contre
73 %) et marque 6 fois moins de valeurs saines.
[Tous les résultats](packages/vouched/doc/results.md) (en anglais) disent comment chaque chiffre a
été mesuré.

Sur 14 minutes de vraie fréquence cardiaque, un brassard optique n'a rien pu lire à trois reprises et
a envoyé 0, pendant deux minutes en tout. Une moyenne ordinaire donne 55 bpm. Avec
`min: 20, max: 250`, `vouched` donne 64, et une ceinture portée en même temps donne 65 sur les mêmes
secondes.

![Une vraie fréquence cardiaque sur 14 minutes. Trois passages à 0 sont nommés hors limites sur la courbe, le plus long dure 1,5 minute. La moyenne est de 64 bpm, la brute de 55.](packages/vouched_chart/doc/images/heart_rate_fr.png)

[L'enregistrement et le code](packages/vouched/example/heart_rate.dart) sont dans les exemples.

## Travailler sur le code

| Commande | Ce qu'elle fait |
|---|---|
| `cd packages/vouched && dart pub get && dart test` | Essaie `vouched` |
| `cd packages/vouched_chart && flutter pub get && flutter test` | Essaie le graphique |
| `cd packages/vouched_js && npm run build && npm test` | Compile le paquet JavaScript (il faut aussi Dart) et l'essaie |
| `cd demo && npm run build && npm test` | Construit la page de démonstration dans `demo/dist` et l'essaie, une fois le paquet JavaScript compilé |

Il juge mal les mesures de ton capteur ? [Ouvre un ticket](https://github.com/gotflo/vouched/issues)
avec le rapport, et quelques lignes du fichier si tu peux, sans nom ni lieu.

## Bon à savoir

- Il marque et explique. Il ne lisse pas le signal et ne remplit pas les trous.
- Un capteur seul ne permet pas de voir une dérive lente ni une erreur constante.
- Il n'a pas encore été essayé sur un iPhone, ni dans Firefox ou Safari.
- Il n'est pas fait pour des décisions médicales ou de sécurité.

## Licence

BSD 3 clauses. La police Poppins, qui sert à dessiner les images, est sous
[SIL Open Font License](google_fonts/OFL.txt).
