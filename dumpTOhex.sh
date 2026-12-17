#!/usr/bin/env bash
# dumptohex.sh : memory dump -> Logisim RAM image for TARA16
#
#   ./dumptohex.sh [options] DUMP [OUT.hex]
#
# Options
#   --layout mirror|direct|half   where a 16-bit word lands in the RAM (default: mirror)
#                                   mirror : index = byte address, word stored at BOTH its
#                                            even and odd index  (byte reads work at either
#                                            parity, since MAR drives the RAM address directly)
#                                   direct : index = byte address, odd indexes left 0
#                                            (same as gen_ram.sh --layout direct)
#                                   half   : index = byte address / 2
#   --endian big|little           byte order when the dump is one byte per row (default: big,
#                                   i.e. the byte at the lower address is the high byte)
#   --width BITS                  word width (default 16; the control ROM is 29)
#   --size WORDS                  pad the image out to at least this many words
#   --stride N                    force the address step for word-per-row dumps
#   --binary                      DUMP is a raw binary file, not text
#
# Input formats, detected automatically
#   1. CSV with a header, e.g.  address,hex,decimal   - one byte per row OR one word per row
#   2. Logisim "v2.0 raw"                             - run-length  N*VALUE  understood
#   3. Logisim "v3.0 hex words addressed"
#   4. A .circ ROM contents block  "addr/data: A W"
#   5. Addressed lines             "0040: 12FF 0101"  (tokens are words, placed from 0040)
#   6. Plain whitespace-separated hex words
# '#', '//' and ';' start a comment; a leading 0x is accepted.
#
# Output: "v2.0 raw" followed by 8 zero-padded words per line - load it with
# right-click the RAM -> Load Image.
set -euo pipefail

layout=mirror; order=big; width=16; nwords=0; stride=0; binary=0
usage() { sed -n '2,30p' "$0"; exit 1; }
while [ $# -gt 0 ]; do
  case "$1" in
    --layout) layout=$2; shift 2 ;;
    --endian) order=$2;  shift 2 ;;
    --width)  width=$2;  shift 2 ;;
    --size)   nwords=$2; shift 2 ;;
    --stride) stride=$2; shift 2 ;;
    --binary) binary=1;  shift ;;
    -h|--help) usage ;;
    -*) echo "error: unknown option $1" >&2; exit 1 ;;
    *) break ;;
  esac
done
case "$layout" in mirror|direct|half) ;; *) echo "error: --layout must be mirror, direct or half" >&2; exit 1 ;; esac
case "$order"  in big|little) ;;        *) echo "error: --endian must be big or little" >&2; exit 1 ;; esac
[ $# -ge 1 ] || usage

in=$1
[ -f "$in" ] || { echo "error: $in not found" >&2; exit 1; }
out=${2:-${in%.*}.hex}
digits=$(( (width + 3) / 4 ))

# ---- a raw binary file becomes plain hex words first ------------------------
src=$in
if [ "$binary" = 1 ]; then
  nbytes=$(( (width + 7) / 8 ))
  tmp=$(mktemp); trap 'rm -f "$tmp"' EXIT
  od -An -v -tx1 -w"$nbytes" "$in" | awk -v ord="$order" '{
      s=""; if (ord=="little") for (i=NF;i>=1;i--) s=s $i; else for (i=1;i<=NF;i++) s=s $i
      if (s != "") print s }' > "$tmp"
  src=$tmp
fi

awk -v digits="$digits" -v nwords="$nwords" -v forced="$stride" -v layout="$layout" -v ord="$order" '
  function hexval(s,   i,c,v,d) {
    s = tolower(s); sub(/^0x/, "", s); v = 0
    for (i = 1; i <= length(s); i++) {
      c = substr(s, i, 1); d = index("0123456789abcdef", c) - 1
      if (d < 0) { printf "error: bad hex token \"%s\" on line %d\n", s, NR > "/dev/stderr"; bad = 1; exit 1 }
      v = v * 16 + d }
    return v }
  function norm(s) { s = tolower(s); sub(/^0x/, "", s); sub(/^0+/, "", s); return (s == "" ? "0" : s) }
  function word_at(k,   e, hi, lo) {                 # the 16-bit word holding byte address k
    e = k - k % 2; hi = B[e] + 0; lo = B[e+1] + 0
    return sprintf("%x", (ord == "big") ? hi * 256 + lo : lo * 256 + hi) }
  function put(a, v) { mem[a] = v; if (a >= top) top = a + 1 }

  BEGIN { top = 0; ptr = 0; mode = "plain" }
  { sub(/\r$/, ""); sub(/(#|\/\/|;).*/, "") }
  NR == 1 && /^v2\.0 raw/                 { mode = "raw";  next }
  NR == 1 && /^v3\.0 hex words addressed/ { mode = "addr"; next }
  /^addr\/data:/                          { mode = "raw";  next }
  NF == 0 { next }

  index($0, ",") {                                   # ---- CSV
    nf = split($0, f, ",")
    for (j = 1; j <= nf; j++) gsub(/["\047 \t]/, "", f[j])
    if (!seenhdr) {                                  # first CSV row: header or data?
      seenhdr = 1; ac = 1; hc = 2; ishdr = 0
      for (j = 1; j <= nf; j++) if (f[j] ~ /[g-zG-Z]/ && f[j] !~ /^0[xX]/) ishdr = 1
      if (ishdr) {
        for (j = 1; j <= nf; j++) {
          l = tolower(f[j])
          if (l ~ /addr/) ac = j
          else if (l ~ /hex|value|data|word|content/ && l !~ /dec/) hc = j }
        next } }
    if (f[ac] == "" || f[hc] == "") next
    n++; ca[n] = hexval(f[ac]); cv[n] = norm(f[hc]); next
  }
  {                                                  # ---- whitespace formats
    start = 1; a = ptr
    if (mode == "addr" || $1 ~ /^[0-9a-fA-F]+:$/)
      if ($1 ~ /:$/) { t = $1; sub(/:$/, "", t); a = hexval(t); start = 2 }
    for (i = start; i <= NF; i++) {
      tok = $i
      if (tok ~ /^[0-9]+\*/) {                       # run length  N*VALUE
        c = substr(tok, 1, index(tok, "*") - 1) + 0; v = norm(substr(tok, index(tok, "*") + 1))
        for (k = 0; k < c; k++) put(a++, v)
      } else put(a++, norm(tok)) }
    ptr = a
  }

  END {
    if (bad) exit 1
    if (n > 0) {
      wide = 0
      for (j = 1; j <= n; j++) if (length(cv[j]) > wide) wide = length(cv[j])
      if (wide <= 2 && digits >= 4) {                # ---- one byte per row
        mx = 0
        for (j = 1; j <= n; j++) { B[ca[j]] = hexval(cv[j]); if (ca[j] > mx) mx = ca[j] }
        if (layout == "half")        for (k = 0; k <= mx; k += 2) put(k / 2, word_at(k))
        else if (layout == "direct") for (k = 0; k <= mx; k += 2) put(k, word_at(k))
        else                         for (k = 0; k <= mx; k++)    put(k, word_at(k))
        printf "%d bytes -> %d-bit words, %s-endian, layout=%s\n", n, digits * 4, ord, layout > "/dev/stderr"
      } else {                                       # ---- one word per row
        step = 0
        for (j = 2; j <= n; j++) { d = ca[j] - ca[j-1]; if (d > 0 && (step == 0 || d < step)) step = d }
        if (step == 0) step = 1
        if (forced > 0) step = forced
        for (j = 1; j <= n; j++) {
          a = (layout == "half") ? int(ca[j] / step) : ca[j]
          put(a, cv[j])
          if (layout == "mirror" && step > 1) put(a + 1, cv[j]) }
        printf "%d words, address step %d, layout=%s\n", n, step, layout > "/dev/stderr"
      } }
    if (nwords > top) top = nwords
    print "v2.0 raw"
    line = ""
    for (i = 0; i < top; i++) {
      v = (i in mem) ? mem[i] : "0"
      if (length(v) > digits) {
        printf "error: value %s at word %d is wider than %d bits\n", v, i, digits * 4 > "/dev/stderr"; exit 1 }
      while (length(v) < digits) v = "0" v
      line = line v
      if (i % 8 == 7 || i == top - 1) { print line; line = "" } else line = line " " }
    printf "wrote %d words\n", top > "/dev/stderr"
  }' "$src" > "$out"

echo "wrote $out" >&2
