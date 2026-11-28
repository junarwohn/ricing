#!/usr/bin/env bash
set -euo pipefail

with_kakao=false
case "${1:-}" in
    "") ;;
    --with-kakaotalk) with_kakao=true ;;
    -h|--help)
        printf '사용법\n  ./install.sh [--with-kakaotalk]\n'
        exit 0
        ;;
    *) printf '알 수 없는 옵션 %s\n' "$1" >&2; exit 2 ;;
esac
if (( $# > 1 || EUID == 0 )); then
    printf '일반 사용자로 ./install.sh [--with-kakaotalk]를 실행하세요.\n' >&2
    exit 2
fi

cd -- "$(dirname -- "${BASH_SOURCE[0]}")"
config_home=${XDG_CONFIG_HOME:-$HOME/.config}
state_home=${XDG_STATE_HOME:-$HOME/.local/state}
kakao_dir="$HOME/.local/share/kakaotalk-tray-fix"
mapfile -d '' -t sources < <(find config bin -type f -print0 | sort -z)
sources+=(.gtkrc-2.0)

declare -a destinations=() backup_paths=() modes=()
for source in "${sources[@]}"; do
    case "$source" in
        config/*) destinations+=("$config_home/${source#config/}"); modes+=(644) ;;
        bin/*) destinations+=("$HOME/.local/$source"); modes+=(755) ;;
        *) destinations+=("$HOME/$source"); modes+=(644) ;;
    esac
    backup_paths+=("$source")
done

build_dir=
staged=
cleanup() {
    if [[ -n $staged ]]; then rm -f -- "$staged"; fi
    if [[ -n $build_dir ]]; then rm -rf -- "$build_dir"; fi
}
trap cleanup EXIT

if $with_kakao; then
    kakao_extra=extras/kakaotalk-tray-fix
    build_dir=$(mktemp -d)
    winegcc -m64 -Wall -Wextra -Wno-unused-parameter -O2 \
        -o "$build_dir/tray-menu-position.exe" "$kakao_extra/tray-click.c" -luser32
    sources+=("$kakao_extra/kakaotalk-tray-fix.service")
    destinations+=("$config_home/systemd/user/kakaotalk-tray-fix.service")
    backup_paths+=(config/systemd/user/kakaotalk-tray-fix.service)
    modes+=(644)
    for file in tray-fix.py tray-menu-position.exe tray-menu-position.exe.so; do
        source="$build_dir/$file"
        mode=755
        if [[ $file == tray-fix.py ]]; then
            source="$kakao_extra/$file"
            mode=644
        fi
        sources+=("$source")
        destinations+=("$kakao_dir/$file")
        backup_paths+=("share/kakaotalk-tray-fix/$file")
        modes+=("$mode")
    done
fi

for destination in "${destinations[@]}"; do
    if [[ -e $destination && ! -f $destination && ! -L $destination ]]; then
        printf '파일을 설치할 수 없는 경로 %s\n' "$destination" >&2
        exit 1
    fi
done

backup=
for i in "${!destinations[@]}"; do
    destination=${destinations[i]}
    if [[ -e $destination || -L $destination ]]; then
        if [[ -z $backup ]]; then
            mkdir -p -- "$state_home/ricing"
            backup=$(mktemp -d -- "$state_home/ricing/backup-$(date +%Y%m%d-%H%M%S)-XXXXXX")
            printf '기존 설정 백업 %s\n' "$backup"
        fi
        saved="$backup/${backup_paths[i]}"
        mkdir -p -- "${saved%/*}"
        cp -a -- "$destination" "$saved"
    fi
done

for i in "${!sources[@]}"; do
    destination=${destinations[i]}
    directory=${destination%/*}
    mkdir -p -- "$directory"
    staged=$(mktemp -- "$directory/.ricing-XXXXXX")
    install -m "${modes[i]}" -- "${sources[i]}" "$staged"
    mv -fT -- "$staged" "$destination"
    staged=
done

printf '설정을 설치했습니다. Hyprland에 다시 로그인하면 적용됩니다.\n'
