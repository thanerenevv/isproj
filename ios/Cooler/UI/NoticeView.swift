import SwiftUI
import UIKit

struct NoticeView: View {
    let notice: Remote.Notice
    var dummies: [Sighting] = []
    var canAddDummy = false
    let onForget: () -> Void
    var onSelectDummy: (Sighting) -> Void = { _ in }
    var onRemoveDummy: (UUID) -> Void = { _ in }
    var onAddDummy: () -> Void = {}

    @Environment(\.openURL) private var openURL

    private var showsDummyOption: Bool {
        guard canAddDummy else { return false }
        if case .incompatible = notice { return false }
        return true
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Color.clear.frame(height: Metrics.target)
            Heading(title: title, detail: detail)
                .padding(.top, 8)
            if let action {
                Key(title: action.title, action: action.run)
                    .padding(.top, 28)
            }
            if showsDummyOption {
                if !dummies.isEmpty {
                    ScrollView {
                        LazyVStack(spacing: 0) {
                            ForEach(dummies) { sighting in
                                SightingRow(
                                    sighting: sighting,
                                    onSelect: { onSelectDummy(sighting) },
                                    onRemove: { onRemoveDummy(sighting.id) }
                                )
                            }
                        }
                    }
                    .scrollIndicators(.hidden)
                    .padding(.top, 24)
                } else {
                    Spacer(minLength: 0)
                }
                Key(title: "Add dummy fan", action: onAddDummy)
                    .padding(.top, 16)
                    .padding(.bottom, 8)
                    .accessibilityHint("Adds a simulated fan for testing without Bluetooth")
            } else {
                Spacer(minLength: 0)
            }
        }
        .padding(.horizontal, Metrics.margin)
    }

    private var title: String {
        switch notice {
        case .off: return "Bluetooth is off"
        case .unauthorized: return "Bluetooth access is off"
        case .unsupported: return "No Bluetooth"
        case .incompatible(let version): return version > Wire.version ? "Update the app" : "Update the cooler"
        }
    }

    private var detail: String {
        switch notice {
        case .off:
            return "Turn it on in Control Center to reach your cooler."
        case .unauthorized:
            return "Allow Cooler to use Bluetooth in Settings."
        case .unsupported:
            return "This device can't connect to the cooler."
        case .incompatible(let version):
            return version > Wire.version
                ? "This cooler runs newer firmware than this app understands."
                : "Flash the latest firmware to this cooler, then reopen the app."
        }
    }

    private var action: (title: String, run: () -> Void)? {
        switch notice {
        case .unauthorized:
            return ("Open Settings", {
                if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
            })
        case .incompatible:
            return ("Choose another cooler", onForget)
        default:
            return nil
        }
    }
}
