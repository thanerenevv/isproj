import SwiftUI

struct FinderView: View {
    let remote: Remote

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Color.clear.frame(height: Metrics.target)
            Heading(title: "Find your cooler", detail: "Turn it on and keep it nearby.")
                .padding(.top, 8)
            Sweep()
                .padding(.top, 28)
            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(remote.sightings) { sighting in
                        SightingRow(
                            sighting: sighting,
                            onSelect: { remote.choose(sighting) },
                            onRemove: sighting.isDummy ? { remote.removeDummyFan(sighting.id) } : nil
                        )
                    }
                }
            }
            .scrollIndicators(.hidden)
            if remote.canManageDummies {
                Key(title: "Add dummy fan") {
                    remote.addDummyFan()
                }
                .padding(.top, 16)
                .padding(.bottom, 8)
                .accessibilityHint("Adds a simulated fan for testing without hardware")
            }
        }
        .padding(.horizontal, Metrics.margin)
    }
}
