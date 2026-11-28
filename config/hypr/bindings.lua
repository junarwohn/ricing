local function bind(keys, description, dispatcher, options)
    options = options or {}
    options.description = description
    hl.bind(keys, dispatcher, options)
end

local terminal = hl.dsp.exec_cmd("kitty")
local files = hl.dsp.exec_cmd("dolphin")
local launcher = hl.dsp.exec_cmd("hyprlauncher")
local shortcuts = hl.dsp.exec_cmd('"$HOME/.local/bin/hypr-shortcuts"')
local close = hl.dsp.window.close()
local float = hl.dsp.window.float({ action = "toggle" })

bind("SUPER + K", "단축키 검색", shortcuts)
bind("SUPER + L", "화면 잠금", hl.dsp.exec_cmd("hyprlock"))
bind("SUPER + SPACE", "시스템 메뉴", hl.dsp.exec_cmd('"$HOME/.local/bin/hypr-ui-menu"'))
bind("SUPER + R", "앱 검색", launcher)
bind("SUPER + SHIFT + SPACE", "상태바 표시 전환", hl.dsp.exec_cmd("systemctl --user kill --kill-whom=main --signal=SIGUSR1 waybar.service"))

bind("SUPER + RETURN", "Kitty 터미널 열기", terminal)
bind("SUPER + Q", "Kitty 터미널 열기", terminal)
bind("SUPER + SHIFT + B", "기본 웹 브라우저 열기", hl.dsp.exec_cmd('gtk-launch "$(xdg-settings get default-web-browser)"'))
bind("SUPER + SHIFT + F", "Dolphin 파일 관리자 열기", files)
bind("SUPER + E", "Dolphin 파일 관리자 열기", files)

bind("SUPER + W", "현재 창 닫기", close)
bind("SUPER + C", "현재 창 닫기", close)

-- A Wine tray menu can stay open while Hyprland gives another app keyboard focus.
local dismissKakaoMenu = hl.dsp.exec_cmd([[
    helper="$HOME/.local/share/kakaotalk-tray-fix/tray-menu-position.exe"
    [ -x "$helper" ] && WINEPREFIX="$HOME/.local/share/kakaotalk" WINEDEBUG=-all "$helper" --dismiss
]])
bind("Escape", "카카오톡 트레이 메뉴 닫기", function()
    local workspace = hl.get_active_workspace()
    for _, window in ipairs(hl.get_windows()) do
        if window.class == "kakaotalk.exe" and window.xwayland and window.floating
            and window.title == "" and window.visible and window.workspace and workspace
            and window.workspace.id == workspace.id then
            hl.dispatch(dismissKakaoMenu)
            return
        end
    end
end, { non_consuming = true })

bind("SUPER + SHIFT + M", "Hyprland 세션 종료", hl.dsp.exit())
bind("SUPER + T", "떠 있는 창 전환", float)
bind("SUPER + V", "떠 있는 창 전환", float)
bind("SUPER + F", "전체 화면 전환", hl.dsp.window.fullscreen({ mode = "fullscreen" }))
bind("SUPER + P", "창 크기 고정 전환", hl.dsp.window.pseudo())
bind("SUPER + J", "창 분할 방향 전환", hl.dsp.layout("togglesplit"))
bind("ALT + TAB", "다음 창 선택", hl.dsp.window.cycle_next())
bind("ALT + SHIFT + TAB", "이전 창 선택", hl.dsp.window.cycle_next({ next = false }))

local directions = {
    { key = "left", label = "왼쪽" },
    { key = "right", label = "오른쪽" },
    { key = "up", label = "위" },
    { key = "down", label = "아래" },
}
for _, direction in ipairs(directions) do
    bind("SUPER + " .. direction.key, direction.label .. " 창 선택", hl.dsp.focus({ direction = direction.key }))
    bind("SUPER + SHIFT + " .. direction.key, direction.label .. " 창과 위치 바꾸기", hl.dsp.window.swap({ direction = direction.key }))
end

for workspace = 1, 10 do
    local key = workspace % 10 -- Workspace 10 uses the 0 key.
    bind("SUPER + " .. key, "작업 공간 " .. workspace .. " 열기", hl.dsp.focus({ workspace = workspace }))
    bind("SUPER + SHIFT + " .. key, "창을 작업 공간 " .. workspace .. "로 이동", hl.dsp.window.move({ workspace = workspace }))
end

bind("SUPER + TAB", "다음 작업 공간", hl.dsp.focus({ workspace = "m+1" }))
bind("SUPER + SHIFT + TAB", "이전 작업 공간", hl.dsp.focus({ workspace = "m-1" }))
bind("SUPER + H", "숨겨둔 작업 공간 표시 전환", hl.dsp.workspace.toggle_special("magic"))
bind("SUPER + ALT + S", "창을 숨겨둔 작업 공간으로 이동", hl.dsp.window.move({ workspace = "special:magic", follow = false }))
bind("SUPER + mouse_down", "다음 작업 공간", hl.dsp.focus({ workspace = "e+1" }))
bind("SUPER + mouse_up", "이전 작업 공간", hl.dsp.focus({ workspace = "e-1" }))
bind("SUPER + mouse:272", "창 끌어서 이동", hl.dsp.window.drag(), { mouse = true })
bind("SUPER + mouse:273", "창 끌어서 크기 조절", hl.dsp.window.resize(), { mouse = true })

local captureRegion = hl.dsp.exec_cmd([[bash -o pipefail -c 'region=$(slurp) && grim -g "$region" - | wl-copy --type image/png && notify-send "영역 캡처를 클립보드에 복사했습니다"']])
bind("PRINT", "영역 캡처를 클립보드에 복사", captureRegion)
bind("SUPER + SHIFT + S", "영역 캡처를 클립보드에 복사", captureRegion)
bind("SUPER + N", "알림센터 표시 전환", hl.dsp.exec_cmd("swaync-client --toggle-panel"))
bind("SUPER + comma", "최근 알림 팝업 숨기기", hl.dsp.exec_cmd("swaync-client --hide-latest"))
bind("SUPER + SHIFT + comma", "모든 알림 팝업 숨기기", hl.dsp.exec_cmd("swaync-client --hide-all"))

local showVolume = [[quickshell ipc --path "${XDG_CONFIG_HOME:-$HOME/.config}/quickshell/waybar-controls/shell.qml" call controls showVolume]]
bind("XF86AudioRaiseVolume", "볼륨 높이기", hl.dsp.exec_cmd("wpctl set-volume -l 1 @DEFAULT_AUDIO_SINK@ 5%+ && " .. showVolume), { locked = true, repeating = true })
bind("XF86AudioLowerVolume", "볼륨 낮추기", hl.dsp.exec_cmd("wpctl set-volume @DEFAULT_AUDIO_SINK@ 5%- && " .. showVolume), { locked = true, repeating = true })
bind("XF86AudioMute", "소리 음소거 전환", hl.dsp.exec_cmd("wpctl set-mute @DEFAULT_AUDIO_SINK@ toggle"), { locked = true })
bind("XF86AudioMicMute", "마이크 음소거 전환", hl.dsp.exec_cmd("wpctl set-mute @DEFAULT_AUDIO_SOURCE@ toggle"), { locked = true })
bind("XF86MonBrightnessUp", "화면 밝게", hl.dsp.exec_cmd("brightnessctl -c backlight -e4 -n2 set 5%+"), { locked = true, repeating = true })
bind("XF86MonBrightnessDown", "화면 어둡게", hl.dsp.exec_cmd("brightnessctl -c backlight -e4 -n2 set 5%-"), { locked = true, repeating = true })
bind("XF86AudioNext", "다음 트랙", hl.dsp.exec_cmd("playerctl next"), { locked = true })
bind("XF86AudioPause", "재생 또는 일시 정지", hl.dsp.exec_cmd("playerctl play-pause"), { locked = true })
bind("XF86AudioPlay", "재생 또는 일시 정지", hl.dsp.exec_cmd("playerctl play-pause"), { locked = true })
bind("XF86AudioPrev", "이전 트랙", hl.dsp.exec_cmd("playerctl previous"), { locked = true })
