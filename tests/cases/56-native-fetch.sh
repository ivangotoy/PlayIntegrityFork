# The native build fetches libraries with git: the same tree must always take the same code, so a name the
# maker can move (tag, branch) is not enough. The real FetchContent blocks run against a local repository.

CM="$ROOT/app/src/main/cpp/CMakeLists.txt"
if ! command -v cmake >/dev/null 2>&1 || ! command -v make >/dev/null 2>&1 || ! command -v git >/dev/null 2>&1 \
    || ! command -v perl >/dev/null 2>&1; then
    skip "fetched libraries are pinned (needs cmake, make, git and perl)"
else
    F="$WORK/fetch"; mkdir -p "$F/src" "$F/maker/shadowhook/src/main/cpp"
    sed -n '/^FetchContent_Declare(/,/^)/p' "$CM" > "$F/decl"
    check "every FetchContent block is the one tested here" \
        test "$(grep -cE 'FetchContent_Declare|ExternalProject_Add' "$CM") $(grep -c GIT_TAG "$F/decl")" = "1 1"
    REF="$(sed -n 's/^ *GIT_TAG *\([^ ]*\).*/\1/p' "$F/decl")"
    mgit() {
        env -u GIT_DIR -u GIT_WORK_TREE -u GIT_INDEX_FILE GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1 \
            git -C "$F/maker" -c user.name=t -c user.email=t@example.invalid "$@" >/dev/null 2>&1
    }
    S="$F/maker/shadowhook/src/main/cpp/sh_linker.c"
    echo 'int sh_linker_init(void); /* one */' > "$S"
    mgit init -q && mgit add -A && mgit commit -qm one || bad "fetched libraries: local repository"
    # a commit cannot be made to order: a full hash stands for the first one
    case "$REF" in
        *[!0-9a-f]*|"") USE="$REF"; mgit tag "$REF" ;;
        *) [ "${#REF}" -eq 40 ] && USE="$(git -C "$F/maker" rev-parse HEAD)" || USE="$REF" ;;
    esac
    { echo 'cmake_minimum_required(VERSION 3.22.1)'; echo 'project(t NONE)'; echo 'include(FetchContent)'
      sed -e "s#GIT_REPOSITORY .*#GIT_REPOSITORY file://$F/maker#" -e "s#GIT_TAG .*#GIT_TAG $USE#" "$F/decl"
      sed -n '/^FetchContent_GetProperties(/,/^endif()/p' "$CM"
      echo 'file(READ ${shadowhook_SOURCE_DIR}/shadowhook/src/main/cpp/sh_linker.c X)'
      echo 'file(WRITE ${CMAKE_BINARY_DIR}/taken "${X}")'; } > "$F/src/CMakeLists.txt"
    fetch() { GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1 cmake -G "Unix Makefiles" -S "$F/src" -B "$F/$1" > "$F/$1.log" 2>&1; }
    fetch b1
    check "fetched library: first build takes the code, patched" has_line "$F/b1/taken" 'int sh_linker_init_dummy(void); /* one */'
    echo 'int sh_linker_init(void); /* two */' > "$S"
    mgit commit -qam two; [ "$USE" != "$REF" ] || mgit tag -f "$REF"
    fetch b2
    check "fetched library: the same tree takes the same code after the maker moved the name" cmp -s "$F/b1/taken" "$F/b2/taken"
fi
