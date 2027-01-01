# The DroidGuard process reads a config and hands it to Java with json.dump(), which calls itself once per
# level: a value that is a list or an object (no setting is one) is left out, however deep, and the rest stays.

CPP="$ROOT/app/src/main/cpp/main.cpp"
HPP="${PIF_JSON_HPP:-$ROOT/app/src/main/cpp/json/single_include/nlohmann/json.hpp}"
CXX=""
for c in c++ g++ clang++; do command -v "$c" >/dev/null 2>&1 && { CXX="$c"; break; }; done
if [ -z "$CXX" ] || [ ! -f "$HPP" ]; then
    skip "nested config values (needs a C++ compiler and the json submodule header)"
else
    N="$WORK/native-nested"; mkdir -p "$N"
    sed -n '/std::string configString(configVector.cbegin()/,/configString.clear();/p' "$CPP" > "$N/load.inc"
    for h in toInt sanitizeUtf8 escapeStrayJson; do sed -n "/^static .* $h(/,/^}/p" "$CPP"; done > "$N/helpers.inc"
    sed -n '/^static int verboseLogs/,/^static std::map<std::string, std::string> jsonProps/p' "$CPP" > "$N/globals.inc"
    sed -n '/^    void readJson() {/,/^    }/p' "$CPP" > "$N/readjson.inc"
    DUMP="$(sed -n 's/.*NewStringUTF(\(json\.dump([^)]*)\)\.c_str()).*/\1/p' "$CPP" | sed -n 1p)"
    cat > "$N/t.cpp" <<CPPEOF
#include <algorithm>
#include <cerrno>
#include <climits>
#include <cstdio>
#include <cstdlib>
#include <iostream>
#include <map>
#include <sstream>
#include <string>
#include <vector>
#include "$HPP"
#define LOGD(...) ((void)0)
#define VENDING_PACKAGE "com.android.vending"
#include "globals.inc"
#include "helpers.inc"
namespace zygisk { enum Option { DLCLOSE_MODULE_LIBRARY }; }
struct Api { bool dlclose = false; void setOption(zygisk::Option) { dlclose = true; } };
struct Module {
    Api apiObj; Api *api = &apiObj;
    std::vector<char> dexVector{'d'};
    nlohmann::json json;
    std::string pkgName = "com.google.android.gms.unstable", vendingFingerprintValue;
#include "readjson.inc"
    void load(const std::string &input) {
        std::vector<char> configVector(input.begin(), input.end());
#include "load.inc"
    }
};
int main() {
    std::stringstream ss; ss << std::cin.rdbuf();
    Module m; m.load(ss.str());
    if (m.api->dlclose) { printf("unloaded\n"); return 0; }
    m.readJson();
    printf("%s build=%d props=%zu\n", m.$DUMP.c_str(), spoofBuild, jsonProps.size());
    return 0;
}
CPPEOF
    if [ -n "$DUMP" ] && "$CXX" -std=c++23 -fno-exceptions -fno-rtti -O1 -I"$N" -o "$N/t" "$N/t.cpp" 2> "$N/err"; then
        ok "config read and hand-over compile with the json header"
        # nested <name> <expected output>: the config is in $N/in (no pipe: a check in one is not counted)
        nested() {
            (ulimit -c 0; ulimit -s 8192; "$N/t" < "$N/in") > "$N/out" 2>&1
            check "nested config values: $1" has_line "$N/out" "$2"
        }
        printf 'MODEL=Pixel Test\nspoofBuild=0\nro.x=1\n' > "$N/in"
        nested "a config without one is as before" \
            '{"MODEL":"Pixel Test"} build=0 props=1'
        printf '{"MODEL":"Pixel Test","N":1,"B":true,"Z":null,"spoofBuild":"0","*.x":"1"}' > "$N/in"
        nested "numbers, true and null stay as they were" \
            '{"B":true,"MODEL":"Pixel Test","N":1,"Z":null} build=0 props=1'
        printf '{"A":["x"],"MODEL":"Pixel Test","O":{"MODEL":"y"},"ro.x":["1"],"spoofBuild":["0"],"PRODUCT":"p"}' > "$N/in"
        nested "a list and an object are left out, the rest stays" \
            '{"MODEL":"Pixel Test","PRODUCT":"p"} build=1 props=0'
        # not in one argument of printf: no builtin in some mksh, and the kernel refuses one that long
        { printf 'MODEL=Pixel Test\nNOTE=x","y":'; head -c 200000 /dev/zero | tr '\0' '['
          head -c 200000 /dev/zero | tr '\0' ']'; printf ',"z":"\n'; } > "$N/in"
        nested "200000 levels in one line of a prop file" \
            '{"MODEL":"Pixel Test","NOTE":"x","z":""} build=1 props=0'
    else
        bad "config read and hand-over compile with the json header ($(head -c 300 "$N/err" 2>/dev/null))"
    fi
fi
