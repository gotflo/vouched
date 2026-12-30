# vouched

[![essais](https://img.shields.io/github/actions/workflow/status/gotflo/vouched/paquets.yml?branch=main&label=essais)](https://github.com/gotflo/vouched/actions/workflows/paquets.yml)
[![npm](https://img.shields.io/npm/v/%40gotflo%2Fvouched?label=npm)](https://www.npmjs.com/package/@gotflo/vouched)
[![types](https://img.shields.io/npm/types/%40gotflo%2Fvouched)](https://www.npmjs.com/package/@gotflo/vouched)

**`vouched` repère les mauvaises mesures d'un capteur avant qu'elles atteignent tes moyennes,
tes graphiques et tes alertes.**

Un capteur saute, se fige, se tait, ou écrit -127 quand sa sonde se débranche. Une seule
valeur de ce genre suffit à fausser une moyenne, à créer un faux record ou à déclencher une
alerte pour rien. `vouched` apprend ce qui est normal pour chaque capteur. Il écarte ce qui est
sûrement faux et garde ce qui est seulement douteux, avec une marque. Chaque fois, il donne la
raison. D'habitude, il n'y a rien à régler.

Utilise-le pour la détection de valeurs aberrantes, la détection d'anomalies et le contrôle
qualité des séries temporelles de capteurs et d'objets connectés (Internet des objets, IoT) :
température, humidité, pression, qualité de l'air et de l'eau, énergie. Ton code peut lire les
mesures dans un fichier ou une base de données, ou les recevoir en direct par Bluetooth ou MQTT.
`vouched` a seulement besoin de chaque mesure et de son heure.

Il fonctionne dans Node et dans le navigateur, après coup ou en direct.
Il ne dépend d'aucun autre paquet et n'utilise jamais le réseau : les mesures restent où
elles sont.

[In English](README.md)

## Plateformes

| | Node 20 et suivants | Chrome | Firefox | Safari |
|---|:---:|:---:|:---:|:---:|
| Prise en charge | ✅ | ✅ | ✅ | ✅ |

## Commencer

```shell
npm install @gotflo/vouched
```

```js
import { audit } from '@gotflo/vouched';

// samples : des paires [temps, valeur], avec null si la valeur manque
const result = audit(samples, { source: 'thermometer' });
console.log(result.report());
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
```

C'est le début du rapport, qui est en anglais. La suite dit où regarder d'abord, à partir de
quelle taille un défaut se voit dans ce signal, et pourquoi chaque réglage a été choisi. Les
mesures sont dans [l'exemple](https://github.com/gotflo/vouched/blob/main/packages/vouched_js/example/thermometer.mjs).

Le moment d'une mesure est une `Date`, des millisecondes depuis 1970, ou un texte ISO. Une valeur
manquante est `null`. Pour une longue série, donne les colonnes : `audit({ times, values })`.

Donne les mesures dans l'ordre où elles ont été lues, de la plus ancienne à la plus récente ou
l'inverse. Un temps qui recule est écarté : trie le résultat d'une requête avant de le contrôler.

## Dans ton code

**Chaque valeur a un verdict.** Une valeur sûrement fausse est écartée : son verdict est
`refused`, et elle vaut `null`, jamais zéro. Une valeur douteuse reste : son verdict est
`suspect`, elle garde son nombre et compte dans la moyenne, sauf si son heure se répète. La mesure
d'origine est toujours dans `raw`. Avec `leaveOut: 'marked'`, les valeurs douteuses sont écartées
aussi. Avec `'nothing'`, toutes restent, sauf un code connu, une valeur hors de ta plage ou un
temps qui recule.

```js
const r = result.at(30);
r.raw;     // 37.2
r.quality; // 'refused'
r.reasons; // ['spike']
```

**La moyenne dit sur quoi elle repose.** Chaque valeur compte pour le temps qu'elle couvre, et
un trou ne compte pas. Avec moins de la moitié du temps mesuré, il n'y a pas de moyenne. Quand les
valeurs douteuses occupent plus d'un vingtième de ce temps, ou déplacent nettement la moyenne, la
moyenne est douteuse aussi.

```js
const { mean, coverage } = result.summary();
mean.value; // 20.44
coverage;   // 0.82
```

`result.windows(3_600_000)` fait la même chose pour chaque heure.

**Il dit à partir de quelle taille il voit un défaut**, dans l'unité de ton signal. Tu sais
donc ce que vaut un rapport qui n'a rien trouvé.

```js
result.sight.spike; // 0.883 : un saut de cette taille est vu 9 fois sur 10
```

**Où regarder d'abord.** `result.toReview()` donne les périodes, en général des jours, dont la
moyenne, le maximum ou le minimum dépend d'une valeur marquée.

**Les mêmes contrôles, en direct.** Un `Gate` apprend à mesure que les valeurs arrivent.
Prends-en un par capteur.

```js
import { Gate } from '@gotflo/vouched';

const gate = new Gate({ source: 'boiler', min: 0, max: 110 });

// client : un client MQTT, par exemple
client.on('message', (topic, message) => {
  for (const r of gate.add(Date.now(), parseFloat(message))) {
    if (r.value !== null) save(r.time, r.value, r.quality);
  }
});
```

Chaque verdict arrive trois mesures plus tard, car un saut ne se voit qu'une fois le signal
revenu. `gate.tick(Date.now())` rend les derniers verdicts quand le capteur se tait. Pour un flux
asynchrone, écris `for await (const r of gate.follow(stream))`.

**Des questions, quand les données ne suffisent pas.** `result.rules.questions` contient les
questions auxquelles toi seul peux répondre : -200 est-il un code du fabricant ? Ces pics
sont-ils une panne, ou une porte qui s'ouvre ?

**Ce qui a été appris se garde.** `result.rules` est du simple JSON. Enregistre-le, ajoute ce
que tu sais, et redonne-le.

```js
import { adjustRules, Gate } from '@gotflo/vouched';

const rules = adjustRules(result.rules, { min: -20, max: 50 });
const gate = new Gate({ rules });
```

Les types pour TypeScript sont dans le paquet, avec une ligne sur chaque fonction.

## Essayé sur de vrais capteurs

Le code est celui du [paquet Dart](https://pub.dev/packages/vouched), compilé en JavaScript.
Il a été essayé sur 85 capteurs d'une rivière et d'un verger, soit 15,5 millions de mesures, puis
sur 154 capteurs d'une autre rivière, dont je n'ai ouvert les données qu'une fois les règles
fixées. Des personnes avaient signalé les défauts.

Sans aucun réglage, il marque 6 à 9 fois moins de valeurs saines que le filtre de Hampel avec ses
réglages habituels. Il trouve à peu près autant de défauts d'une seule valeur dans les deux
premiers jeux, qui ont servi à choisir ses règles, et moins dans la nouvelle rivière : 63 % contre
73 %. Réglé à la main sur les deux premiers, le filtre de Hampel fait à peu près aussi bien que
`vouched` sur les trois.

On compare chaque jour à ce qu'il serait sans les défauts. Il est faux quand sa moyenne, son
maximum ou son minimum s'en écarte de plus d'un dixième de l'étendue habituelle d'un jour, ou
quand la moitié de ses valeurs ont disparu. Seuls les défauts de 1 à 3 valeurs comptent ici.

| Jours au résultat faux | Rivière | Verger | Nouvelle rivière |
|---|---:|---:|---:|
| sans contrôle | 484 | 385 | 4 832 |
| filtre de Hampel, réglages habituels | 1 280 | 4 359 | 4 674 |
| `vouched`, tel quel | 410 | 386 | 4 741 |
| `vouched`, avec `leaveOut: 'marked'` | 1 099 | 1 084 | 3 789 |
| `vouched`, une fois les jours de sa liste corrigés sans erreur par une personne | 62 | 82 | 952 |

Quand de grands sauts reviennent toujours du même côté, il demande s'ils sont réels, ou si le
capteur se trompe souvent. Dans la nouvelle rivière, il a posé la question pour 40 capteurs, et
les 18 sondes de turbidité en faisaient partie. Si on répond « il se trompe souvent » pour ces 40 capteurs
seulement, avec `leaveOut: 'marked'`, il reste 3 860 jours faux au lieu de 4 741. Je l'ai compté
après coup. Seule une personne qui connaît le capteur peut répondre : sur les jeux plus anciens,
la même réponse aurait ajouté 145 jours faux.

Le filtre de [SaQC](https://git.ufz.de/rdm-software/saqc), un paquet Python, fait aussi bien que
`vouched` tel quel sur les deux premiers jeux une fois réglé à la main sur eux, et fait mieux dans
la nouvelle rivière.

Ces chiffres ont été mesurés avec la version 0.4.0. Les résultats complets, bons et mauvais, sont
sur [une page à part](https://github.com/gotflo/vouched/blob/main/packages/vouched/doc/results.md) (en anglais). Chaque version est comparée au
paquet Dart, valeur par valeur, avant de sortir.

**Dis-lui ce qui est possible, et le 0 d'un signal perdu ne compte plus dans la moyenne.** Voici
14 minutes de vraie fréquence cardiaque, mesurée par un brassard optique. Trois fois, il n'a rien pu
lire et a envoyé 0, pendant deux minutes en tout. Une moyenne ordinaire donne 54,9 bpm. Avec
`min: 20, max: 250`, `vouched` donne 63,8, et une ceinture portée en même temps donne 64,8 sur les
mêmes secondes. Sans réglage, `vouched` garde les zéros et demande ce qu'ils veulent dire.

![Une vraie fréquence cardiaque sur 14 minutes. Trois passages à 0 sont nommés hors limites sur la courbe, le plus long dure 1,5 minute. La moyenne est de 64 bpm, la brute de 55.](https://raw.githubusercontent.com/gotflo/vouched/main/packages/vouched_chart/doc/images/heart_rate_fr.png)

L'image est dessinée par [vouched_chart](https://pub.dev/packages/vouched_chart), pour Flutter. Le
[code](https://github.com/gotflo/vouched/blob/main/packages/vouched_js/example/heart_rate.mjs) et
l'[enregistrement](https://github.com/gotflo/vouched/blob/main/packages/vouched/example/heart_rate.csv) sont dans le dépôt.

## Bon à savoir

- Il marque et explique. Il ne lisse pas le signal et ne remplit pas les trous.
- Il lui faut 30 mesures pour apprendre d'un fichier, et 60 avant de juger en direct.
- Un capteur seul ne permet pas de voir une dérive lente ni une erreur constante.
- Un événement rare, vu sur une seule mesure, ressemble à une panne. Si ton capteur sert justement
  à voir ces événements (un choc, la pluie, une porte qui s'ouvre), utilise
  `leaveOut: 'nothing'`.
- Il n'a pas encore été essayé dans Firefox ni dans Safari.
- Il n'est pas fait pour des décisions médicales ou de sécurité.
- Il pèse moins de 70 Ko compressé. Sur mon ordinateur, il contrôle plus de 50 000 mesures par
  seconde après coup, et plus de 25 000 en direct.

Il juge mal les mesures de ton capteur ? [Dis-le-moi](https://github.com/gotflo/vouched/issues), avec quelques
lignes du fichier si tu peux.

## Licence

BSD 3-Clause. Le code compilé contient une partie des bibliothèques de Dart, sous le même
genre de licence : voir `LICENSE-dart`.
