# Hyprland 설정 백업

Arch Linux의 Hyprland 0.57.2에서 사용하던 Lua 설정입니다. 창 배치와 단축키, Waybar, Quickshell 팝업, SwayNC 알림, 잠금 화면, 배경화면, Fcitx5 한글 입력, Kitty, Breeze 테마를 함께 복원합니다.

## 다른 PC에서 설치

일반 사용자로 실행합니다. Arch Linux에서 필요한 패키지를 설치한 다음 설정을 복원합니다.

```bash
git clone https://github.com/junarwohn/ricing.git
cd ricing
mapfile -t packages < packages-arch.txt
sudo pacman -Syu --needed "${packages[@]}"
./install.sh
```

로그인 화면에서 **Hyprland** 세션을 선택합니다. TTY에서는 `start-hyprland`로 시작할 수 있습니다. Wi-Fi 팝업은 시스템에서 NetworkManager가 실행 중일 때 작동하고, 브라우저 단축키는 새 PC에 지정한 기본 브라우저를 엽니다. 다른 배포판에서는 패키지 이름과 systemd 사용자 서비스 이름을 확인합니다. Lua 설정을 지원하는 Hyprland와 이 설정에 맞는 Quickshell이 필요합니다.

설치 스크립트는 `${XDG_CONFIG_HOME:-$HOME/.config}`, `~/.local/bin`, `~/.gtkrc-2.0`에 파일을 복사합니다. 덮어쓸 기존 파일이 있으면 `${XDG_STATE_HOME:-$HOME/.local/state}/ricing/backup-…/`에 보관하고 경로를 출력합니다. 백업 폴더의 `config/`, `bin/`, `share/`는 각각 설정 디렉터리, `~/.local/bin`, `~/.local/share`에 대응합니다.

## PC에 따라 달라지는 항목

- 모니터의 해상도와 배율은 자동으로 선택됩니다. 장치 이름이 다른 터치패드도 자연 스크롤과 스크롤 속도 설정을 적용받습니다.
- 밝기와 배터리는 자동으로 감지합니다. 백라이트가 없는 PC에서는 밝기 조절을 사용할 수 없습니다.
- 발열 팝업의 LG Gram 전용 센서 값은 지원되는 장치에서 표시됩니다.
- 한/영 전환은 오른쪽 Alt 또는 한/영 키, 단축키 검색은 `Super + K`, 시스템 메뉴는 `Super + Space`입니다.

## 카카오톡 트레이 보정

전용 Wine 프리픽스 `~/.local/share/kakaotalk`에 카카오톡을 설치한 경우 선택적으로 적용할 수 있습니다. Arch에서는 `plasma-workspace`에 포함된 `xembedsniproxy`가 카카오톡의 X11 트레이 아이콘을 Waybar에 전달합니다. Hyprland는 이 프로그램이 설치된 경우에만 서비스를 시작합니다. 보정은 단일 활성 모니터에서 동작합니다.

```bash
sudo pacman -S --needed plasma-workspace wine gcc python-dbus python-gobject xorg-xprop
./install.sh --with-kakaotalk
systemctl --user daemon-reload
systemctl --user enable kakaotalk-tray-fix.service
```

카카오톡 계정 데이터와 Wine 프리픽스는 새 PC에서 따로 준비합니다.

## 배경화면 출처

`hanabi-dark.png`는 Krystian Zajdel의 **Hanabi**입니다. KDE Breeze 6.8.3에 포함된 어두운 버전의 원본 이미지를 파일명만 바꿔 담았습니다. [KDE Breeze 원본 및 저자 정보](https://github.com/KDE/breeze/blob/v6.8.3/wallpapers/Next/metadata.json) · [CC BY-SA 4.0](https://creativecommons.org/licenses/by-sa/4.0/)
