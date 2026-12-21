import SwiftUI
import UIKit
import Combine

@MainActor
struct PrompterView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass

    let title: String
    let text: String

    @AppStorage(SettingsKeys.fontSize) private var fontSize: Double = SettingsKeys.defaultFontSize
    @AppStorage(SettingsKeys.speed) private var speed: Double = SettingsKeys.defaultSpeed
    @AppStorage(SettingsKeys.mirrorHorizontal) private var mirrorHorizontal = false
    @AppStorage(SettingsKeys.mirrorVertical) private var mirrorVertical = false
    @AppStorage(SettingsKeys.countdown) private var countdownEnabled = true
    @AppStorage(SettingsKeys.alignment) private var alignmentRaw = TextAlignmentOption.center.rawValue

    @State private var offset: CGFloat = 0
    @State private var contentHeight: CGFloat = 0
    @State private var viewportHeight: CGFloat = 0
    @State private var isPlaying = false
    @State private var controlsVisible = true
    @State private var countdown: Int?
    @State private var lastTick: Date?
    @State private var hideTask: Task<Void, Never>?
    @State private var countdownTask: Task<Void, Never>?
    @GestureState private var dragTranslation: CGFloat = 0
    @StateObject private var remote = RemoteController()

    private let timer = Timer.publish(every: 1.0 / 60.0, on: .main, in: .common).autoconnect()

    private var alignment: TextAlignmentOption {
        TextAlignmentOption(rawValue: alignmentRaw) ?? .center
    }

    private var maxOffset: CGFloat {
        max(0, contentHeight)
    }

    /// 拖动时用 @GestureState 叠加位移，手势被系统取消时会自动回弹，不会留下脏状态。
    private var displayedOffset: CGFloat {
        min(max(offset - dragTranslation, 0), maxOffset)
    }

    private var progress: CGFloat {
        guard maxOffset > 0 else { return 0 }
        return min(max(displayedOffset / maxOffset, 0), 1)
    }

    var body: some View {
        ZStack {
            GeometryReader { geo in
                ZStack {
                    Color.black

                    scrollLayer(size: geo.size)
                        .scaleEffect(
                            x: mirrorHorizontal ? -1 : 1,
                            y: mirrorVertical ? -1 : 1
                        )
                }
                .frame(width: geo.size.width, height: geo.size.height)
                .contentShape(Rectangle())
                .onTapGesture {
                    toggleControls()
                }
                .gesture(dragGesture)
                .onAppear {
                    viewportHeight = geo.size.height
                }
                .onChange(of: geo.size.height) { newHeight in
                    viewportHeight = newHeight
                }
            }
            .ignoresSafeArea()

            if controlsVisible {
                controlsOverlay
                    .transition(.opacity)
            }

            if let countdown {
                countdownOverlay(countdown)
            }
        }
        .background(Color.black.ignoresSafeArea())
        .statusBarHidden(true)
        .animation(.easeInOut(duration: 0.2), value: controlsVisible)
        .onAppear {
            UIApplication.shared.isIdleTimerDisabled = true
            scheduleHide()
        }
        .onDisappear {
            UIApplication.shared.isIdleTimerDisabled = false
            hideTask?.cancel()
            countdownTask?.cancel()
        }
        .onReceive(timer) { now in
            tick(now)
        }
        .onReceive(remote.commands) { command in
            handleRemote(command)
        }
        .onChange(of: speed) { _ in
            scheduleHide()
        }
        .onChange(of: fontSize) { _ in
            scheduleHide()
        }
        .onChange(of: scenePhase) { phase in
            UIApplication.shared.isIdleTimerDisabled = (phase == .active)
        }
        .overlay(
            RemoteKeyView { command in
                handleRemote(command)
            }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        )
    }

    // MARK: - 滚动文字层

    private func scrollLayer(size: CGSize) -> some View {
        let textWidth = max(0, size.width - 80)

        return VStack(spacing: 0) {
            Color.clear
                .frame(height: size.height * 0.42)

            Text(text)
                .font(.system(size: fontSize, weight: .semibold, design: .rounded))
                .foregroundColor(.white)
                .multilineTextAlignment(alignment.textAlignment)
                .lineSpacing(fontSize * 0.28)
                // 固定文字宽度、让 Text 按自身内容撑满高度。
                // 低版本 iOS 上 VStack 的剩余高度可能为 0，文字会被压成一行。
                .frame(width: textWidth, alignment: alignment.frameAlignment)
                .fixedSize(horizontal: false, vertical: true)
                .background(
                    GeometryReader { proxy in
                        Color.clear.preference(key: ContentHeightKey.self, value: proxy.size.height)
                    }
                )

            Color.clear
                .frame(height: size.height * 0.58)
        }
        .frame(width: size.width)
        .fixedSize(horizontal: false, vertical: true)
        .offset(y: -displayedOffset)
        .frame(width: size.width, height: size.height, alignment: .top)
        .clipped()
        .onPreferenceChange(ContentHeightKey.self) { newHeight in
            Task { @MainActor in
                handleContentHeight(newHeight)
            }
        }
    }

    private func handleContentHeight(_ height: CGFloat) {
        guard abs(height - contentHeight) > 0.5 else { return }
        let oldHeight = contentHeight
        contentHeight = height
        // 字号变化或旋转会让文字高度改变：按进度比例换算，保留当前阅读位置。
        if oldHeight > 0 {
            let ratio = min(max(offset / oldHeight, 0), 1)
            offset = min(max(height * ratio, 0), max(0, height))
        } else {
            offset = 0
        }
    }

    // MARK: - 播放控制

    private func tick(_ now: Date) {
        guard isPlaying, countdown == nil else { return }
        let delta = lastTick.map { now.timeIntervalSince($0) } ?? 0
        lastTick = now
        guard delta > 0 else { return }
        let step = CGFloat(min(max(delta, 0), 0.1)) * CGFloat(speed)
        guard step > 0 else { return }
        let next = offset + step
        if next >= maxOffset {
            offset = maxOffset
            pause()
        } else {
            offset = next
        }
    }

    private func play() {
        guard maxOffset > 0 else { return }
        if offset >= maxOffset - 0.5 {
            offset = 0
        }
        if countdownEnabled && offset <= 0.5 && countdown == nil {
            startCountdown()
        } else {
            lastTick = nil
            isPlaying = true
            scheduleHide()
        }
    }

    private func pause() {
        isPlaying = false
        countdownTask?.cancel()
        countdownTask = nil
        countdown = nil
        hideTask?.cancel()
        lastTick = nil
        showControls()
    }

    private func startCountdown() {
        countdownTask?.cancel()
        countdown = 3
        countdownTask = Task { @MainActor in
            for value in [2, 1] {
                try? await Task.sleep(nanoseconds: 1_000_000_000)
                guard !Task.isCancelled else { return }
                countdown = value
            }
            try? await Task.sleep(nanoseconds: 1_000_000_000)
            guard !Task.isCancelled else { return }
            countdown = nil
            lastTick = nil
            isPlaying = true
            scheduleHide()
        }
    }

    private func restart() {
        pause()
        offset = 0
    }

    private func scheduleHide() {
        hideTask?.cancel()
        guard isPlaying else { return }
        hideTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 3_500_000_000)
            guard !Task.isCancelled else { return }
            if isPlaying {
                controlsVisible = false
            }
        }
    }

    private func showControls() {
        controlsVisible = true
        scheduleHide()
    }

    private func toggleControls() {
        if controlsVisible {
            controlsVisible = false
            hideTask?.cancel()
        } else {
            showControls()
        }
    }

    // MARK: - 蓝牙遥控 / 键盘 / 手柄

    private var lineStep: CGFloat {
        CGFloat(fontSize) * 1.5
    }

    private var pageStep: CGFloat {
        max(viewportHeight * 0.8, lineStep * 3)
    }

    private func flashControls() {
        controlsVisible = true
        scheduleHide()
    }

    private func handleRemote(_ command: RemoteCommand) {
        switch command {
        case .togglePlay:
            if isPlaying || countdown != nil {
                pause()
            } else {
                play()
            }
        case .speedUp:
            speed = min(SettingsKeys.maxSpeed, speed + 5)
            flashControls()
        case .speedDown:
            speed = max(SettingsKeys.minSpeed, speed - 5)
            flashControls()
        case .seekBackward:
            offset = max(0, offset - lineStep)
            flashControls()
        case .seekForward:
            offset = min(maxOffset, offset + lineStep)
            flashControls()
        case .pageBackward:
            offset = max(0, offset - pageStep)
            flashControls()
        case .pageForward:
            offset = min(maxOffset, offset + pageStep)
            flashControls()
        case .restart:
            restart()
        case .jumpToEnd:
            pause()
            offset = maxOffset
            flashControls()
        case .toggleControls:
            toggleControls()
        case .exit:
            pause()
            dismiss()
        }
    }

    private var dragGesture: some Gesture {
        DragGesture(minimumDistance: 8)
            .updating($dragTranslation) { value, state, _ in
                state = value.translation.height
            }
            .onChanged { _ in
                if isPlaying || countdown != nil {
                    pause()
                }
                hideTask?.cancel()
            }
            .onEnded { value in
                let target = offset - value.translation.height
                offset = min(max(target, 0), maxOffset)
                scheduleHide()
            }
    }

    // MARK: - 控制面板

    private var controlsOverlay: some View {
        VStack(spacing: 14) {
            VStack(spacing: 8) {
                Text(title.isEmpty ? "提词" : title)
                    .font(.footnote.weight(.semibold))
                    .foregroundColor(.white.opacity(0.85))
                    .lineLimit(1)
                progressBar
            }
            .padding(.horizontal, 4)
            .allowsHitTesting(false)

            Spacer(minLength: 0)

            controlPanel
        }
        .padding(.horizontal, 28)
        .padding(.top, 12)
        .padding(.bottom, 20)
    }

    private var progressBar: some View {
        GeometryReader { proxy in
            ZStack(alignment: .leading) {
                Capsule()
                    .fill(Color.white.opacity(0.18))
                Capsule()
                    .fill(Color.accentColor)
                    .frame(width: max(0, proxy.size.width * progress))
            }
        }
        .frame(height: 4)
        .accessibilityElement()
        .accessibilityLabel("提词进度")
        .accessibilityValue("\(Int(progress * 100))%")
    }

    private var controlPanel: some View {
        VStack(spacing: 16) {
            speedRow

            if horizontalSizeClass == .compact {
                compactButtons
            } else {
                wideButtons
            }
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 18)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 26, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 26, style: .continuous)
                .stroke(Color.white.opacity(0.14), lineWidth: 1)
        )
        .foregroundColor(.white)
        .environment(\.colorScheme, .dark)
        .frame(maxWidth: 960)
    }

    private var speedRow: some View {
        HStack(spacing: 12) {
            Image(systemName: "speedometer")
                .font(.system(size: 16, weight: .semibold))
            Text("速度")
                .font(.subheadline)
            Slider(
                value: $speed,
                in: SettingsKeys.minSpeed...SettingsKeys.maxSpeed,
                step: 1
            )
            Text("\(Int(speed))")
                .font(.subheadline.monospacedDigit())
                .frame(width: 40, alignment: .trailing)
        }
    }

    private var wideButtons: some View {
        HStack(spacing: 12) {
            restartButton
            mirrorHButton
            mirrorVButton
            Spacer(minLength: 12)
            fontSizeControls
            Spacer(minLength: 12)
            playPauseButton
            closeButton
        }
    }

    private var compactButtons: some View {
        VStack(spacing: 12) {
            HStack(spacing: 12) {
                restartButton
                mirrorHButton
                mirrorVButton
                Spacer(minLength: 8)
                closeButton
            }
            HStack(spacing: 14) {
                fontSizeControls
                Spacer(minLength: 8)
                playPauseButton
            }
        }
    }

    private var restartButton: some View {
        panelButton(icon: "arrow.counterclockwise", label: "开头") {
            restart()
        }
    }

    private var mirrorHButton: some View {
        panelButton(icon: "arrow.left.and.right", label: "左右翻转", active: mirrorHorizontal) {
            mirrorHorizontal.toggle()
            scheduleHide()
        }
    }

    private var mirrorVButton: some View {
        panelButton(icon: "arrow.up.and.down", label: "上下翻转", active: mirrorVertical) {
            mirrorVertical.toggle()
            scheduleHide()
        }
    }

    private var closeButton: some View {
        panelButton(icon: "xmark", label: "退出") {
            dismiss()
        }
    }

    private func panelButton(
        icon: String,
        label: String,
        active: Bool = false,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            VStack(spacing: 4) {
                Image(systemName: icon)
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundColor(active ? Color.accentColor : Color.white)
                    .frame(width: 42, height: 42)
                    .background(
                        Circle()
                            .fill(active ? Color.accentColor.opacity(0.30) : Color.white.opacity(0.10))
                    )
                    .overlay(
                        Circle()
                            .stroke(active ? Color.accentColor : Color.clear, lineWidth: 1.5)
                    )
                Text(label)
                    .font(.caption2)
                    .foregroundColor(.white.opacity(0.8))
                    .lineLimit(1)
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }

    private var fontSizeControls: some View {
        HStack(spacing: 8) {
            Button {
                fontSize = max(SettingsKeys.minFontSize, fontSize - 4)
                scheduleHide()
            } label: {
                Image(systemName: "minus")
                    .font(.system(size: 14, weight: .bold))
                    .frame(width: 36, height: 36)
                    .background(Color.white.opacity(0.10), in: Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("减小字号")

            VStack(spacing: 2) {
                Text("\(Int(fontSize))")
                    .font(.subheadline.monospacedDigit().weight(.semibold))
                Text("字号")
                    .font(.caption2)
                    .foregroundColor(.white.opacity(0.65))
            }
            .frame(minWidth: 40)

            Button {
                fontSize = min(SettingsKeys.maxFontSize, fontSize + 4)
                scheduleHide()
            } label: {
                Image(systemName: "plus")
                    .font(.system(size: 14, weight: .bold))
                    .frame(width: 36, height: 36)
                    .background(Color.white.opacity(0.10), in: Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("增大字号")
        }
    }

    private var playPauseButton: some View {
        Button {
            if isPlaying || countdown != nil {
                pause()
            } else {
                play()
            }
        } label: {
            Image(systemName: isPlaying || countdown != nil ? "pause.fill" : "play.fill")
                .font(.system(size: 26, weight: .bold))
                .foregroundColor(.black)
                .frame(width: 64, height: 64)
                .background(Color.white, in: Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(isPlaying || countdown != nil ? "暂停" : "开始")
    }

    private func countdownOverlay(_ number: Int) -> some View {
        ZStack {
            Color.black.opacity(0.45)
                .ignoresSafeArea()
            Text("\(number)")
                .font(.system(size: 180, weight: .heavy, design: .rounded))
                .foregroundColor(.white)
                .shadow(color: .black.opacity(0.4), radius: 24, y: 8)
        }
        .allowsHitTesting(false)
        .transition(.opacity)
    }
}

private struct ContentHeightKey: PreferenceKey {
    static let defaultValue: CGFloat = 0

    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = max(value, nextValue())
    }
}
