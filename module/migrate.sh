#!/bin/sh

N="
";

# print arguments as given on every shell: dash and mksh echo would expand backslash escapes in values
echo() { printf '%s\n' "$*"; }

case "$1" in
  -h|--help|help) echo "sh migrate.sh [-f] [-o] [-p|-j] [in-file] [out-file]"; exit 0;;
  -i|--install|install) INSTALL=1; shift;;
  *) echo "custom.pif.prop/.json migration script \
    $N  by osm0sis @ xda-developers $N";;
esac;

item() { echo "- $@"; }
die() { [ "$INSTALL" ] || echo "! $@"; exit 1; }

until [ -z "$1" -o -f "$1" ]; do
  case "$1" in
    -f|--force|force) FORCE=1; shift;;
    -o|--override|override) OVERRIDE=1; shift;;
    -j|--json|json) FORMAT=json; FORCE=1; shift;;
    -p|--prop|prop) FORMAT=prop; FORCE=1; shift;;
    -a|--advanced|advanced) shift;; # ignore former non-breaking features
    *) die "Invalid argument/file not found: $1";;
  esac;
done;

grep_get_prop() {
  grep -m1 "$1=" "$2" | cut -d= -f2 | cut -d\# -f1 | sed 's/[[:space:]]*$//';
}
grep_check_prop() {
  grep -q "$1" "$2" && [ "$(grep_get_prop "$1" "$2")" ];
}
# first word of the text after the key's colon, read as data the way the shell read it for eval set --
# (double quotes decoded, # starts a comment after a blank); an unterminated quote gives nothing
json_first_word() {
  cat "$2" | tr -d '\r\n' | grep -m1 -o "$1"'".*' | cut -d: -f2- | sed 's|//|#|g' | LC_ALL=C awk '
    {
      s = $0; n = length(s); dq = 0; w = 0; prev = " "; word = "";
      for (i = 1; i <= n; i++) {
        c = substr(s, i, 1);
        if (dq) {
          if (c == "\\") { i++; c = substr(s, i, 1); if (c !~ /[$`"\\]/) { if (w == 1) word = word "\\"; } }
          else if (c == "\"") { dq = 0; prev = c; continue; }
          if (w == 1) word = word c;
          prev = c; continue;
        }
        if (c == " " || c == "\t") { if (w == 1) w = 2; prev = c; continue; }
        if (c == "#" && (prev == " " || prev == "\t")) break;
        if (c == "\"") dq = 1;
        else if (w < 2) word = word c;
        if (w == 0) w = 1;
        prev = c;
      }
      if (!dq) printf "%s", word;
    }';
}
grep_get_json() {
  printf '%s\n' "$(json_first_word "$1" "$2")" | sed -e 's|"|\\\\\\"|g' -e 's|[,}]*$||';
}
# json_assign <name> <grep_get_json output> <file>: the double-quote decoding the old eval did, without eval
json_assign() {
  case "$(printf '%s\n' "$2" | sed 's/\\\\//g')" in
    *\\) echo "! Refusing to migrate $3: value read for $1 ends in an unpaired backslash; file left unchanged"; exit 1;;
  esac;
  local value="$(printf '%s\n' "$2" | sed 's/\\\([$`"\\]\)/\1/g')";
  eval $1=\$value;
}
grep_check_json() {
  grep -q "$1" "$2" && [ "$(grep_get_json "$1" "$2")" ];
}
grep_get_config() {
  local target="$FILE";
  [ -n "$2" ] && target="$2";
  case $target in
    *.json) grep_get_json "$1" "$target";;
    *.prop) grep_get_prop "$1" "$target";;
  esac;
}
grep_check_config() {
  local target="$FILE";
  [ -n "$2" ] && target="$2";
  case $target in
    *.json) grep_check_json "$1" "$target";;
    *.prop) grep_check_prop "$1" "$target";;
  esac;
}

if [ -f "$1" ]; then
  FILE="$1";
  DIR="$1";
else
  case "$0" in
    *.sh) DIR="$0";;
    *) DIR="$(lsof -p $$ 2>/dev/null | grep -o '/.*migrate.sh$')";;
  esac;
fi;
DIR=$(dirname "$(readlink -f "$DIR")");

if [ -z "$FILE" ]; then
  for EXT in json prop; do
    [ -f "$DIR/custom.pif.$EXT" ] && FILE="$DIR/custom.pif.$EXT";
  done;
fi;
[ -f "$FILE" ] || die "No config file found";

if [ -z "$FORMAT" ]; then
  case "$FILE" in
    *.json) FORMAT=json;;
    *.prop) FORMAT=prop;;
  esac;
fi;

OUT="$2";
[ -z "$OUT" ] && OUT="$DIR/custom.pif.$FORMAT";

# refuse json with $ or ` anywhere, or shell syntax outside strings (the refusal rules from when
# grep_get_json ran eval on file content; it reads values as data since)
json_unsafe() {
  awk '
    function bad(what) { gsub(/[^A-Za-z0-9_.*]/, "?", key); print what " near field " (key == "" ? "?" : key) " (line " NR ")"; found = 1; exit; }
    {
      line = $0; n = length(line);
      for (i = 1; i <= n; i++) {
        c = substr(line, i, 1);
        if (c == "$" || c == "`") bad("shell expansion character");
        if (instr) {
          if (esc) {
            esc = 0;
            if (c == "\\") bs++;
            else if (c == "\"" && bs % 2) bad("backslash before an escaped quote");
            else bs = 0;
          }
          else if (c == "\\") esc = 1;
          else if (c == "\"") { instr = 0; last = tok; }
          else { tok = tok c; bs = 0; }
        } else if (c == "\"") { instr = 1; tok = ""; bs = 0; }
        else if (c == "/" && substr(line, i + 1, 1) == "/") {
          # with newlines removed, // only starts a shell comment after a blank
          if (prev == " " || prev == "\t" || prev == "") { if (index(substr(line, i + 2), "\"") == 0) break; }
          i++; c = "/";
        }
        else if (c == ":") key = last;
        else if (c !~ /[][{},0-9A-Za-z.+ \t\r-]/) bad("shell syntax outside strings");
        if (c != "\r") prev = c;
      }
    }
  ' "$1";
}
# the text grep_get_json reads for a key (its own pipeline), refused by the rules from when it was
# eval'd: unquoted text must stay inert, and the first word must not hold a backslash before a quote
# or a \0 that an escape-expanding echo turns into an octal character
json_eval_unsafe() {
  cat "$2" | tr -d '\r\n' | grep -m1 -o "$1"'".*' | cut -d: -f2- | sed 's|//|#|g' | awk -v key="$1" '
    {
      s = $0; n = length(s); dq = 0; w = 0; done = 0; prev = " ";
      for (i = 1; i <= n; i++) {
        c = substr(s, i, 1);
        if (dq) {
          if (c == "\\") { i++; c = substr(s, i, 1); if (c !~ /[$`"\\]/) { if (w == 1) word = word "\\"; } }
          else if (c == "\"") { dq = 0; prev = c; continue; }
          if (w == 1) word = word c;
          prev = c; continue;
        }
        if (c == " " || c == "\t") { if (w == 1) w = 2; prev = c; continue; }
        if (c == "#" && (prev == " " || prev == "\t")) break;
        if (c == "\"") dq = 1;
        else if (c !~ /[][A-Za-z0-9_.,:{}+\/=#%@^-]/) { print "shell syntax in the text read for " key; exit; }
        else if (w < 2) { w = 1; word = word c; }
        if (w == 0) w = 1;
        prev = c;
      }
      if (index(word, "\\\"")) print "backslash before a quote in the value read for " key;
      else if (index(word, "\\0")) print "echo octal escape in the value read for " key;
      else if (echo_escape_unsafe(word)) print "echo escape that makes a shell character in the value read for " key;
    }
    # mksh echo turns \xHH, \uHHHH and \UHHHHHHHH into characters: refuse those that make $ ` " or \
    function digit(ch, set) { return ch == "" ? -1 : index(set, tolower(ch)) - 1; }
    function echo_escape_unsafe(t,    j, e, k, m, max, v, d) {
      for (j = 1; j <= length(t); j++) {
        if (substr(t, j, 1) != "\\") continue;
        e = substr(t, j + 1, 1);
        if (e == "x" || e == "u" || e == "U") {
          max = e == "x" ? 2 : e == "u" ? 4 : 8; v = 0; m = 0; k = j + 2;
          while (m < max && (d = digit(substr(t, k, 1), "0123456789abcdef")) >= 0) { v = v * 16 + d; k++; m++; }
          if (m > 0 && (v == 36 || v == 96 || v == 34 || v == 92)) return 1;
        }
        j++;
      }
      return 0;
    }';
}
for JSONFILE in "$FILE" "$OUT"; do
  case "$JSONFILE" in
    *.json)
      [ -f "$JSONFILE" ] || continue;
      UNSAFE="$(json_unsafe "$JSONFILE")" || UNSAFE="awk is needed to check the file";
      for KEY in api_level verboseLogs spoofVendingFinger MANUFACTURER MODEL FINGERPRINT BRAND PRODUCT DEVICE RELEASE ID \
          INCREMENTAL TYPE TAGS SECURITY_PATCH DEVICE_INITIAL_SDK_INT build.fingerprint build.id product.device product.name \
          security_patch VERBOSE_LOGS spoofBuild spoofProps spoofProvider spoofSignature spoofVendingSdk; do
        [ -n "$UNSAFE" ] && break;
        UNSAFE="$(json_eval_unsafe "$KEY" "$JSONFILE")" || UNSAFE="awk is needed to check the file";
      done;
      if [ -n "$UNSAFE" ]; then
        echo "! Refusing to migrate $JSONFILE: $UNSAFE; file left unchanged";
        exit 1;
      fi;;
  esac;
done;

if grep_check_config api_level && grep_check_config verboseLogs && grep_check_config spoofVendingFinger; then
  [ ! "$FORCE" ] && die "No migration required";
fi;

if [ "$INSTALL" ]; then
  item "Running migration script on custom.pif.json:$N";
else
  item "Parsing fields ...";
fi;

FPFIELDS="BRAND PRODUCT DEVICE RELEASE ID INCREMENTAL TYPE TAGS";
ALLFIELDS="MANUFACTURER MODEL FINGERPRINT $FPFIELDS SECURITY_PATCH DEVICE_INITIAL_SDK_INT";

for FIELD in $ALLFIELDS; do
  case $FILE in
    *.json) json_assign $FIELD "$(grep_get_config $FIELD)" "$FILE";;
    *) eval $FIELD=\"\$\(grep_get_config $FIELD\)\";;
  esac;
done;

if [ -n "$FINGERPRINT" ] && ! grep_check_config build.fingerprint; then
  item 'Simple entry FINGERPRINT found, changing to FINGERPRINT field and "ro.build.fingerprint" property ...';
fi;

if [ -n "$ID" ] && ! grep_check_config build.id; then
  item 'Simple entry ID found, changing to ID field and "ro.build.id" property ...';
fi;

if [ -n "$DEVICE" ] && ! grep_check_config product.device; then
  item 'Simple entry DEVICE found, changing to DEVICE field and "ro.product.device" property ...';
fi;

if [ -n "$PRODUCT" ] && ! grep_check_config product.name; then
  item 'Simple entry PRODUCT found, changing to PRODUCT field and "ro.product.name" property ...';
fi;

if [ -n "$SECURITY_PATCH" ] && ! grep_check_config security_patch; then
  item 'Simple entry SECURITY_PATCH found, changing to SECURITY_PATCH field and "ro.build.version.security_patch" property ...';
fi;

if [ -n "$DEVICE_INITIAL_SDK_INT" ] && ! grep_check_config api_level; then
  item 'Simple entry DEVICE_INITIAL_SDK_INT found, changing to DEVICE_INITIAL_SDK_INT field and "ro.product.first_api_level" property ...';
fi;

if [ -z "$RELEASE" -o -z "$INCREMENTAL" -o -z "$TYPE" -o -z "$TAGS" -o "$OVERRIDE" ]; then
  if [ "$OVERRIDE" ]; then
    item "Overriding values for fields derivable from FINGERPRINT ...";
  else
    item "Missing default fields found, deriving from FINGERPRINT ...";
  fi;
  IFS='/:' read F1 F2 F3 F4 F5 F6 F7 F8 <<EOF
$(grep_get_config FINGERPRINT)
EOF
  i=1;
  for FIELD in $FPFIELDS; do
    eval [ -z \"\$$FIELD\" -o \"$OVERRIDE\" ] \&\& $FIELD=\"\$F$i\";
    i=$((i+1));
  done;
fi;

if [ -z "$SECURITY_PATCH" -o "$SECURITY_PATCH" = "null" ]; then
  item 'Missing required SECURITY_PATCH field and "ro.build.version.security_patch" property value found, leaving empty ...';
  unset SECURITY_PATCH;
fi;

if [ -z "$DEVICE_INITIAL_SDK_INT" -o "$DEVICE_INITIAL_SDK_INT" = "null" ]; then
  item 'Missing required DEVICE_INITIAL_SDK_INT field and "ro.product.first_api_level" property value found, setting to 25 ...';
  DEVICE_INITIAL_SDK_INT=25;
fi;

ADVSETTINGS="spoofBuild spoofProps spoofProvider spoofSignature spoofVendingFinger spoofVendingSdk verboseLogs";

spoofBuild=1;
spoofProps=1;
spoofProvider=1;
spoofSignature=0;
spoofVendingFinger=0;
spoofVendingSdk=0;
verboseLogs=0;

keep_advanced() {
  if grep -qE "verboseLogs|VERBOSE_LOGS" "$1"; then
    item "Retaining existing configuration ...";
    grep_check_config VERBOSE_LOGS "$1" && verboseLogs="$(grep_get_config VERBOSE_LOGS "$1")";
    for SETTING in $ADVSETTINGS; do
      case "$1" in
        *.json) grep_check_config $SETTING "$1" && json_assign $SETTING "$(grep_get_config $SETTING "$1")" "$1";;
        *) grep_check_config $SETTING "$1" && eval $SETTING=\"\$\(grep_get_config $SETTING \"\$1\"\)\";;
      esac;
    done;
    if grep -qE '//".*security_patch"|#.*security_patch' "$1"; then
      case $FORMAT in
        json) SECURITY_COMMENT='//';;
        prop) SECURITY_COMMENT='#';;
      esac;
    fi;
  fi;
}
OUTBAK=;
if [ -f "$OUT" ]; then
  keep_advanced "$OUT";
  item "Renaming old file to $(basename "$OUT").bak ...";
  mv -f "$OUT" "$OUT.bak" && OUTBAK=1;
else
  case "$FILE" in
    *.$FORMAT) ;;
    *) keep_advanced "$FILE";;
  esac;
fi;

# a write that fails (e.g. a full disk) puts back the file renamed above and exits 1, so a caller keeps its config
write_failed() {
  if [ "$OUTBAK" ]; then mv -f "$OUT.bak" "$OUT"; else rm -f "$OUT" 2>/dev/null; fi;
  echo "! Writing $OUT failed"; exit 1;
}
[ "$INSTALL" ] || item "Writing fields and properties to updated custom.pif.$FORMAT ...";
item "Adding Advanced Settings entries ...";

case $FORMAT in
  json) CMNT='  //'; EVALPRE='\ \ \ \ \"'; SECPRE1='    '; SECPRE2='"'; PRE='    "'; MID='": "'; POST='",';;
  prop) CMNT='#'; MID='=';;
esac;
# the text is made twice: once into the file, once to compare it with what the file holds (some sed
# and awk exit 0 when their write to a full disk was cut short)
gen_out() { ([ "$FORMAT" = "json" ] && echo '{';
echo "$CMNT Build Fields";
for FIELD in $ALLFIELDS; do
  eval echo "$EVALPRE$FIELD\$MID\$$FIELD\$POST";
done;
echo "$N$CMNT System Properties";
echo "$PRE"'ro.build.fingerprint'"$MID$FINGERPRINT$POST";
echo "$PRE"'ro.build.id'"$MID$ID$POST";
echo "$PRE"'ro.product.device'"$MID$DEVICE$POST";
echo "$PRE"'ro.product.name'"$MID$PRODUCT$POST";
echo "$SECPRE1$SECURITY_COMMENT$SECPRE2"'ro.build.version.security_patch'"$MID$SECURITY_PATCH$POST";
echo "$PRE"'ro.board.first_api_level'"$MID"'32'"$POST";
echo "$PRE"'ro.product.first_api_level'"$MID$DEVICE_INITIAL_SDK_INT$POST";
echo "$N$CMNT Advanced Settings";
for SETTING in $ADVSETTINGS; do
  eval echo "$EVALPRE$SETTING\$MID\$$SETTING\$POST";
done) | sed '$s/,/\n}/'; }
gen_out > "$OUT" && [ -f "$OUT" ] && [ "$(cat "$OUT")" = "$(gen_out)" ] || write_failed;

# values read from json come back with \\ decoded to \ (as the old eval did): in a json output a
# backslash that starts no JSON escape is written doubled, so the file stays valid JSON for the module
if [ "$FORMAT" = json ]; then
  json_fix() { LC_ALL=C awk '{
    s = $0; n = length(s); o = "";
    for (i = 1; i <= n; i++) {
      c = substr(s, i, 1);
      if (c == "\\") { d = substr(s, i + 1, 1); if (d ~ /["\\\/bfnrt]/ || substr(s, i + 1, 5) ~ /^u[0-9A-Fa-f][0-9A-Fa-f][0-9A-Fa-f][0-9A-Fa-f]$/) { o = o c d; i++; } else o = o "\\\\"; }
      else o = o c;
    }
    print o;
  }' "$OUT"; }
  json_fix > "$OUT.tmp" && [ "$(cat "$OUT.tmp")" = "$(json_fix)" ] && mv -f "$OUT.tmp" "$OUT" || { rm -f "$OUT.tmp"; write_failed; };
fi;

[ "$INSTALL" ] || cat "$OUT";
