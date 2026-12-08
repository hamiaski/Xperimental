; ============================================================================
;  AutoFisch Xperimental (Derivative of OpenMacro XTernal)
;  SPDX-License-Identifier: AGPL-3.0-only
;
;  Based on OpenMacro XTernal - Copyright (c) 2026 (@anorexc).
;  Modifications - Copyright (c) 2026 Hakki (hamiaski/Xperimental).
;  Licensed under the GNU Affero General Public License, version 3.0 ONLY.
;  See LICENSE and NOTICE in the repository root for full terms and credits.
; ============================================================================
#Requires AutoHotkey v2.0

; Small helpers for the sidebar UI: colour math, a flat ON/OFF toggle and the
; Windows 11 dark title bar. Native controls only, so it stays light.

ShiftHex(hex, delta) {
    r := Max(0, Min(255, Integer("0x" SubStr(hex, 1, 2)) + delta))
    g := Max(0, Min(255, Integer("0x" SubStr(hex, 3, 2)) + delta))
    b := Max(0, Min(255, Integer("0x" SubStr(hex, 5, 2)) + delta))
    return Format("{:02X}{:02X}{:02X}", r, g, b)
}

UiSetText(ctrl, text) {
    if (ctrl.Text != text)
        ctrl.Text := text
}

UiPaintBtn(ctrl, bg, fg, size := 9) {
    try {
        ctrl.Opt("+Background" bg)
        ctrl.SetFont("s" size " bold c" fg, "Segoe UI")
        ctrl.Redraw()
    }
}

UiDarkControl(ctrl, theme := "DarkMode_CFD", cls := "ComboBox") {
    try DllCall("uxtheme\SetWindowTheme", "Ptr", ctrl.Hwnd, "Str", theme, "Str", cls)
}

UiPlainProgress(ctrl) {
    try DllCall("uxtheme\SetWindowTheme", "Ptr", ctrl.Hwnd, "Str", "", "Str", "")
}

UiStyleWindow(hwnd, bgHex) {
    try {
        dark := Buffer(4, 0)
        NumPut("Int", 1, dark)
        DllCall("dwmapi\DwmSetWindowAttribute", "Ptr", hwnd, "Int", 20, "Ptr", dark, "Int", 4)

        bgr := (Integer("0x" SubStr(bgHex, 5, 2)) << 16) | (Integer("0x" SubStr(bgHex, 3, 2)) << 8) | Integer("0x" SubStr(bgHex, 1, 2))
        cap := Buffer(4, 0)
        NumPut("UInt", bgr, cap)
        DllCall("dwmapi\DwmSetWindowAttribute", "Ptr", hwnd, "Int", 35, "Ptr", cap, "Int", 4)

        corner := Buffer(4, 0)
        NumPut("Int", 2, corner)
        DllCall("dwmapi\DwmSetWindowAttribute", "Ptr", hwnd, "Int", 33, "Ptr", corner, "Int", 4)
    }
}

UiStatusColor(status, accent, sub) {
    s := StrUpper(status)
    if (InStr(s, "STOP") || InStr(s, "FAIL") || InStr(s, "ERROR"))
        return "F87171"
    if (s = "OFF" || s = "---" || s = "DONE")
        return sub
    if (InStr(s, "FISH") || InStr(s, "REEL"))
        return "4ADE80"
    if (InStr(s, "STANDBY"))
        return "FBBF24"
    return accent
}

; Flat pill switch. Behaves like a checkbox for callers: .Value (0/1) and
; OnEvent("Click", cb) where cb receives the toggle itself.
class Toggle {
    __New(gui, x, y, state, onBg, offBg, onFg, offFg, w := 46, h := 22) {
        this.onBg := onBg
        this.offBg := offBg
        this.onFg := onFg
        this.offFg := offFg
        this.state := state ? 1 : 0
        this.callbacks := []

        gui.SetFont("s8 bold", "Segoe UI")
        this.ctrl := gui.AddText("x" x " y" y " w" w " h" h " +0x200 Center +Background"
            . (this.state ? onBg : offBg) " c" (this.state ? onFg : offFg), this.state ? "ON" : "OFF")
        this.ctrl.OnEvent("Click", (*) => this.Flip())
    }

    Flip() {
        this.Value := this.state ? 0 : 1
        for cb in this.callbacks
            cb(this)
    }

    Paint() {
        on := this.state
        this.ctrl.Opt("+Background" (on ? this.onBg : this.offBg))
        this.ctrl.SetFont("s8 bold c" (on ? this.onFg : this.offFg), "Segoe UI")
        this.ctrl.Text := on ? "ON" : "OFF"
        this.ctrl.Redraw()
    }

    Value {
        get => this.state
        set {
            this.state := value ? 1 : 0
            this.Paint()
        }
    }

    OnEvent(eventName, callback) {
        this.callbacks.Push(callback)
    }
}
