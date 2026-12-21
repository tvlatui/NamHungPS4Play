import Foundation
import GameController
import CoreHaptics
import Combine
import UIKit
import QuartzCore

struct ControllerSnapshot {
    var buttons: UInt32 = 0
    var l2: UInt8 = 0
    var r2: UInt8 = 0
    var lx: Int16 = 0
    var ly: Int16 = 0
    var rx: Int16 = 0
    var ry: Int16 = 0
    var touchActive: Bool = false
    var tx: UInt16 = 960
    var ty: UInt16 = 470
}

enum PSButtonShortcut: String, CaseIterable, Identifiable {
    case holdSelect = "hold_select"
    case selectDirect = "select_direct"
    case l3r3 = "l3_r3"

    var id: String { rawValue }

    var label: String {
        switch self {
        case .holdSelect: return "Giữ Select"
        case .selectDirect: return "Select = PS"
        case .l3r3: return "L3 + R3"
        }
    }
}

enum ScreenTranslateShortcut: String, CaseIterable, Identifiable {
    case l1Options = "l1_options"
    case r1Options = "r1_options"
    case disabled = "disabled"

    var id: String { rawValue }

    var label: String {
        switch self {
        case .l1Options: return "L1 + Options"
        case .r1Options: return "R1 + Options"
        case .disabled: return "Tắt"
        }
    }

    var badgeText: String {
        switch self {
        case .l1Options: return "L1+OPT"
        case .r1Options: return "R1+OPT"
        case .disabled: return ""
        }
    }
}

/// Manages Bluetooth hardware controllers (Flydigi Vader 4 Pro, DualShock 4, DualSense) + CoreHaptics rumble.
/// Restores Build 12 PS4 face mapping (A=✕, B=◯, X=□, Y=△ on Vader 4 Pro) and provides reliable non-Safari PS button shortcuts.
final class GamepadManager: ObservableObject {
    @Published var connectedName: String? = nil
    @Published var isNativeSonyController: Bool = false
    @Published var viewMapsToTouchpad: Bool {
        didSet {
            UserDefaults.standard.set(viewMapsToTouchpad, forKey: Self.viewTouchpadKey)
            updateLivePreview()
        }
    }
    @Published var stickDeadzone: Float = 0.03
    @Published var vaderPS4Layout: Bool {
        didSet {
            UserDefaults.standard.set(vaderPS4Layout, forKey: Self.vaderLayoutKey)
            updateLivePreview()
        }
    }
    @Published var psButtonMode: PSButtonShortcut {
        didSet {
            UserDefaults.standard.set(psButtonMode.rawValue, forKey: Self.psShortcutKey)
            selectDownAt = nil
            selectTriggeredPS = false
            selectComboUsed = false
            updateLivePreview()
        }
    }
    @Published var screenTranslateShortcut: ScreenTranslateShortcut {
        didSet {
            UserDefaults.standard.set(screenTranslateShortcut.rawValue, forKey: Self.translateShortcutKey)
        }
    }
    var onScreenTranslateShortcut: (() -> Void)?
    @Published var liveButtonPreview: String = ""

    private static let vaderLayoutKey = "nh_ps4_vader_abxy_v3"
    private static let legacyVaderLayoutKey = "nh_ps4_vader_abxy_v2"
    private static let viewTouchpadKey = "nh_ps4_view_touchpad_v1"
    private static let psShortcutKey = "nh_ps4_ps_shortcut_v1"
    private static let translateShortcutKey = "nh_ps4_translate_shortcut_v1"

    private weak var observedGamepad: GCExtendedGamepad?
    private weak var observedHomeButton: GCControllerButtonInput?
    private weak var observedProfileHomeButton: GCControllerButtonInput?
    private weak var observedShareButton: GCControllerButtonInput?
    private var activeController: GCController?
    private var hapticEngine: CHHapticEngine?

    // Latch fast Home / Share button presses so iOS coalescing never drops short PS taps
    private var homeIsHeld: Bool = false
    private var homeLatchedUntil: CFTimeInterval = 0
    private var shareLatchedUntil: CFTimeInterval = 0

    // State machine for smart Hold Select (0.4s -> PS, quick tap -> Touchpad/Share)
    private var selectDownAt: CFTimeInterval? = nil
    private var selectTriggeredPS: Bool = false
    private var selectComboUsed: Bool = false
    private var touchpadTapUntil: CFTimeInterval = 0
    private var selectPSMinUntil: CFTimeInterval = 0
    private var translateComboHeld: Bool = false
    private var suppressOptionsForPress: Bool = false
    private var lastTranslateTriggerAt: CFTimeInterval = 0
    private var suppressOptionsUntil: CFTimeInterval = 0

    // Chiaki bitmask values (match chiaki/controller.h)
    enum Bit: UInt32 {
        case cross = 1
        case circle = 2
        case square = 4
        case triangle = 8
        case dpadLeft = 16
        case dpadRight = 32
        case dpadUp = 64
        case dpadDown = 128
        case l1 = 256
        case r1 = 512
        case l3 = 1024
        case r3 = 2048
        case options = 4096
        case share = 8192
        case touchpad = 16384
        case ps = 32768
    }

    init() {
        if let storedView = UserDefaults.standard.object(forKey: Self.viewTouchpadKey) as? Bool {
            self.viewMapsToTouchpad = storedView
        } else {
            self.viewMapsToTouchpad = true
        }

        if let stored = UserDefaults.standard.object(forKey: Self.vaderLayoutKey) as? Bool {
            self.vaderPS4Layout = stored
        } else if let legacy = UserDefaults.standard.object(forKey: Self.legacyVaderLayoutKey) as? Bool {
            let migrated = !legacy
            self.vaderPS4Layout = migrated
            UserDefaults.standard.set(migrated, forKey: Self.vaderLayoutKey)
        } else {
            self.vaderPS4Layout = true
        }
        let savedPS = UserDefaults.standard.string(forKey: Self.psShortcutKey) ?? ""
        self.psButtonMode = PSButtonShortcut(rawValue: savedPS) ?? .holdSelect
        let savedTrans = UserDefaults.standard.string(forKey: Self.translateShortcutKey) ?? ""
        self.screenTranslateShortcut = ScreenTranslateShortcut(rawValue: savedTrans) ?? .l1Options

        NotificationCenter.default.addObserver(self, selector: #selector(controllerChanged), name: .GCControllerDidConnect, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(controllerChanged), name: .GCControllerDidDisconnect, object: nil)
        refreshControllers()
    }

    deinit {
        NotificationCenter.default.removeObserver(self)
        observedGamepad?.valueChangedHandler = nil
        observedHomeButton?.pressedChangedHandler = nil
        observedProfileHomeButton?.pressedChangedHandler = nil
        observedShareButton?.pressedChangedHandler = nil
        hapticEngine?.stop()
    }

    @objc private func controllerChanged() {
        DispatchQueue.main.async { self.refreshControllers() }
    }

    /// Suppresses iOS system gestures on controller buttons where iOS permits.
    func disableSystemGestures() {
        for controller in GCController.controllers() {
            for btn in controller.physicalInputProfile.buttons.values {
                btn.preferredSystemGestureState = .disabled
            }
            if let home = controller.extendedGamepad?.buttonHome {
                home.preferredSystemGestureState = .disabled
            }
            if let opts = controller.extendedGamepad?.buttonOptions {
                opts.preferredSystemGestureState = .disabled
            }
            controller.extendedGamepad?.buttonMenu.preferredSystemGestureState = .disabled
        }
    }

    func refreshControllers() {
        observedGamepad?.valueChangedHandler = nil
        observedHomeButton?.pressedChangedHandler = nil
        observedProfileHomeButton?.pressedChangedHandler = nil
        observedShareButton?.pressedChangedHandler = nil
        observedHomeButton = nil
        observedProfileHomeButton = nil
        observedShareButton = nil

        homeIsHeld = false
        homeLatchedUntil = 0
        shareLatchedUntil = 0
        selectDownAt = nil
        selectTriggeredPS = false
        selectComboUsed = false
        touchpadTapUntil = 0
        selectPSMinUntil = 0
        translateComboHeld = false
        suppressOptionsForPress = false
        suppressOptionsUntil = 0

        let pad = GCController.controllers().first(where: { $0.extendedGamepad != nil })
        activeController = pad
        pad?.handlerQueue = .main

        if let pad {
            let vendor = pad.vendorName?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let category = pad.productCategory.trimmingCharacters(in: .whitespacesAndNewlines)
            if !vendor.isEmpty && !category.isEmpty && vendor.lowercased() != category.lowercased() {
                connectedName = "\(vendor) (\(category))"
            } else {
                connectedName = !vendor.isEmpty ? vendor : category
            }
            if let gp = pad.extendedGamepad {
                isNativeSonyController = (gp is GCDualShockGamepad) || (gp is GCDualSenseGamepad)
                observedGamepad = gp
                bindControllerHandlers(controller: pad, gamepad: gp)
            } else {
                isNativeSonyController = false
                observedGamepad = nil
            }
        } else {
            connectedName = nil
            isNativeSonyController = false
            observedGamepad = nil
        }

        disableSystemGestures()
        setupHaptics(for: pad)
        updateLivePreview()
    }

    private func bindControllerHandlers(controller: GCController, gamepad gp: GCExtendedGamepad) {
        gp.valueChangedHandler = { [weak self] _, element in
            guard let self = self else { return }
            if self.psButtonMode == .holdSelect,
               element === gp.buttonOptions,
               gp.buttonOptions?.isPressed == true {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.42) { [weak self] in
                    self?.updateLivePreview()
                }
            }
            self.updateLivePreview()
        }

        let homeHandler: GCControllerButtonValueChangedHandler = { [weak self] _, _, pressed in
            guard let self = self else { return }
            self.homeIsHeld = pressed
            if pressed {
                self.homeLatchedUntil = max(self.homeLatchedUntil, CACurrentMediaTime() + 0.18)
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.21) { [weak self] in
                    self?.updateLivePreview()
                }
            }
            self.updateLivePreview()
        }

        if let profHome = controller.physicalInputProfile.buttons[GCInputButtonHome] {
            profHome.preferredSystemGestureState = .disabled
            profHome.pressedChangedHandler = homeHandler
            observedProfileHomeButton = profHome
        }
        if let gpHome = gp.buttonHome {
            gpHome.preferredSystemGestureState = .disabled
            gpHome.pressedChangedHandler = homeHandler
            observedHomeButton = gpHome
        }

        if let shareBtn = controller.physicalInputProfile.buttons[GCInputButtonShare] ??
            controller.physicalInputProfile.buttons["Button Share"] {
            shareBtn.preferredSystemGestureState = .disabled
            shareBtn.pressedChangedHandler = { [weak self] _, _, pressed in
                guard let self = self else { return }
                if pressed {
                    self.shareLatchedUntil = max(self.shareLatchedUntil, CACurrentMediaTime() + 0.18)
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.21) { [weak self] in
                        self?.updateLivePreview()
                    }
                }
                self.updateLivePreview()
            }
            observedShareButton = shareBtn
        }
    }

    private func updateLivePreview() {
        guard activeController?.extendedGamepad != nil else {
            liveButtonPreview = ""
            return
        }
        let snap = poll()
        var names: [String] = []
        let m = snap.buttons
        if (m & Bit.cross.rawValue) != 0 { names.append("✕ (X PS4)") }
        if (m & Bit.circle.rawValue) != 0 { names.append("◯ (Tròn PS4)") }
        if (m & Bit.square.rawValue) != 0 { names.append("□ (Vuông PS4)") }
        if (m & Bit.triangle.rawValue) != 0 { names.append("△ (Tam giác PS4)") }
        if (m & Bit.ps.rawValue) != 0 { names.append("Nút PS (Home)") }
        if (m & Bit.touchpad.rawValue) != 0 { names.append("TOUCHPAD") }
        if (m & Bit.options.rawValue) != 0 { names.append("OPTIONS") }
        if (m & Bit.share.rawValue) != 0 { names.append("SHARE") }
        if (m & Bit.l1.rawValue) != 0 { names.append("L1") }
        if (m & Bit.r1.rawValue) != 0 { names.append("R1") }
        if snap.l2 > 45 { names.append("L2") }
        if snap.r2 > 45 { names.append("R2") }
        if (m & Bit.l3.rawValue) != 0 { names.append("L3") }
        if (m & Bit.r3.rawValue) != 0 { names.append("R3") }
        if (m & Bit.dpadUp.rawValue) != 0 { names.append("▲") }
        if (m & Bit.dpadDown.rawValue) != 0 { names.append("▼") }
        if (m & Bit.dpadLeft.rawValue) != 0 { names.append("◀") }
        if (m & Bit.dpadRight.rawValue) != 0 { names.append("▶") }

        if names.isEmpty && selectDownAt != nil && !selectTriggeredPS && psButtonMode == .holdSelect {
            liveButtonPreview = "Đang giữ Select (-) 0.4s để bấm Nút PS..."
        } else {
            liveButtonPreview = names.isEmpty ? "" : "Đang bấm: \(names.joined(separator: " + "))"
        }
    }

    private func setupHaptics(for controller: GCController?) {
        hapticEngine?.stop()
        hapticEngine = nil
        guard let haptics = controller?.haptics else { return }
        if let eng = haptics.createEngine(withLocality: .default) {
            try? eng.start()
            hapticEngine = eng
        }
    }

    func triggerRumble(left: UInt8, right: UInt8) {
        let intensity = max(Float(left), Float(right)) / 255.0
        guard intensity > 0.02, let eng = hapticEngine else { return }
        let sharpness = Float(right) / 255.0
        let event = CHHapticEvent(
            eventType: .hapticContinuous,
            parameters: [
                CHHapticEventParameter(parameterID: .hapticIntensity, value: intensity),
                CHHapticEventParameter(parameterID: .hapticSharpness, value: max(0.15, sharpness))
            ],
            relativeTime: 0,
            duration: 0.16
        )
        if let pattern = try? CHHapticPattern(events: [event], parameters: []),
           let player = try? eng.makePlayer(with: pattern) {
            try? player.start(atTime: 0)
        }
    }

    private func applyDeadzone(_ v: Float) -> Float {
        if abs(v) < stickDeadzone { return 0 }
        let s: Float = v < 0 ? -1 : 1
        return s * min(1.0, (abs(v) - stickDeadzone) / (1.0 - stickDeadzone))
    }

    private func toI16(_ v: Float) -> Int16 {
        let c = max(-1.0, min(1.0, v))
        return Int16(c * 32767.0)
    }

    func poll() -> ControllerSnapshot {
        var out = ControllerSnapshot()
        guard let pad = activeController, let gp = pad.extendedGamepad else { return out }

        let now = CACurrentMediaTime()
        var mask: UInt32 = 0
        let isNativeSony = isNativeSonyController || (gp is GCDualShockGamepad) || (gp is GCDualSenseGamepad)

        if isNativeSony || vaderPS4Layout {
            // Standard PS4 positional layout on Vader 4 Pro (A=✕, B=◯, X=□, Y=△)
            if gp.buttonA.isPressed { mask |= Bit.cross.rawValue }
            if gp.buttonB.isPressed { mask |= Bit.circle.rawValue }
            if gp.buttonX.isPressed { mask |= Bit.square.rawValue }
            if gp.buttonY.isPressed { mask |= Bit.triangle.rawValue }
        } else {
            // Swapped AB/XY layout (B=✕, A=◯, Y=□, X=△)
            if gp.buttonB.isPressed { mask |= Bit.cross.rawValue }
            if gp.buttonA.isPressed { mask |= Bit.circle.rawValue }
            if gp.buttonY.isPressed { mask |= Bit.square.rawValue }
            if gp.buttonX.isPressed { mask |= Bit.triangle.rawValue }
        }

        // Shoulders & Stick clicks
        if gp.leftShoulder.isPressed { mask |= Bit.l1.rawValue }
        if gp.rightShoulder.isPressed { mask |= Bit.r1.rawValue }
        let l3Down = gp.leftThumbstickButton?.isPressed == true
        let r3Down = gp.rightThumbstickButton?.isPressed == true
        if l3Down { mask |= Bit.l3.rawValue }
        if r3Down { mask |= Bit.r3.rawValue }

        // L3 + R3 simultaneous combo -> PS button when enabled
        if psButtonMode == .l3r3 && l3Down && r3Down {
            mask |= Bit.ps.rawValue
            mask &= ~(Bit.l3.rawValue | Bit.r3.rawValue)
        }

        // D-Pad
        if gp.dpad.up.isPressed { mask |= Bit.dpadUp.rawValue }
        if gp.dpad.down.isPressed { mask |= Bit.dpadDown.rawValue }
        if gp.dpad.left.isPressed { mask |= Bit.dpadLeft.rawValue }
        if gp.dpad.right.isPressed { mask |= Bit.dpadRight.rawValue }

        // Vader 4 Pro Screenshot / Share (📷) button -> PS button (replaces HOME which triggers iOS Safari)
        if now < shareLatchedUntil ||
           pad.physicalInputProfile.buttons[GCInputButtonShare]?.isPressed == true ||
           pad.physicalInputProfile.buttons["Button Share"]?.isPressed == true {
            mask |= Bit.ps.rawValue
        }

        // Hardware Home button if ever delivered by iOS
        if homeIsHeld ||
           now < homeLatchedUntil ||
           gp.buttonHome?.isPressed == true ||
           pad.physicalInputProfile.buttons[GCInputButtonHome]?.isPressed == true {
            mask |= Bit.ps.rawValue
        }

        // Select/View (buttonOptions) & Menu/Start (buttonMenu) handling
        let viewPressed = gp.buttonOptions?.isPressed == true
        let menuPressed = gp.buttonMenu.isPressed

        // Optional screen-translate shortcut (L1 + Options or R1 + Options) — suppresses Options so PS4 pause menu never flickers
        let translateComboDown: Bool
        switch screenTranslateShortcut {
        case .l1Options: translateComboDown = gp.leftShoulder.isPressed && menuPressed
        case .r1Options: translateComboDown = gp.rightShoulder.isPressed && menuPressed
        case .disabled: translateComboDown = false
        }
        if translateComboDown {
            suppressOptionsForPress = true
            suppressOptionsUntil = max(suppressOptionsUntil, now + 0.35)
            if !translateComboHeld && (now - lastTranslateTriggerAt) >= 0.60 {
                translateComboHeld = true
                lastTranslateTriggerAt = now
                DispatchQueue.main.async { [weak self] in
                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                    self?.onScreenTranslateShortcut?()
                }
            }
            if screenTranslateShortcut == .l1Options { mask &= ~Bit.l1.rawValue }
            if screenTranslateShortcut == .r1Options { mask &= ~Bit.r1.rawValue }
        } else if !menuPressed {
            translateComboHeld = false
            suppressOptionsForPress = false
        }

        if viewPressed && menuPressed {
            selectComboUsed = true
            mask |= Bit.ps.rawValue
        } else {
            if menuPressed && !translateComboDown && !suppressOptionsForPress && now >= suppressOptionsUntil {
                mask |= Bit.options.rawValue
            }

            switch psButtonMode {
            case .selectDirect:
                if viewPressed {
                    mask |= Bit.ps.rawValue
                }

            case .l3r3:
                if viewPressed {
                    if viewMapsToTouchpad {
                        mask |= Bit.touchpad.rawValue
                        out.touchActive = true
                        if gp.dpad.left.isPressed { out.tx = 420 }
                        else if gp.dpad.right.isPressed { out.tx = 1500 }
                        else { out.tx = 960 }
                        out.ty = 470
                    } else {
                        mask |= Bit.share.rawValue
                    }
                }

            case .holdSelect:
                if viewPressed {
                    if gp.dpad.left.isPressed || gp.dpad.right.isPressed {
                        selectComboUsed = true
                        if viewMapsToTouchpad {
                            mask |= Bit.touchpad.rawValue
                            out.touchActive = true
                            out.tx = gp.dpad.left.isPressed ? 420 : 1500
                            out.ty = 470
                        }
                    } else {
                        if selectDownAt == nil {
                            selectDownAt = now
                            selectTriggeredPS = false
                            selectComboUsed = false
                        }
                        if !selectComboUsed && (now - (selectDownAt ?? now)) >= 0.40 {
                            if !selectTriggeredPS {
                                selectTriggeredPS = true
                                selectPSMinUntil = now + 0.18
                                UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                            }
                            mask |= Bit.ps.rawValue
                        }
                    }
                } else if let downAt = selectDownAt {
                    if !selectTriggeredPS && !selectComboUsed && (now - downAt) < 0.40 {
                        touchpadTapUntil = now + 0.15
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.16) { [weak self] in
                            self?.updateLivePreview()
                        }
                    }
                    selectDownAt = nil
                    selectTriggeredPS = false
                    selectComboUsed = false
                }
            }
        }

        if now < selectPSMinUntil {
            mask |= Bit.ps.rawValue
        }
        if now < touchpadTapUntil {
            if viewMapsToTouchpad {
                mask |= Bit.touchpad.rawValue
                out.touchActive = true
                out.tx = 960
                out.ty = 470
            } else {
                mask |= Bit.share.rawValue
            }
        }

        // DualShock 4 / DualSense native touchpad support if used
        if let ds4 = gp as? GCDualShockGamepad, ds4.touchpadButton.isPressed {
            mask |= Bit.touchpad.rawValue
            out.touchActive = true
        } else if let ds5 = gp as? GCDualSenseGamepad, ds5.touchpadButton.isPressed {
            mask |= Bit.touchpad.rawValue
            out.touchActive = true
        }

        out.buttons = mask
        out.l2 = UInt8(max(0, min(255, Int(gp.leftTrigger.value * 255.0))))
        out.r2 = UInt8(max(0, min(255, Int(gp.rightTrigger.value * 255.0))))

        // Note: GCController Y-axis is +1 = UP, PS4 Chiaki Y-axis is -32767 = UP (invert Y)
        out.lx = toI16(applyDeadzone(gp.leftThumbstick.xAxis.value))
        out.ly = toI16(-applyDeadzone(gp.leftThumbstick.yAxis.value))
        out.rx = toI16(applyDeadzone(gp.rightThumbstick.xAxis.value))
        out.ry = toI16(-applyDeadzone(gp.rightThumbstick.yAxis.value))
        return out
    }
}
