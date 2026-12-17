#!/usr/bin/env bash
# Usage: tool/check_terms.sh < urls.txt   (one address a line; writes under tmp/terms)
# One polite look at each site: its robots.txt, the page itself, and any
# wording about copying or use on that page and on a terms/copyright link
# found there. Reads nothing twice; no delay needed across different hosts,
# but one host is never asked for more than a few pages.
UA="ShackRatGuide/0.1 (+https://shackrat.com/guide; hello@shackrat.com)"
OUT=${TERMS_OUT:-tmp/terms}
mkdir -p "$OUT"
RX='copyright|all rights reserved|may not be (copied|reproduced|used|redistributed)|without (the )?(written |express )?permission|permission (of|from)|reproduc|redistribut|republish|commercial|personal use|non-?commercial|terms (of|and)|terms &|disclaimer|do not (copy|use)|prohibit|unauthori[sz]ed|licen[sc]e|public domain|free to use|may be (used|copied|freely)|scrap|data (may|is|are) (not )?(be )?(used|available)'
i=0
while read -r url; do
  [ -z "$url" ] && continue
  i=$((i+1))
  host=$(echo "$url" | sed -E 's#^https?://([^/]+).*#\1#')
  echo "=================================================================="
  echo "[$i] $url"
  rb="$OUT/robots_$host.txt"
  if [ ! -f "$rb" ]; then
    code=$(curl -sL -m 25 -A "$UA" -o "$rb" -w "%{http_code}" "https://$host/robots.txt" 2>/dev/null)
    if [ "$code" = "000" ]; then code=$(curl -sL -m 25 -A "$UA" -o "$rb" -w "%{http_code}" "http://$host/robots.txt" 2>/dev/null); fi
    echo "$code" > "$rb.code"
  fi
  echo "robots: $(cat "$rb.code")"
  if [ "$(cat "$rb.code")" = "200" ]; then grep -i -E "^(user-agent|disallow|crawl-delay|allow)" "$rb" | head -8 | sed 's/^/    /'; fi
  case "$url" in
    *.pdf) echo "page: a PDF (not fetched here)"; continue;;
  esac
  pg="$OUT/page_$i.html"
  info=$(curl -sL -m 30 -A "$UA" -o "$pg" -w "%{http_code} %{content_type} %{size_download} %{url_effective}" "$url" 2>/dev/null)
  echo "page: $info"
  [ -s "$pg" ] || continue
  text=$(sed -e 's/<script[^>]*>.*<\/script>//g' -e 's/<[^>]*>/ /g' "$pg" | tr -s ' \t\r\n' ' ')
  echo "$text" | grep -o -i -E ".{0,110}($RX).{0,150}" | head -6 | sed 's/^/    > /'
  # a terms / copyright / disclaimer link on the page: one more page, at most
  link=$(grep -o -i -E 'href="[^"]*(terms|copyright|disclaimer|legal|privacy|policy)[^"]*"' "$pg" | head -1 | sed -E 's/href="//; s/"$//')
  if [ -n "$link" ]; then
    case "$link" in
      http*) full="$link";;
      /*) full="$(echo "$info" | awk '{print $4}' | sed -E 's#^(https?://[^/]+).*#\1#')$link";;
      *) full="$(echo "$info" | awk '{print $4}' | sed -E 's#/[^/]*$#/#')$link";;
    esac
    echo "terms-ish link: $full"
    tp="$OUT/terms_$i.html"
    curl -sL -m 30 -A "$UA" -o "$tp" "$full" 2>/dev/null
    sed -e 's/<[^>]*>/ /g' "$tp" | tr -s ' \t\r\n' ' ' | grep -o -i -E ".{0,110}($RX).{0,200}" | head -5 | sed 's/^/    T> /'
  fi
done
