#!/bin/sh
# Donne à l'image un fichier où se cachent un saut et un code de panne, sans réseau
# ni droit d'écrire, puis vérifie qu'elle les trouve.
set -eu
image=$1
dossier=$(mktemp -d)
awk 'BEGIN {
  print "time,temperature"
  for (i = 0; i < 120; i++) {
    v = 21 + (i * 7 % 5) / 10
    if (i == 40) v = 48
    if (i == 90) v = -999
    printf "2026-03-01 %02d:%02d:00,%.1f\n", 8 + int(i / 60), i % 60, v
  }
}' > "$dossier/serre.csv"
# L'image ne tourne pas en administrateur : elle doit pouvoir lire le dossier.
chmod 755 "$dossier"

docker image inspect --format '{{.Os}}/{{.Architecture}}, {{.Size}} octets' "$image"
docker run --rm --network none --read-only -v "$dossier:/data:ro" "$image" serre.csv | tee "$dossier/rapport.txt"
# Écrire les drapeaux demande un dossier ouvert et le compte de qui lance l'image.
docker run --rm --network none --user "$(id -u)" -v "$dossier:/data" "$image" serre.csv --flags drapeaux.csv > /dev/null
test "$(wc -l < "$dossier/drapeaux.csv")" -ge 120
grep -q 'spike: 1, left out$' "$dossier/rapport.txt"
grep -q 'placeholder code: 1$' "$dossier/rapport.txt"
