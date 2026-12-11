import SwiftUI

// MARK: - Marking targets

extension View {
    /// Lets the guided tour find and highlight this view.
    ///
    /// The position is reported straight to the ``TourController`` in the
    /// environment, in screen coordinates. A preference key would be the
    /// usual SwiftUI route, but preferences do not cross the boundaries of a
    /// `TabView` or `NavigationStack`, and every target here sits inside both.
    func tourTarget(_ target: TourTarget) -> some View {
        modifier(TourTargetModifier(target: target))
    }

    /// Hosts the guided tour over this view: dims everything, cuts out the
    /// current step's control, and shows the callout card.
    func tourOverlay(_ tour: TourController, onFinish: @escaping (_ deleteEntry: Bool) -> Void) -> some View {
        overlay {
            if let step = tour.current {
                GeometryReader { proxy in
                    TourOverlay(
                        step: step,
                        progress: tour.progress,
                        hasCreatedEntry: tour.createdEntryID != nil,
                        cutout: cutout(for: step.target, frames: tour.targetFrames, proxy: proxy),
                        onNext: tour.next,
                        onSkip: tour.skip,
                        onFinish: onFinish
                    )
                }
                .ignoresSafeArea()
                .transition(.opacity)
            }
        }
    }
}

private struct TourTargetModifier: ViewModifier {
    let target: TourTarget
    @Environment(TourController.self) private var tour: TourController?

    func body(content: Content) -> some View {
        content
            .onGeometryChange(for: CGRect.self) { proxy in
                proxy.frame(in: .global)
            } action: { frame in
                tour?.targetFrames[target] = frame
            }
            .onDisappear { tour?.targetFrames[target] = nil }
    }
}

/// Where the highlighted control is, in the overlay's own coordinates, with
/// a little room around it. `nil` for a step that only explains, or when the
/// control is not on screen, in which case the card simply sits mid-screen.
@MainActor
private func cutout(for target: TourTarget?, frames: [TourTarget: CGRect], proxy: GeometryProxy) -> CGRect? {
    guard let target else { return nil }
    if target == .tabBar {
        // The system tab bar is not a view the app can mark, so the band it
        // occupies along the bottom is highlighted instead. The overlay
        // ignores the safe area, so the band includes the home indicator.
        let height: CGFloat = 100
        return CGRect(x: 0, y: proxy.size.height - height, width: proxy.size.width, height: height)
    }
    guard let global = frames[target], !global.isEmpty else { return nil }
    let origin = proxy.frame(in: .global).origin
    return global.offsetBy(dx: -origin.x, dy: -origin.y).insetBy(dx: -8, dy: -8)
}

// MARK: - The overlay

private struct TourOverlay: View {

    let step: TourStep
    let progress: (index: Int, count: Int)
    let hasCreatedEntry: Bool
    let cutout: CGRect?
    let onNext: () -> Void
    let onSkip: () -> Void
    let onFinish: (Bool) -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .topLeading) {
                dimming(in: proxy.size)
                card(in: proxy)
                skipButton
            }
        }
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.25), value: progress.index)
        .onAppear(perform: announce)
        .onChange(of: progress.index) { announce() }
    }

    /// Dims everything except the cutout. The four bands around a cutout
    /// catch taps; the cutout itself lets them through only on steps where
    /// tapping the control is the point.
    @ViewBuilder
    private func dimming(in size: CGSize) -> some View {
        let shade = Color.black.opacity(0.62)
        if let hole = cutout {
            let radius = cornerRadius(for: hole)
            ZStack(alignment: .topLeading) {
                Path { path in
                    path.addRect(CGRect(origin: .zero, size: size))
                    path.addRoundedRect(in: hole, cornerSize: CGSize(width: radius, height: radius))
                }
                .fill(shade, style: FillStyle(eoFill: true))
                .allowsHitTesting(false)

                blocker(CGRect(x: 0, y: 0, width: size.width, height: max(hole.minY, 0)))
                blocker(CGRect(x: 0, y: hole.maxY, width: size.width, height: max(size.height - hole.maxY, 0)))
                blocker(CGRect(x: 0, y: hole.minY, width: max(hole.minX, 0), height: hole.height))
                blocker(CGRect(x: hole.maxX, y: hole.minY, width: max(size.width - hole.maxX, 0), height: hole.height))
                if step.advance != .tapTarget {
                    blocker(hole)
                }

                RoundedRectangle(cornerRadius: radius)
                    .stroke(Palette.accent, lineWidth: 2)
                    .frame(width: hole.width, height: hole.height)
                    .offset(x: hole.minX, y: hole.minY)
                    .allowsHitTesting(false)
            }
        } else {
            shade.contentShape(Rectangle())
        }
    }

    /// The New entry button is a pill, so its highlight is too.
    private func cornerRadius(for hole: CGRect) -> CGFloat {
        step.target == .newEntryButton ? hole.height / 2 : 14
    }

    private func blocker(_ rect: CGRect) -> some View {
        Color.clear
            .contentShape(Rectangle())
            .frame(width: rect.width, height: rect.height)
            .offset(x: rect.minX, y: rect.minY)
    }

    private var skipButton: some View {
        HStack {
            Spacer()
            Button("Skip tour", action: onSkip)
                .font(Typography.label)
                .foregroundStyle(.white)
                .padding(.horizontal, Spacing.m)
                .padding(.vertical, Spacing.s)
                .background(Capsule().fill(Color.white.opacity(0.18)))
        }
        .padding(.top, 56)
        .padding(.horizontal, Spacing.screenMargin)
        .opacity(step.advance == .finish ? 0 : 1)
    }

    // MARK: Callout

    private func card(in proxy: GeometryProxy) -> some View {
        let width = min(proxy.size.width - Spacing.screenMargin * 2, 420)
        let x = (proxy.size.width - width) / 2
        let below: Bool
        let y: CGFloat
        if let hole = cutout {
            // Under the control if there is room, otherwise above it.
            below = hole.midY < proxy.size.height / 2
            y = below ? hole.maxY + 14 : hole.minY - 14
        } else {
            below = true
            y = proxy.size.height * 0.34
        }
        return TourCallout(
            text: step.text,
            progress: progress,
            pointerX: cutout.map { min(max($0.midX - x, 28), width - 28) },
            pointsUp: below,
            advance: step.advance,
            hasCreatedEntry: hasCreatedEntry,
            onNext: onNext,
            onFinish: onFinish
        )
        .frame(width: width)
        .fixedSize(horizontal: false, vertical: true)
        .alignmentGuide(.top) { dimensions in below ? -y : -(y - dimensions.height) }
        .offset(x: x)
    }

    private func announce() {
        AccessibilityNotification.Announcement(step.text).post()
    }
}

private struct TourCallout: View {

    let text: String
    let progress: (index: Int, count: Int)
    let pointerX: CGFloat?
    let pointsUp: Bool
    let advance: TourStep.Advance
    let hasCreatedEntry: Bool
    let onNext: () -> Void
    let onFinish: (Bool) -> Void

    private let cardColor = Color(red: 0.09, green: 0.10, blue: 0.13)

    var body: some View {
        VStack(spacing: 0) {
            if pointsUp, let pointerX { pointer(at: pointerX, up: true) }
            VStack(alignment: .leading, spacing: Spacing.m) {
                Text(text)
                    .font(Typography.body)
                    .foregroundStyle(.white)
                    .fixedSize(horizontal: false, vertical: true)
                footer
            }
            .padding(Spacing.l)
            .background(RoundedRectangle(cornerRadius: 18).fill(cardColor))
            if !pointsUp, let pointerX { pointer(at: pointerX, up: false) }
        }
        .accessibilityElement(children: .contain)
    }

    @ViewBuilder
    private var footer: some View {
        if advance == .finish {
            VStack(spacing: Spacing.s) {
                if hasCreatedEntry {
                    Button("Keep my entry") { onFinish(false) }
                        .buttonStyle(PrimaryButtonStyle())
                    Button("Delete it, it was a test") { onFinish(true) }
                        .font(Typography.label)
                        .foregroundStyle(.white.opacity(0.8))
                } else {
                    Button("Done") { onFinish(false) }
                        .buttonStyle(PrimaryButtonStyle())
                }
            }
        } else {
            HStack {
                dots
                Spacer()
                if advance == .next {
                    Button(action: onNext) {
                        Image(systemName: IconCatalog.resolved("arrow.right"))
                            .font(.system(size: 15, weight: .bold))
                            .foregroundStyle(cardColor)
                            .frame(width: 34, height: 34)
                            .background(Circle().fill(.white))
                    }
                    .accessibilityLabel("Next")
                }
            }
        }
    }

    private var dots: some View {
        HStack(spacing: 5) {
            ForEach(0..<progress.count, id: \.self) { index in
                Capsule()
                    .fill(.white.opacity(index == progress.index ? 1 : 0.35))
                    .frame(width: index == progress.index ? 16 : 6, height: 6)
            }
        }
        .accessibilityElement()
        .accessibilityLabel("Step \(progress.index + 1) of \(progress.count)")
    }

    private func pointer(at x: CGFloat, up: Bool) -> some View {
        Path { path in
            path.move(to: CGPoint(x: x - 10, y: up ? 10 : 0))
            path.addLine(to: CGPoint(x: x, y: up ? 0 : 10))
            path.addLine(to: CGPoint(x: x + 10, y: up ? 10 : 0))
            path.closeSubpath()
        }
        .fill(cardColor)
        .frame(height: 10)
    }
}
