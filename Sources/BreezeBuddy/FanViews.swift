import AppKit
import SwiftUI

private enum FanPalette {
    static let mint = Color(red: 0.48, green: 0.52, blue: 0.55)
    static let mintDeep = Color(red: 0.28, green: 0.31, blue: 0.33)
    static let warmWhite = Color(red: 0.97, green: 0.97, blue: 0.96)
}

struct FanPetView: View {
    @ObservedObject var state: FanState
    let onToggleControls: () -> Void
    let onDrag: (CGSize) -> Void
    let onDragEnded: (CGSize) -> Void
    let onMagnify: (CGFloat) -> Void
    let onQuit: () -> Void

    @State private var isHovering = false
    @State private var hudText: String?
    @State private var hudTask: DispatchWorkItem?

    var body: some View {
        ZStack {
            FanSceneView(state: state)
                .scaleEffect(isHovering ? 1.008 : 1)
                .animation(.easeOut(duration: 0.14), value: isHovering)

            VStack(spacing: 0) {
                if isHovering || hudText != nil {
                    statusHUD
                        .transition(.opacity.combined(with: .scale(scale: 0.94)))
                }
                Spacer()
            }
            .padding(.top, 6)

            PetInteractionSurface(
                onClick: onToggleControls,
                onRightClick: onToggleControls,
                onDrag: onDrag,
                onDragEnded: onDragEnded,
                onMagnify: onMagnify,
                onScroll: adjustLevel(with:),
                onHover: { hovering in
                    withAnimation(.easeOut(duration: 0.14)) {
                        isHovering = hovering
                    }
                }
            )
        }
        .frame(width: 248, height: 306)
        .scaleEffect(CGFloat(state.petScale))
        .frame(
            width: 248 * CGFloat(state.petScale),
            height: 306 * CGFloat(state.petScale)
        )
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(
            "小风扇，\(state.isOn ? "已开启" : "已关闭")，\(state.level)档"
        )
        .accessibilityHint("单击打开控制面板，拖动可移动，滚动可调档，双指捏合可缩放")
    }

    private var statusHUD: some View {
        HStack(spacing: 7) {
            Circle()
                .fill(state.isOn ? FanPalette.mint : Color.secondary.opacity(0.6))
                .frame(width: 7, height: 7)
                .shadow(color: state.isOn ? FanPalette.mint.opacity(0.8) : .clear, radius: 4)

            Text(hudText ?? (state.isOn ? "\(state.level) 档 · \(state.levelDescription)" : "风扇已关闭"))
                .font(.system(size: 12, weight: .semibold, design: .rounded))
                .foregroundStyle(.primary)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 7)
        .background(
            Capsule()
                .fill(.ultraThickMaterial)
                .shadow(color: .black.opacity(0.16), radius: 10, y: 4)
        )
        .overlay(
            Capsule()
                .strokeBorder(Color.white.opacity(0.18), lineWidth: 0.5)
        )
    }

    private func adjustLevel(with delta: CGFloat) {
        guard abs(delta) > 0.1 else { return }
        let next = delta > 0 ? min(state.level + 1, 3) : max(state.level - 1, 1)
        state.setLevel(next)
        showHUD("风速 \(next) · \(Int(state.speed * 100))%")
    }

    private func showHUD(_ text: String) {
        hudTask?.cancel()
        hudText = text
        let task = DispatchWorkItem {
            withAnimation(.easeOut(duration: 0.16)) {
                hudText = nil
            }
        }
        hudTask = task
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.25, execute: task)
    }
}

private struct PetInteractionSurface: NSViewRepresentable {
    let onClick: () -> Void
    let onRightClick: () -> Void
    let onDrag: (CGSize) -> Void
    let onDragEnded: (CGSize) -> Void
    let onMagnify: (CGFloat) -> Void
    let onScroll: (CGFloat) -> Void
    let onHover: (Bool) -> Void

    func makeNSView(context: Context) -> PetInteractionView {
        let view = PetInteractionView()
        update(view)
        return view
    }

    func updateNSView(_ nsView: PetInteractionView, context: Context) {
        update(nsView)
    }

    private func update(_ view: PetInteractionView) {
        view.onClick = onClick
        view.onRightClick = onRightClick
        view.onDrag = onDrag
        view.onDragEnded = onDragEnded
        view.onMagnify = onMagnify
        view.onScroll = onScroll
        view.onHover = onHover
    }
}

private final class PetInteractionView: NSView {
    var onClick: (() -> Void)?
    var onRightClick: (() -> Void)?
    var onDrag: ((CGSize) -> Void)?
    var onDragEnded: ((CGSize) -> Void)?
    var onMagnify: ((CGFloat) -> Void)?
    var onScroll: ((CGFloat) -> Void)?
    var onHover: ((Bool) -> Void)?

    private var downPoint: NSPoint?
    private var didDrag = false
    private var tracking: NSTrackingArea?

    override var acceptsFirstResponder: Bool { false }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let tracking { removeTrackingArea(tracking) }
        let options: NSTrackingArea.Options = [
            .mouseEnteredAndExited,
            .activeAlways,
            .inVisibleRect,
            .cursorUpdate
        ]
        let area = NSTrackingArea(rect: bounds, options: options, owner: self, userInfo: nil)
        addTrackingArea(area)
        tracking = area
    }

    override func mouseEntered(with event: NSEvent) {
        onHover?(true)
        NSCursor.openHand.set()
    }

    override func mouseExited(with event: NSEvent) {
        onHover?(false)
        NSCursor.arrow.set()
    }

    override func cursorUpdate(with event: NSEvent) {
        (didDrag ? NSCursor.closedHand : NSCursor.openHand).set()
    }

    override func mouseDown(with event: NSEvent) {
        downPoint = NSEvent.mouseLocation
        didDrag = false
        NSCursor.closedHand.set()
    }

    override func mouseDragged(with event: NSEvent) {
        guard let downPoint else { return }
        let current = NSEvent.mouseLocation
        let translation = CGSize(
            width: current.x - downPoint.x,
            height: current.y - downPoint.y
        )
        if !didDrag, hypot(translation.width, translation.height) > 4 {
            didDrag = true
        }
        if didDrag { onDrag?(translation) }
    }

    override func mouseUp(with event: NSEvent) {
        guard let downPoint else {
            onClick?()
            return
        }
        let current = NSEvent.mouseLocation
        let translation = CGSize(
            width: current.x - downPoint.x,
            height: current.y - downPoint.y
        )
        if didDrag {
            onDragEnded?(translation)
        } else {
            onClick?()
        }
        self.downPoint = nil
        didDrag = false
        NSCursor.openHand.set()
    }

    override func rightMouseUp(with event: NSEvent) {
        onRightClick?()
    }

    override func scrollWheel(with event: NSEvent) {
        guard abs(event.scrollingDeltaY) > 0.2 else { return }
        onScroll?(event.scrollingDeltaY)
    }

    override func magnify(with event: NSEvent) {
        onMagnify?(event.magnification)
    }
}

struct ControlPanelView: View {
    @ObservedObject var state: FanState
    let onClose: () -> Void
    let onResetPosition: () -> Void
    let onQuit: () -> Void

    var body: some View {
        VStack(spacing: 12) {
            header
            powerCard
            airflowCard
            oscillationCard
            footer
        }
        .padding(18)
        .frame(width: 356)
        .background(PanelVisualEffect())
        .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .strokeBorder(Color.white.opacity(0.16), lineWidth: 0.7)
        )
        .shadow(color: .black.opacity(0.28), radius: 28, y: 14)
        .padding(24)
        .fixedSize()
    }

    private var header: some View {
        HStack(spacing: 11) {
            ZStack {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [FanPalette.mint, FanPalette.mintDeep],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                Image(systemName: "fanblades.fill")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(.white)
                    .rotationEffect(.degrees(state.isOn ? -18 : 0))
            }
            .frame(width: 40, height: 40)
            .shadow(color: FanPalette.mint.opacity(0.28), radius: 9, y: 4)

            VStack(alignment: .leading, spacing: 2) {
                Text("小风扇")
                    .font(.system(size: 17, weight: .bold, design: .rounded))
                Text(state.isOn ? "\(state.level) 档 · \(state.levelDescription)" : "休息中")
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(.secondary)
            }

            Spacer()

            Button(action: onClose) {
                Image(systemName: "xmark")
                    .font(.system(size: 11, weight: .bold))
                    .frame(width: 28, height: 28)
                    .background(Circle().fill(Color.primary.opacity(0.07)))
            }
            .buttonStyle(.plain)
            .help("关闭控制面板")
            .accessibilityLabel("关闭控制面板")
        }
    }

    private var powerCard: some View {
        card {
            HStack(spacing: 14) {
                Button(action: state.togglePower) {
                    ZStack {
                        Circle()
                            .fill(
                                state.isOn
                                    ? FanPalette.mint
                                    : Color.secondary.opacity(0.16)
                            )
                        Image(systemName: "power")
                            .font(.system(size: 20, weight: .semibold))
                            .foregroundStyle(state.isOn ? .white : .secondary)
                    }
                    .frame(width: 48, height: 48)
                    .shadow(
                        color: state.isOn ? FanPalette.mint.opacity(0.35) : .clear,
                        radius: 10,
                        y: 5
                    )
                }
                .buttonStyle(PressScaleButtonStyle())
                .accessibilityLabel(state.isOn ? "关闭风扇" : "开启风扇")

                VStack(alignment: .leading, spacing: 3) {
                    Text(state.isOn ? "清风正在吹" : "风扇已关闭")
                        .font(.system(size: 15, weight: .semibold))
                    Text(state.isOn ? "\(state.level) 档运行中" : "设置会为你保留")
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Toggle("", isOn: $state.isOn)
                    .toggleStyle(.switch)
                    .labelsHidden()
            }
        }
    }

    private var airflowCard: some View {
        card {
            VStack(spacing: 12) {
                sectionHeader(
                    title: "风力",
                    symbol: "wind",
                    value: "\(state.level) 档"
                )

                HStack(spacing: 7) {
                    ForEach(1 ... 3, id: \.self) { level in
                        Button {
                            state.setLevel(level)
                        } label: {
                            Text(["低", "中", "高"][level - 1])
                                .font(.system(size: 13, weight: .bold, design: .rounded))
                                .frame(maxWidth: .infinity)
                                .frame(height: 30)
                                .foregroundStyle(state.level == level ? .white : .primary)
                                .background(
                                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                                        .fill(
                                            state.level == level
                                                ? FanPalette.mint
                                                : Color.primary.opacity(0.065)
                                        )
                                )
                        }
                        .buttonStyle(PressScaleButtonStyle(scale: 0.95))
                        .accessibilityLabel("\(level)档")
                    }
                }
            }
        }
    }

    private var oscillationCard: some View {
        card {
            VStack(spacing: 13) {
                HStack {
                    sectionHeader(
                        title: "左右摇头",
                        symbol: "arrow.left.and.right",
                        value: state.oscillates ? "开启" : "关闭"
                    )
                    Toggle("", isOn: $state.oscillates)
                        .toggleStyle(.switch)
                        .labelsHidden()
                }

                Divider()
                    .opacity(0.45)

                HStack {
                    sectionHeader(
                        title: "风扇白噪音",
                        symbol: state.soundEnabled ? "speaker.wave.2.fill" : "speaker.slash.fill",
                        value: state.soundEnabled ? "开启" : "关闭"
                    )
                    Toggle("", isOn: $state.soundEnabled)
                        .toggleStyle(.switch)
                        .labelsHidden()
                }

                Divider()
                    .opacity(0.45)

                HStack {
                    sectionHeader(
                        title: "30 分钟定时",
                        symbol: "timer",
                        value: state.remainingSeconds > 0 ? state.timerLabel : "关闭"
                    )
                    Toggle("", isOn: fixedTimerBinding)
                        .toggleStyle(.switch)
                        .labelsHidden()
                }
            }
        }
    }

    private var footer: some View {
        HStack(spacing: 8) {
            Button(action: onResetPosition) {
                Label("回到右下角", systemImage: "arrow.down.right.and.arrow.up.left")
                    .frame(maxWidth: .infinity)
            }
            Button(role: .destructive, action: onQuit) {
                Label("退出", systemImage: "xmark.circle")
                    .frame(maxWidth: .infinity)
            }
        }
        .controlSize(.small)
    }

    @ViewBuilder
    private func card<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        content()
            .padding(13)
            .background(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(Color.primary.opacity(0.055))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .strokeBorder(Color.white.opacity(0.08), lineWidth: 0.5)
            )
    }

    private func sectionHeader(title: String, symbol: String, value: String) -> some View {
        HStack(spacing: 7) {
            Image(systemName: symbol)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(FanPalette.mintDeep)
                .frame(width: 16)
            Text(title)
                .font(.system(size: 13.5, weight: .semibold))
            Spacer()
            Text(value)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
    }

    private var fixedTimerBinding: Binding<Bool> {
        Binding(
            get: { state.remainingSeconds > 0 },
            set: { enabled in
                state.scheduleStop(afterMinutes: enabled ? 30 : nil)
            }
        )
    }
}

private struct PanelVisualEffect: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = .hudWindow
        view.blendingMode = .behindWindow
        view.state = .active
        return view
    }

    func updateNSView(_ nsView: NSVisualEffectView, context: Context) {
        nsView.material = NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency
            ? .contentBackground
            : .hudWindow
    }
}

private struct PressScaleButtonStyle: ButtonStyle {
    var scale: CGFloat = 0.94

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? scale : 1)
            .animation(.easeOut(duration: 0.10), value: configuration.isPressed)
    }
}
