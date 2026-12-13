import SwiftUI
import ShadowboxCore

struct RootView: View {
    @State private var session: BoutSession?
    @State private var headTracking = false

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            if let session {
                BoutScreen(session: session) {
                    session.stop()
                    self.session = nil
                }
            } else {
                FighterSelect(headTracking: $headTracking) { mode in
                    let bout = BoutSession()
                    bout.start(mode: mode, headTracking: headTracking)
                    session = bout
                }
            }
        }
        .statusBarHidden(true)
        .persistentSystemOverlays(.hidden)
    }
}

private struct FighterSelect: View {
    @Binding var headTracking: Bool
    var start: (BoutMode) -> Void

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 28) {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Shadowbox")
                        .font(.system(size: 40, weight: .medium, design: .serif))
                        .foregroundStyle(.white)
                    Text("Three rounds of one minute. Close your eyes when the bell rings.")
                        .font(.system(size: 16, weight: .regular))
                        .foregroundStyle(.white.opacity(0.55))
                        .fixedSize(horizontal: false, vertical: true)
                }

                VStack(alignment: .leading, spacing: 0) {
                    ForEach(FighterArchetype.allCases, id: \.self) { fighter in
                        fighterButton(fighter.displayName, epithet: fighter.epithet, blurb: fighter.blurb) {
                            start(.fighter(fighter))
                        }
                    }
                    fighterButton("Gauntlet", epithet: "Three bouts", blurb: "The Jabber, then the Swarmer, then the Ghost.") {
                        start(.gauntlet)
                    }
                }

                VStack(alignment: .leading, spacing: 10) {
                    Text("Eyes closed")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.4))
                        .textCase(.uppercase)
                        .tracking(1.2)
                    control("Swipe left or right", "Slip. Toward a straight, away from a hook.")
                    control("Swipe down", "Duck a hook. Don't duck twice.")
                    control("Hold", "Guard. The Swarmer will break a shell.")
                    control("Tap a side", "Punch that hand. After a clean slip it cracks.")
                    control("Tap the centre", "Probe jab. Checks a feint, stuffs a slow shot.")
                    control("Two fingers", "Leave the bout.")
                }

                Toggle(isOn: $headTracking) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("AirPods head tracking")
                            .foregroundStyle(.white.opacity(0.88))
                        Text("Off on a train. Look straight during the introduction. Right ear down slips right. Chin down ducks.")
                            .font(.system(size: 13))
                            .foregroundStyle(.white.opacity(0.42))
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .tint(.white.opacity(0.7))
            }
            .padding(.horizontal, 24)
            .padding(.top, 36)
            .padding(.bottom, 48)
        }
        .scrollContentBackground(.hidden)
        .background(Color.black)
    }

    private func fighterButton(_ title: String, epithet: String, blurb: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 4) {
                HStack(alignment: .firstTextBaseline) {
                    Text(title)
                        .font(.system(size: 22, weight: .medium, design: .serif))
                        .foregroundStyle(.white.opacity(0.92))
                    Spacer(minLength: 12)
                    Text(epithet)
                        .font(.system(size: 12))
                        .foregroundStyle(.white.opacity(0.38))
                }
                Text(blurb)
                    .font(.system(size: 14))
                    .foregroundStyle(.white.opacity(0.5))
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.vertical, 16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
            .overlay(alignment: .bottom) {
                Rectangle()
                    .fill(Color.white.opacity(0.08))
                    .frame(height: 1)
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(title). \(epithet). \(blurb)")
    }

    private func control(_ name: String, _ detail: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text(name)
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(.white.opacity(0.78))
                .frame(width: 132, alignment: .leading)
            Text(detail)
                .font(.system(size: 14))
                .foregroundStyle(.white.opacity(0.42))
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

private struct BoutScreen: View {
    @ObservedObject var session: BoutSession
    var leave: () -> Void

    var body: some View {
        ZStack(alignment: .bottom) {
            RingTouchView(
                finished: session.finished,
                accessValue: session.accessValue,
                onAction: { session.perform($0) },
                onAbort: leave,
                onDone: leave
            )
            .ignoresSafeArea()
            if session.finished {
                Circle()
                    .fill(Color.white.opacity(0.16))
                    .frame(width: 6, height: 6)
                    .padding(.bottom, 28)
                    .accessibilityHidden(true)
            }
        }
        .background(Color.black)
    }
}
