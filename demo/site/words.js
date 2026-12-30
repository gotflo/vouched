// Every word of the page, close to those of vouched_chart.
const nb = '\u00a0';

const MONTHS = {
  en: ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'],
  fr: ['janv.', 'févr.', 'mars', 'avril', 'mai', 'juin', 'juill.', 'août', 'sept.', 'oct.', 'nov.', 'déc.'],
};

const two = (n) => String(n).padStart(2, '0');

export const en = {
  lang: 'en',
  other: 'Français',
  locale: 'en-US',
  text: {
    skip: 'Skip to the chart',
    title: 'Can you trust this sensor?',
    lead: 'vouched marks the readings that look wrong, tells you why, and asks you when it is not sure.',
    private: 'Your file is read here, in your browser. It is not sent anywhere.',
    heart: 'Heart rate',
    heartNote: 'real, 14 minutes',
    armband: 'Heart rate from an armband',
    greenhouse: 'Greenhouse',
    greenhouseNote: 'simulated, 3 days',
    open: 'Open a file',
    paste: 'Paste readings',
    pasted: 'Pasted readings',
    hint: 'CSV or text, with the time of each reading if you have it.',
    hintDrop: 'You can also drop the file on this page.',
    pasteLabel: 'One reading per line, with its time if you have it',
    check: 'Check these readings',
    drop: 'Drop the file to check it',
    column: 'Column',
    known: 'What you know about this sensor',
    knownNote: 'All of this is optional, but it helps.',
    min: 'Lowest possible value',
    max: 'Highest possible value',
    codes: 'Codes that mean "nothing"',
    codesHint: 'Such as -999, or 0 for a lost signal',
    unit: 'Unit',
    leave: 'Leave out of the mean',
    sure: 'What is surely wrong',
    marked: 'Everything that is marked',
    nothing: 'Only known codes and impossible values',
    code: 'The same in your code',
    copy: 'Copy',
    copied: 'Copied',
    download: 'Download the checked file',
    downloadNote: 'A CSV file with each reading, its flag (1 good, 2 not checked, 3 doubtful, 4 wrong, 9 missing) and the reason. The values left out are empty.',
    report: 'Full report',
    how: 'How the file was read',
    previous: 'Previous',
    next: 'Next',
    zoom: 'Zoom in',
    all: 'Show all',
    limits: 'vouched marks and explains, but it cannot see a slow drift or a steady error. It is not made for medical or safety decisions.',
    source: 'Source code',
    noscript: 'This page needs JavaScript to check your file.',
    undo: 'Undo',
    reset: 'Start over',
  },
  faults: {
    gap: 'Gap', spike: 'Spike', stuck: 'Stuck value', placeholder: 'Error code',
    maybePlaceholder: 'Maybe a code', missing: 'No value', notFinite: 'Infinite value',
    outOfRange: 'Out of range', timeBackwards: 'Time goes back', timeRepeated: 'Time repeated',
  },
  counted: (name, n) => `${name}: ${n}`,
  mean: 'Mean, checked',
  doubtfulMean: 'Mean, doubtful values included',
  uncheckedMean: 'Mean, not checked',
  tooLittle: 'Too little measured',
  raw: (v) => `raw: ${v}`,
  readings: (n) => (n === '1' ? '1 reading' : `${n} readings`),
  over: (span) => `over ${span}`,
  timeless: 'without times: counted as one per second',
  lasting: (value, span) => `${value} for ${span}`,
  measured: (share) => `${share} of the time covered`,
  percent: (n) => `${n}%`,
  days: 'days',
  invitation: ['Tap a fault to see why', 'Or go through them one by one.'],
  allGood: ['No fault found', 'Every reading passed the checks.'],
  unjudged: ['Too few readings to judge', 'It takes 30 to learn what is normal.'],
  place: (i, n) => `Fault ${i} of ${n}`,
  sight: (v) => `On this signal, vouched would see a spike of ${v} or more 9 times out of 10.`,
  elapsedDay: (n) => `${n} d`,
  explain(f, value, r, span) {
    const n = f.count;
    const out = f.out
      ? n > 1 ? ` These ${n} readings are left out of the mean.` : ' This reading is left out of the mean.'
      : n > 1 ? ` These ${n} readings still count in the mean.` : ' This reading still counts in the mean.';
    switch (f.why) {
      case 'gap': return `No usable value for ${span(f.to - f.from)}${r.cadence ? `, when readings usually come ${span(r.cadence)} apart` : ''}. Nothing is made up to fill it.`;
      case 'spike': return `${value}, far from its neighbors, then the signal comes back.${out}`;
      case 'stuck': return `The value stays at ${value}.${r.stuckAfter ? ` This signal rarely holds one value for more than ${r.stuckAfter} readings in a row.` : ''}${out}`;
      case 'placeholder': return `${value} is a code that means "nothing".${out}`;
      case 'maybePlaceholder': return `${value} may be a code that means "nothing", or a real value.${out}`;
      case 'missing': return n > 1 ? `The sensor sent ${n} readings with no value.` : 'The sensor sent 1 reading with no value.';
      case 'notFinite': return `The sensor sent an infinite value.${out}`;
      case 'outOfRange': return `${value} is outside of what you said is possible.${out}`;
      case 'timeBackwards': return `Dated earlier than the reading before it.${out}`;
      case 'timeRepeated': return `Same time as the reading before it.${out}`;
      default: return '';
    }
  },
  questions: {
    zero: ({ times }) => ({
      ask: `0 appears ${times}, far from every other value. Did the sensor lose its signal?`,
      yes: 'Yes, no signal', no: 'No, a real value',
    }),
    code: ({ times, code }) => ({
      ask: `${code} appears ${times}, far from every other value. Is it a code for "nothing"?`,
      yes: 'Yes, a code', no: 'No, a real value',
    }),
    many_spikes: () => ({
      ask: 'Too many values are marked as spikes for this to be chance. Is the sensor often wrong?',
      yes: 'Yes, leave them out', no: 'No, that is normal here',
    }),
    events: () => ({
      ask: 'The value often jumps far from the others and comes right back. Is the sensor often wrong, or is this real, like a door that opens?',
      yes: 'It is often wrong', no: 'It is real',
    }),
    // The others are only said: nothing on this page settles them.
    said: (q) => ({ ask: SAID_EN[q.about] ?? q.text, no: 'Understood' }),
  },
  times: (n) => (n === '1' ? 'once' : `${n} times`),
  // One 999, but several 999s.
  codes: (code, n) => (n > 1 ? `the ${code}s` : `the ${code}`),
  settled: (codes, after, before) => `Without ${codes}, the mean is ${after} instead of ${before}.`,
  strap: (v) => `A chest strap worn at the same time reads ${v} over the same seconds.`,
  marks: (after, before) => `With everything marked left out, the mean is ${after} instead of ${before}.`,
  others: (codes, after, before) => `Without ${codes} and the other obvious errors, the mean is ${after} instead of ${before}.`,
  kept: (codes, after) => `With ${codes} and the spikes counted again, the mean is ${after}.`,
  reading: 'Reading the file',
  checking: (n) => `Checking ${n === '1' ? '1 reading' : `${n} readings`}`,
  failed: 'This file could not be read',
  excel: 'This looks like an Excel or compressed file. Save your readings as CSV, then open them here.',
  notText: 'This is not a text file. Export your readings as CSV first.',
  tooBig: 'This file is larger than 100 MB. Split it into smaller files, or use the vouched command on your computer.',
  crossed: 'The lowest value must be smaller than the highest.',
  notNumber: (t) => `"${t}" is not a number.`,
  broken: 'Something went wrong on this page. The file may be too large for this browser.',
  choices: {
    '--day-first': 'Day first', '--month-first': 'Month first', '--year-first': 'Year first',
    '--clock hh:mm': 'Hours and minutes', '--clock mm:ss': 'Minutes and seconds',
    '--decimal ,': 'Comma', '--decimal .': 'Point',
    '--unit us': 'Microseconds', '--unit ms': 'Milliseconds', '--unit s': 'Seconds', '--unit min': 'Minutes', '--unit h': 'Hours',
    '--time none': 'Read without the time',
  },
  errors: {},
  asks: {
    dates: (d) => `How should the date ${d} be read?`,
    clock: (d) => `Is ${d} hours and minutes, or minutes and seconds?`,
    decimal: 'Which decimal separator does this file use?',
    epoch: (x) => `Is ${x} a date, or a count since the device was switched on?`,
    unit: 'What is the unit of the time column?',
    only: (c) => `Several sensors are mixed in this file (column "${c}"). Which one do you want to check?`,
    time: 'The time could not be read.',
  },
  samplesJs: 'samples holds pairs [time, value], with null for a missing value',
  samplesDart: 'samples holds pairs (DateTime, double?), with null for a missing value',
  aDate: 'A date',
  aCount: { ms: 'A count, in milliseconds', us: 'A count, in microseconds' },
  unread: (title, example) => `"${title}" looks like the time, but "${example}" cannot be read.`,
  another: 'Another name',
  use: 'Read it',
  month: (d) => `${MONTHS.en[d.getUTCMonth()]} ${d.getUTCFullYear()}`,
  day: (d) => `${MONTHS.en[d.getUTCMonth()]} ${d.getUTCDate()}`,
  date: (d) => `${MONTHS.en[d.getUTCMonth()]} ${d.getUTCDate()}, ${d.getUTCFullYear()}`,
  clock: (d) => `${d.getUTCHours()}:${two(d.getUTCMinutes())}`,
  describe: (title, faults) => `${title}. ${faults}.`,
};

export const fr = {
  lang: 'fr',
  other: 'English',
  locale: 'fr-CA',
  text: {
    skip: 'Aller au graphique',
    title: `Peut-on se fier à ce capteur${nb}?`,
    lead: 'vouched marque les mesures qui semblent fausses, te dit pourquoi, et te pose la question quand il n\'est pas sûr.',
    private: "Ton fichier est lu ici, dans ton navigateur. Il n'est envoyé nulle part.",
    heart: 'Fréquence cardiaque',
    heartNote: 'réelle, 14 minutes',
    armband: 'Fréquence cardiaque mesurée par un brassard',
    greenhouse: 'Serre',
    greenhouseNote: 'simulée, 3 jours',
    open: 'Ouvrir un fichier',
    paste: 'Coller des mesures',
    pasted: 'Mesures collées',
    hint: "CSV ou texte, avec l'heure de chaque mesure si tu l'as.",
    hintDrop: 'Tu peux aussi déposer le fichier sur cette page.',
    pasteLabel: "Une mesure par ligne, avec son heure si tu l'as",
    check: 'Vérifier ces mesures',
    drop: 'Dépose le fichier pour le vérifier',
    column: 'Colonne',
    known: 'Ce que tu sais de ce capteur',
    knownNote: "Rien n'est obligatoire, mais ça aide.",
    min: 'Plus petite valeur possible',
    max: 'Plus grande valeur possible',
    codes: `Codes qui veulent dire «${nb}rien${nb}»`,
    codesHint: 'Par exemple -999, ou 0 pour un signal perdu',
    unit: 'Unité',
    leave: 'Écarter de la moyenne',
    sure: 'Ce qui est sûrement faux',
    marked: 'Tout ce qui est marqué',
    nothing: 'Seulement les codes connus et les valeurs impossibles',
    code: 'La même chose dans ton code',
    copy: 'Copier',
    copied: 'Copié',
    download: 'Télécharger le fichier vérifié',
    downloadNote: 'Un CSV avec chaque mesure, sa note (1 bonne, 2 non vérifiée, 3 douteuse, 4 fausse, 9 absente) et la raison en anglais. Les valeurs écartées y sont vides.',
    report: 'Rapport complet (en anglais)',
    how: 'Comment le fichier a été lu (en anglais)',
    previous: 'Précédent',
    next: 'Suivant',
    zoom: 'Voir de près',
    all: 'Tout voir',
    limits: "vouched marque et explique, mais il ne voit ni une dérive lente ni une erreur constante. Il n'est pas fait pour des décisions médicales ou de sécurité.",
    source: 'Code source',
    noscript: 'Cette page a besoin de JavaScript pour vérifier ton fichier.',
    undo: 'Annuler',
    reset: 'Recommencer',
  },
  faults: {
    gap: 'Trou', spike: 'Saut', stuck: 'Valeur figée', placeholder: 'Code de panne',
    maybePlaceholder: 'Code possible', missing: 'Valeur absente', notFinite: 'Valeur infinie',
    outOfRange: 'Hors limites', timeBackwards: 'Heure qui recule', timeRepeated: 'Heure répétée',
  },
  counted: (name, n) => `${name}${nb}: ${n}`,
  mean: 'Moyenne vérifiée',
  doubtfulMean: 'Moyenne, valeurs douteuses comprises',
  uncheckedMean: 'Moyenne non vérifiée',
  tooLittle: 'Trop peu de temps mesuré',
  raw: (v) => `brute${nb}: ${v}`,
  readings: (n) => (n === '1' ? '1 mesure' : `${n} mesures`),
  over: (span) => `sur ${span}`,
  timeless: `sans heure${nb}: on compte une mesure par seconde`,
  lasting: (value, span) => `${value} pendant ${span}`,
  measured: (share) => `${share} du temps couvert`,
  percent: (n) => `${n}${nb}%`,
  days: 'jours',
  invitation: ['Touche un défaut pour savoir pourquoi', "Ou passe de l'un à l'autre."],
  allGood: ['Aucun défaut trouvé', 'Chaque mesure a passé les contrôles.'],
  unjudged: ['Trop peu de mesures pour juger', 'Il en faut 30 pour apprendre ce qui est normal.'],
  place: (i, n) => `Défaut ${i} sur ${n}`,
  sight: (v) => `Sur ce signal, vouched verrait 9 fois sur 10 un saut de ${v} ou plus.`,
  elapsedDay: (n) => `${n}${nb}j`,
  explain(f, value, r, span) {
    const n = f.count;
    const out = f.out
      ? n > 1 ? ` Ces ${n} mesures sont écartées de la moyenne.` : ' Cette mesure est écartée de la moyenne.'
      : n > 1 ? ` Ces ${n} mesures comptent encore dans la moyenne.` : ' Cette mesure compte encore dans la moyenne.';
    switch (f.why) {
      case 'gap': return `Aucune valeur utilisable pendant ${span(f.to - f.from)}${r.cadence ? `, alors que les mesures arrivent d'habitude à ${span(r.cadence)} d'intervalle` : ''}. Rien n'est inventé pour combler le trou.`;
      case 'spike': return `${value}, loin de ses voisines, puis le signal revient.${out}`;
      case 'stuck': return `La valeur reste à ${value}.${r.stuckAfter ? ` Ce signal garde rarement la même valeur plus de ${r.stuckAfter} mesures de suite.` : ''}${out}`;
      case 'placeholder': return `${value} est un code qui veut dire «${nb}rien${nb}».${out}`;
      case 'maybePlaceholder': return `${value} est peut-être un code qui veut dire «${nb}rien${nb}», ou une vraie valeur.${out}`;
      case 'missing': return n > 1 ? `Le capteur a envoyé ${n} mesures sans valeur.` : 'Le capteur a envoyé 1 mesure sans valeur.';
      case 'notFinite': return `Le capteur a envoyé une valeur infinie.${out}`;
      case 'outOfRange': return `${value} sort de ce que tu as déclaré possible.${out}`;
      case 'timeBackwards': return `Datée avant la mesure qui la précède.${out}`;
      case 'timeRepeated': return `Même heure que la mesure qui la précède.${out}`;
      default: return '';
    }
  },
  questions: {
    zero: ({ times }) => ({
      ask: `0 apparaît ${times}, loin de toutes les autres valeurs. Le capteur avait-il perdu le signal${nb}?`,
      yes: 'Oui, pas de signal', no: 'Non, vraie valeur',
    }),
    code: ({ times, code }) => ({
      ask: `${code} apparaît ${times}, loin de toutes les autres valeurs. Est-ce un code pour dire «${nb}rien${nb}»${nb}?`,
      yes: 'Oui, un code', no: 'Non, vraie valeur',
    }),
    many_spikes: () => ({
      ask: `Trop de valeurs sont marquées comme des sauts pour que ce soit un hasard. Le capteur se trompe-t-il souvent${nb}?`,
      yes: 'Oui, les écarter', no: "Non, c'est normal ici",
    }),
    events: () => ({
      ask: `La valeur part souvent très loin et revient aussitôt. Le capteur se trompe-t-il souvent, ou est-ce réel, comme une porte qui s'ouvre${nb}?`,
      yes: 'Il se trompe souvent', no: "C'est réel",
    }),
    said: (q) => ({ ask: SAID_FR[q.about] ?? q.text, no: 'Compris' }),
  },
  times: (n) => (n === '1' ? 'une fois' : `${n} fois`),
  codes: (code, n) => (n > 1 ? `les ${code}` : `le ${code}`),
  settled: (codes, after, before) => `Sans ${codes}, la moyenne est de ${after} au lieu de ${before}.`,
  strap: (v) => `Une ceinture pectorale portée en même temps donne ${v} sur les mêmes secondes.`,
  marks: (after, before) => `Sans ce qui est marqué, la moyenne est de ${after} au lieu de ${before}.`,
  others: (codes, after, before) => `Sans ${codes} ni les autres erreurs évidentes, la moyenne est de ${after} au lieu de ${before}.`,
  kept: (codes, after) => `Avec ${codes} et les sauts comptés de nouveau, la moyenne est de ${after}.`,
  reading: 'Lecture du fichier',
  checking: (n) => `Vérification de ${n === '1' ? '1 mesure' : `${n} mesures`}`,
  failed: "Ce fichier n'a pas pu être lu",
  excel: 'On dirait un fichier Excel ou compressé. Enregistre tes mesures en CSV, puis ouvre-les ici.',
  notText: 'Ce n\'est pas un fichier texte. Exporte d\'abord tes mesures en CSV.',
  tooBig: 'Ce fichier dépasse 100 Mo. Découpe-le en plus petits fichiers, ou utilise la commande vouched sur ton ordinateur.',
  crossed: 'La plus petite valeur doit être inférieure à la plus grande.',
  notNumber: (t) => `«${nb}${t}${nb}» n'est pas un nombre.`,
  broken: 'Un problème est survenu sur cette page. Le fichier est peut-être trop gros pour ce navigateur.',
  choices: {
    '--day-first': "Le jour d'abord", '--month-first': "Le mois d'abord", '--year-first': "L'année d'abord",
    '--clock hh:mm': 'Heures et minutes', '--clock mm:ss': 'Minutes et secondes',
    '--decimal ,': 'Une virgule', '--decimal .': 'Un point',
    '--unit us': 'Microsecondes', '--unit ms': 'Millisecondes', '--unit s': 'Secondes', '--unit min': 'Minutes', '--unit h': 'Heures',
    '--time none': "Lire sans l'heure",
  },
  errors: {
    'The file is empty.': 'Le fichier est vide.',
    'There is only one line.': "Il n'y a qu'une ligne.",
    'No line holds data.': 'Aucune ligne ne contient de mesure.',
    'No column holds numbers.': 'Aucune colonne ne contient de nombres.',
    'The commas of this file cannot be told apart. Export it again with semicolons between the columns, or points for the decimals.': 'Les virgules de ce fichier se confondent. Exporte-le de nouveau avec des points-virgules entre les colonnes, ou des points pour les décimales.',
  },
  asks: {
    dates: (d) => `Comment lire la date ${d}${nb}?`,
    clock: (d) => `${d}, est-ce des heures et des minutes, ou des minutes et des secondes${nb}?`,
    decimal: `Dans ce fichier, quel signe précède les décimales${nb}?`,
    epoch: (x) => `${x}, est-ce une date, ou un compteur parti à l'allumage de l'appareil${nb}?`,
    unit: `En quelle unité est la colonne du temps${nb}?`,
    only: (c) => `Plusieurs capteurs sont mélangés dans ce fichier (colonne «${nb}${c}${nb}»). Lequel veux-tu vérifier${nb}?`,
    time: "L'heure n'a pas pu être lue.",
  },
  samplesJs: 'samples contient des paires [heure, valeur], null si la valeur manque',
  samplesDart: 'samples contient des paires (DateTime, double?), null si la valeur manque',
  aDate: 'Une date',
  aCount: { ms: 'Un compteur, en millisecondes', us: 'Un compteur, en microsecondes' },
  unread: (title, example) => `«${nb}${title}${nb}» ressemble à l'heure, mais «${nb}${example}${nb}» est illisible.`,
  another: 'Un autre nom',
  use: 'Lire',
  month: (d) => `${MONTHS.fr[d.getUTCMonth()]} ${d.getUTCFullYear()}`,
  day: (d) => `${d.getUTCDate() === 1 ? '1er' : d.getUTCDate()} ${MONTHS.fr[d.getUTCMonth()]}`,
  date: (d) => `${d.getUTCDate() === 1 ? '1er' : d.getUTCDate()} ${MONTHS.fr[d.getUTCMonth()]} ${d.getUTCFullYear()}`,
  clock: (d) => `${d.getUTCHours()}${nb}h${d.getUTCMinutes() ? `${nb}${two(d.getUTCMinutes())}` : ''}`,
  describe: (title, faults) => `${title}. ${faults}.`,
};

const SAID_EN = {
  steady: 'The value has stayed exactly the same several times, for long. vouched takes it for a calm signal. If your sensor is never that steady, it is freezing.',
  rests: 'The signal often stays at the same level and jumps away from it. vouched takes this for the normal signal and does not look for spikes. If these are faults, give the possible values below.',
  peaks: 'Many values form sharp peaks. vouched takes them for the normal signal and does not look for spikes.',
  short_events: 'Short peaks of the same size keep coming back, like a pump that starts. vouched takes them for the normal signal and keeps them.',
  two_sensors: 'The values go back and forth between two levels. Are two sensors mixed in this series?',
  direction: 'The values stay between 0 and 360 and jump from one end to the other. Is this a direction in degrees? If so, 359 and 1 are neighbors, but the search for spikes and the mean do not take that into account.',
  clock: 'Some readings are dated very far from the others. Was the clock of the device right?',
  order: 'Time goes back several times. Are the readings in the order they were taken? If not, sort them by date and time first.',
};

const SAID_FR = {
  constant: `La valeur est toujours la même. Le capteur est-il figé, ou le signal est-il vraiment si stable${nb}?`,
  steady: "La valeur est restée plusieurs fois exactement la même, longtemps. vouched y voit un signal calme. Si ton capteur n'est jamais aussi stable, c'est qu'il se fige.",
  rests: "Le signal reste souvent au même niveau et s'en écarte d'un coup. vouched y voit le signal normal et ne cherche pas de sauts. Si ce sont des défauts, indique plus bas les valeurs possibles.",
  peaks: 'Beaucoup de valeurs forment des pics brusques. vouched y voit le signal normal et ne cherche pas de sauts.',
  short_events: 'Des pics courts de même taille reviennent sans cesse, comme quand une pompe démarre. vouched y voit le signal normal et les garde.',
  two_sensors: `Les valeurs vont et viennent entre deux niveaux. Deux capteurs sont-ils mélangés dans cette série${nb}?`,
  direction: `Les valeurs restent entre 0 et 360 et sautent d'un bout à l'autre. Est-ce une direction en degrés${nb}? Si oui, 359 et 1 sont voisins, mais la recherche des sauts et la moyenne n'en tiennent pas compte.`,
  summer_time: `L'horloge saute d'une heure, une seule fois. Est-ce le changement d'heure${nb}? Des dates en UTC évitent ce problème.`,
  clock: `Des mesures sont datées très loin des autres. L'horloge de l'appareil était-elle à l'heure${nb}?`,
  order: `L'heure recule plusieurs fois. Les mesures sont-elles dans l'ordre où elles ont été prises${nb}? Sinon, trie-les d'abord par date et heure.`,
};
