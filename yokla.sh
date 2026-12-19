#!/usr/bin/env bash
# Siteleri yoklar; dusenler icin "kesinti" etiketli konu acar, duzelenlerin konusunu kapatir.
# Ortam: GH_TOKEN, GITHUB_REPOSITORY, DENEME (true ise sahte bir kesinti konusu acar).
set -uo pipefail

SAHIP="@yasinyildirimturkey"
SERT_ESIK_GUN=14
ETIKET="kesinti"

gh label create "$ETIKET" --color B60205 --description "Site yaniti yok" >/dev/null 2>&1 || true

yokla() { # $1 adres -> http kodu (000 = baglanti/TLS hatasi)
  curl -s -o /dev/null -L --max-time 30 -w "%{http_code}" "$1" 2>/dev/null || true
}

uygun() { # $1 kod, $2 kural
  local k="$1"
  [ "$2" = "200" ] && { [ "$k" = "200" ]; return; }
  [ "$k" != "000" ] && [ "$k" -lt 500 ] 2>/dev/null
}

sert_gun() { # $1 host -> sertifikanin bitmesine kalan gun (bos = okunamadi)
  local bitis
  bitis=$(echo | timeout 20 openssl s_client -connect "$1:443" -servername "$1" 2>/dev/null \
          | openssl x509 -noout -enddate 2>/dev/null | cut -d= -f2)
  [ -z "$bitis" ] && return
  echo $(( ( $(date -d "$bitis" +%s) - $(date +%s) ) / 86400 ))
}

acik_konu() { # $1 baslik -> acik konu numarasi
  gh issue list --label "$ETIKET" --state open --limit 100 --json number,title \
    --jq ".[] | select(.title == \"$1\") | .number" | head -1
}

kesinti_bildir() { # $1 baslik, $2 aciklama
  local no; no=$(acik_konu "$1")
  if [ -z "$no" ]; then
    gh issue create --title "$1" --label "$ETIKET" \
      --body "$(printf '%s\n\nIlk gorulme: %s (UTC)\n\n%s' "$2" "$(date -u '+%Y-%m-%d %H:%M')" "$SAHIP")" >/dev/null
    echo "  -> konu acildi"
  fi
}

duzeldi() { # $1 baslik
  local no; no=$(acik_konu "$1")
  if [ -n "$no" ]; then
    gh issue close "$no" --comment "Duzeldi: $(date -u '+%Y-%m-%d %H:%M') (UTC). $SAHIP" >/dev/null
    echo "  -> konu kapatildi"
  fi
}

if [ "${DENEME:-false}" = "true" ]; then
  kesinti_bildir "Kesinti: DENEME" "Bu bir deneme bildirimidir; bir sonraki olagan calismada kendiliginden kapanir."
  exit 0
fi
duzeldi "Kesinti: DENEME"

hata=0
while IFS='|' read -r ad adres kural; do
  kirp() { echo "$1" | sed -E 's/^[[:space:]]+|[[:space:]]+$//g'; }
  ad=$(kirp "$ad"); adres=$(kirp "$adres"); kural=$(kirp "$kural")
  case "$ad" in ''|\#*) continue ;; esac

  kod=$(yokla "$adres")
  if ! uygun "$kod" "$kural"; then
    sleep 60
    kod=$(yokla "$adres")
  fi
  if uygun "$kod" "$kural"; then
    echo "TAMAM  $ad ($kod)"
    duzeldi "Kesinti: $ad"
  else
    echo "DUSTU  $ad ($kod)"
    hata=1
    aciklama="$adres iki yoklamada da yanit vermedi (son kod: $kod; 000 = baglanti ya da sertifika hatasi, 503 = IIS havuzu durmus olabilir)."
    kesinti_bildir "Kesinti: $ad" "$aciklama"
  fi

  host=$(echo "$adres" | sed -E 's#https?://([^/]+).*#\1#')
  gun=$(sert_gun "$host")
  if [ -n "$gun" ] && [ "$gun" -lt "$SERT_ESIK_GUN" ]; then
    echo "SERT   $host $gun gun"
    kesinti_bildir "Sertifika: $host" "$host sertifikasinin bitmesine $gun gun kaldi."
  elif [ -n "$gun" ]; then
    duzeldi "Sertifika: $host"
  fi
done < siteler.txt

exit 0
