import Combine
import Foundation
import GameController

/// 监听蓝牙游戏手柄（MOCUTE-052F 的苹果 MFi 模式、MFi / Xbox / PlayStation 等），
/// 把按键转换成提词器操作。
///
/// MOCUTE-052F 进入 MFi 模式的方法（见说明书）：侧面开关拨到 GAME，
/// 关机后按住 X 键再按电源键开机，屏幕显示 MOCUTE-052F-iOS-X 后在 iPad 蓝牙里配对。
final class RemoteController: ObservableObject {
    let commands = PassthroughSubject<RemoteCommand, Never>()

    private var observers: [NSObjectProtocol] = []
    private var stickDirection = 0
    private var lastStickCommand = Date.distantPast

    init() {
        let center = NotificationCenter.default
        observers.append(center.addObserver(
            forName: .GCControllerDidConnect,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            guard let controller = notification.object as? GCController else { return }
            self?.configure(controller)
        })

        for controller in GCController.controllers() {
            configure(controller)
        }
    }

    deinit {
        observers.forEach { NotificationCenter.default.removeObserver($0) }
    }

    private func send(_ command: RemoteCommand) {
        DispatchQueue.main.async { [weak self] in
            self?.commands.send(command)
        }
    }

    private func configure(_ controller: GCController) {
        if let pad = controller.extendedGamepad {
            bind(pad)
        } else if let pad = controller.gamepad {
            bind(pad)
        } else if let pad = controller.microGamepad {
            bind(pad)
        }
    }

    // MARK: - 扩展手柄（MOCUTE-052F 的 MFi 模式通常走这里）

    private func bind(_ pad: GCExtendedGamepad) {
        // 按要求：Y 快进（加速）、A 快退（减速）、X 向前翻页、B 向后翻页
        bind(pad.buttonY, to: .speedUp)
        bind(pad.buttonA, to: .speedDown)
        bind(pad.buttonX, to: .pageForward)
        bind(pad.buttonB, to: .pageBackward)
        // L1 / R1 播放暂停、显示控制栏；Menu / Options 同样处理
        bind(pad.leftShoulder, to: .togglePlay)
        bind(pad.rightShoulder, to: .toggleControls)
        bind(pad.buttonMenu, to: .togglePlay)
        bind(pad.buttonOptions, to: .toggleControls)
        // 十字键 / 左摇杆：上下调速，左右翻页
        bind(pad.dpad.up, to: .speedUp)
        bind(pad.dpad.down, to: .speedDown)
        bind(pad.dpad.left, to: .pageBackward)
        bind(pad.dpad.right, to: .pageForward)
        pad.leftThumbstick.valueChangedHandler = { [weak self] _, x, y in
            self?.handleThumbstick(x: x, y: y)
        }
    }

    // MARK: - 基础手柄 / 简化手柄

    private func bind(_ pad: GCGamepad) {
        bind(pad.buttonY, to: .speedUp)
        bind(pad.buttonA, to: .speedDown)
        bind(pad.buttonX, to: .pageForward)
        bind(pad.buttonB, to: .pageBackward)
        bind(pad.leftShoulder, to: .togglePlay)
        bind(pad.rightShoulder, to: .toggleControls)
        bind(pad.dpad.up, to: .speedUp)
        bind(pad.dpad.down, to: .speedDown)
        bind(pad.dpad.left, to: .pageBackward)
        bind(pad.dpad.right, to: .pageForward)
    }

    private func bind(_ pad: GCMicroGamepad) {
        bind(pad.buttonA, to: .togglePlay)
        bind(pad.buttonX, to: .restart)
        bind(pad.dpad.up, to: .speedUp)
        bind(pad.dpad.down, to: .speedDown)
        bind(pad.dpad.left, to: .pageBackward)
        bind(pad.dpad.right, to: .pageForward)
    }

    /// 参数是可选类型：buttonOptions 在部分手柄上为 nil，直接传也不会编译报错。
    private func bind(_ button: GCControllerButtonInput?, to command: RemoteCommand) {
        button?.pressedChangedHandler = { [weak self] _, _, pressed in
            guard pressed else { return }
            self?.send(command)
        }
    }

    /// 左摇杆：上下调速，左右翻页，按住时约每 0.2 秒重复一次。
    private func handleThumbstick(x: Float, y: Float) {
        let direction: Int
        if abs(x) > abs(y) {
            direction = x > 0.6 ? 4 : (x < -0.6 ? 3 : 0)
        } else {
            direction = y > 0.6 ? 2 : (y < -0.6 ? 1 : 0)
        }
        DispatchQueue.main.async { [weak self] in
            self?.applyStickDirection(direction)
        }
    }

    private func applyStickDirection(_ direction: Int) {
        if direction == 0 {
            stickDirection = 0
            return
        }
        let now = Date()
        if direction == stickDirection, now.timeIntervalSince(lastStickCommand) < 0.2 {
            return
        }
        stickDirection = direction
        lastStickCommand = now
        let command: RemoteCommand
        switch direction {
        case 1: command = .speedUp
        case 2: command = .speedDown
        case 3: command = .pageBackward
        default: command = .pageForward
        }
        commands.send(command)
    }
}
