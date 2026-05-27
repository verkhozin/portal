import SwiftUI

struct OnboardingView: View {
    let permissions: PermissionsManager
    let onFinish: () -> Void

    @State private var step: Step = .welcome

    enum Step: Int, CaseIterable {
        case welcome
        case screenRecording
        case accessibility
        case ready
    }

    var body: some View {
        VStack(spacing: 0) {
            content
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .padding(.horizontal, 40)
                .padding(.top, 48)
                .padding(.bottom, 24)

            Divider()

            footer
                .padding(.horizontal, 24)
                .padding(.vertical, 16)
        }
        .frame(width: 560, height: 440)
    }

    @ViewBuilder
    private var content: some View {
        switch step {
        case .welcome:
            stepLayout(
                icon: "pin.fill",
                title: "Pin any window. Live.",
                body: "Drag a region from any open window — Portal keeps showing you a live, floating copy of it on top of everything else."
            )
        case .screenRecording:
            stepLayout(
                icon: "rectangle.dashed.badge.record",
                title: "Allow Screen Recording",
                body: "Portal captures the windows you pin. macOS will ask for Screen Recording access — please allow it. If you miss the prompt, you can grant access manually from System Settings."
            )
        case .accessibility:
            stepLayout(
                icon: "accessibility",
                title: "Allow Accessibility",
                body: "Used to track windows so your pin follows the source when it moves or resizes. macOS will open Privacy & Security — toggle Portal on."
            )
        case .ready:
            stepLayout(
                icon: "checkmark.circle.fill",
                title: "You're all set",
                body: "Portal lives in the menu bar. Press ⌘⇧P or click the menu bar icon to pin a region."
            )
        }
    }

    private func stepLayout(icon: String, title: String, body: String) -> some View {
        VStack(spacing: 16) {
            Image(systemName: icon)
                .font(.system(size: 52, weight: .semibold))
                .foregroundStyle(.tint)
            Text(title)
                .font(.title2.bold())
            Text(body)
                .multilineTextAlignment(.center)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var footer: some View {
        HStack {
            stepIndicator
            Spacer()
            if step != .welcome && step != .ready {
                Button("Back", action: goBack)
            }
            Button(primaryTitle, action: primaryAction)
                .keyboardShortcut(.defaultAction)
        }
    }

    private var stepIndicator: some View {
        HStack(spacing: 6) {
            ForEach(Step.allCases, id: \.rawValue) { s in
                Circle()
                    .fill(s.rawValue <= step.rawValue ? Color.accentColor : Color.secondary.opacity(0.3))
                    .frame(width: 6, height: 6)
            }
        }
    }

    private var primaryTitle: String {
        switch step {
        case .welcome: return "Continue"
        case .screenRecording: return "Request access"
        case .accessibility: return "Open System Settings"
        case .ready: return "Done"
        }
    }

    private func primaryAction() {
        switch step {
        case .welcome:
            advance()
        case .screenRecording:
            Task {
                _ = await permissions.probeScreenRecording()
                advance()
            }
        case .accessibility:
            permissions.promptAccessibility()
            permissions.openAccessibilitySettings()
            advance()
        case .ready:
            onFinish()
        }
    }

    private func goBack() {
        guard let prev = Step(rawValue: step.rawValue - 1) else { return }
        step = prev
    }

    private func advance() {
        guard let next = Step(rawValue: step.rawValue + 1) else { return }
        step = next
    }
}
