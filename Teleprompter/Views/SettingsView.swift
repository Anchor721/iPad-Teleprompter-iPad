import SwiftUI

@MainActor
struct SettingsView: View {
    @Environment(\.dismiss) private var dismiss

    @AppStorage(SettingsKeys.fontSize) private var fontSize: Double = SettingsKeys.defaultFontSize
    @AppStorage(SettingsKeys.speed) private var speed: Double = SettingsKeys.defaultSpeed
    @AppStorage(SettingsKeys.mirrorHorizontal) private var mirrorHorizontal = false
    @AppStorage(SettingsKeys.mirrorVertical) private var mirrorVertical = false
    @AppStorage(SettingsKeys.countdown) private var countdown = true
    @AppStorage(SettingsKeys.alignment) private var alignmentRaw = TextAlignmentOption.center.rawValue

    var body: some View {
        NavigationView {
            Form {
                Section {
                    sliderRow(
                        title: "滚动速度",
                        value: $speed,
                        range: SettingsKeys.minSpeed...SettingsKeys.maxSpeed,
                        step: 1,
                        suffix: "点/秒"
                    )
                    Toggle("开始前 3 秒倒计时", isOn: $countdown)
                } header: {
                    Text("滚动")
                } footer: {
                    Text("数值越大滚动越快；字号调大后可以适当调快速度。")
                }

                Section {
                    sliderRow(
                        title: "字号",
                        value: $fontSize,
                        range: SettingsKeys.minFontSize...SettingsKeys.maxFontSize,
                        step: 2,
                        suffix: "pt"
                    )
                    Picker("对齐方式", selection: $alignmentRaw) {
                        ForEach(TextAlignmentOption.allCases) { option in
                            Text(option.label).tag(option.rawValue)
                        }
                    }
                } header: {
                    Text("文字")
                }

                Section {
                    Toggle("左右镜像", isOn: $mirrorHorizontal)
                    Toggle("上下镜像", isOn: $mirrorVertical)
                } header: {
                    Text("镜像")
                } footer: {
                    Text("搭配提词器玻璃或分光镜时，通常开启「左右镜像」。")
                }

                Section {
                    remoteHelp
                } header: {
                    Text("蓝牙遥控器 / 手柄")
                } footer: {
                    Text("先把遥控器在系统「设置 → 蓝牙」里连上，再进入提词界面。")
                }

                Section {
                    Text("所有设置会自动保存，并应用到每一份稿件。")
                        .font(.footnote)
                        .foregroundColor(.secondary)
                }
            }
            .navigationTitle("提词设置")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { dismiss() }
                }
            }
        }
        .navigationViewStyle(.stack)
    }

    private func sliderRow(
        title: String,
        value: Binding<Double>,
        range: ClosedRange<Double>,
        step: Double,
        suffix: String
    ) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(title)
                Spacer()
                Text("\(Int(value.wrappedValue)) \(suffix)")
                    .foregroundColor(.secondary)
                    .monospacedDigit()
            }
            Slider(value: value, in: range, step: step)
        }
        .padding(.vertical, 2)
    }

    private var remoteHelp: some View {
        VStack(alignment: .leading, spacing: 10) {
            helpLine(
                "键盘 / 翻页笔 / iCade",
                "空格或回车播放暂停；↑↓ 调速；←→ 跳一行；PageUp / PageDown 翻页；Home 回开头；Esc 退出。"
            )
            helpLine(
                "手柄（MFi）",
                "Y 快进（加速）、A 快退（减速）、X 向前翻页、B 向后翻页；十字键或左摇杆上下调速、左右翻页；LB / Menu 播放暂停；RB / Options 显示控制栏。"
            )
            helpLine(
                "MOCUTE-052F 连接",
                "侧面开关拨到 GAME，关机后按住 X 再按电源开机（屏幕显示 MOCUTE-052F-iOS-X），再在 iPad 蓝牙里重新配对。"
            )
            Text("注意：KEY 键盘模式下 A / Y / X / B 是系统音量键，App 无法识别；请使用上面的 MFi（iOS-X）模式。")
                .font(.caption)
                .foregroundColor(.secondary)
        }
        .padding(.vertical, 4)
    }

    private func helpLine(_ title: String, _ body: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.caption.weight(.semibold))
                .foregroundColor(.secondary)
            Text(body)
                .font(.subheadline)
        }
    }
}
