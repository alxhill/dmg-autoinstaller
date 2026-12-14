import AppKit
import SwiftUI
import UniformTypeIdentifiers

enum ProgressState {
    case hidden
    case indeterminate
    case fraction(Double)
}

@MainActor
final class PanelModel: ObservableObject {
    struct Choice {
        let confirm: String
        let cancel: String?
        let resolve: (Bool) -> Void
    }

    @Published var icon = NSWorkspace.shared.icon(for: .diskImage)
    @Published var title = ""
    @Published var message = ""
    @Published var progress = ProgressState.hidden
    @Published var choice: Choice?
    @Published var toggleTitle: String?
    @Published var toggleValue = false
    var onToggle: ((Bool) -> Void)?
}

struct PanelView: View {
    @ObservedObject var model: PanelModel

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            Image(nsImage: model.icon)
                .resizable()
                .frame(width: 56, height: 56)
            VStack(alignment: .leading, spacing: 8) {
                Text(model.title)
                    .font(.headline)
                if !model.message.isEmpty {
                    Text(model.message)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                switch model.progress {
                case .hidden:
                    EmptyView()
                case .indeterminate:
                    ProgressView().progressViewStyle(.linear)
                case .fraction(let value):
                    ProgressView(value: value)
                }
                if let toggleTitle = model.toggleTitle {
                    Toggle(toggleTitle, isOn: Binding(
                        get: { model.toggleValue },
                        set: { model.toggleValue = $0; model.onToggle?($0) }
                    ))
                    .toggleStyle(.checkbox)
                }
                if let choice = model.choice {
                    HStack {
                        Spacer()
                        if let cancel = choice.cancel {
                            Button(cancel) { choice.resolve(false) }
                                .keyboardShortcut(.cancelAction)
                        }
                        Button(choice.confirm) { choice.resolve(true) }
                            .keyboardShortcut(.defaultAction)
                    }
                    .padding(.top, 4)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(18)
        .frame(width: 400)
        .ignoresSafeArea()
    }
}

/// A floating panel pinned to the top-right of the screen that never steals focus.
@MainActor
final class InstallPanel {
    private let model = PanelModel()
    private lazy var host = NSHostingController(rootView: PanelView(model: model))
    private lazy var window = makeWindow()

    func show(_ title: String, _ message: String = "", icon: NSImage? = nil, progress: ProgressState = .hidden) {
        model.title = title
        model.message = message
        model.progress = progress
        model.choice = nil
        model.toggleTitle = nil
        model.onToggle = nil
        if let icon { model.icon = icon }
        if !window.isVisible {
            window.setContentSize(host.view.fittingSize)
            pinToCorner()
            window.orderFrontRegardless()
        }
    }

    func showToggle(_ title: String, isOn: Bool, onChange: @escaping (Bool) -> Void) {
        model.toggleValue = isOn
        model.toggleTitle = title
        model.onToggle = onChange
    }

    func setProgress(_ fraction: Double) {
        model.progress = .fraction(fraction)
    }

    /// Shows buttons and waits for a click; a timeout resolves to false.
    func ask(_ confirm: String, cancel: String? = nil, timeout: TimeInterval? = nil) async -> Bool {
        await withCheckedContinuation { continuation in
            var resolved = false
            let resolve: @MainActor (Bool) -> Void = { [weak self] answer in
                guard !resolved else { return }
                resolved = true
                self?.model.choice = nil
                continuation.resume(returning: answer)
            }
            model.choice = .init(confirm: confirm, cancel: cancel, resolve: resolve)
            if let timeout {
                Task { @MainActor in
                    try? await Task.sleep(nanoseconds: UInt64(timeout * 1_000_000_000))
                    resolve(false)
                }
            }
        }
    }

    func close() {
        window.orderOut(nil)
    }

    private func makeWindow() -> NSPanel {
        let panel = NSPanel(
            contentRect: .zero,
            styleMask: [.titled, .fullSizeContentView, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.titlebarAppearsTransparent = true
        panel.titleVisibility = .hidden
        for button in [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton] {
            panel.standardWindowButton(button)?.isHidden = true
        }
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        host.sizingOptions = .preferredContentSize
        panel.contentViewController = host
        NotificationCenter.default.addObserver(forName: NSWindow.didResizeNotification, object: panel, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.pinToCorner() }
        }
        return panel
    }

    private func pinToCorner() {
        guard let screen = NSScreen.main ?? NSScreen.screens.first else { return }
        let area = screen.visibleFrame
        window.setFrameTopLeftPoint(NSPoint(x: area.maxX - window.frame.width - 16, y: area.maxY - 16))
    }
}
