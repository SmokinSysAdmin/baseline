import SwiftUI

/// Everything a person sees before their first transaction: an optional
/// tutorial, and, for a household that has not been set up yet, the setup.
///
/// Someone joining an existing household sees only the tutorial, because the
/// household already has its accounts and categories.
struct FirstRunView: View {

    let needsSetup: Bool
    let service: HouseholdSetupService
    let onFinished: () -> Void

    @State private var showingTutorial: Bool

    init(needsSetup: Bool, showTutorial: Bool, service: HouseholdSetupService, onFinished: @escaping () -> Void) {
        self.needsSetup = needsSetup
        self.service = service
        self.onFinished = onFinished
        _showingTutorial = State(initialValue: showTutorial)
    }

    var body: some View {
        if showingTutorial {
            TutorialView {
                TutorialView.markSeen()
                if needsSetup {
                    showingTutorial = false
                } else {
                    onFinished()
                }
            }
        } else if needsSetup {
            FirstRunSetupView(service: service, onFinished: onFinished)
        } else {
            Color.clear.onAppear(perform: onFinished)
        }
    }
}

/// Per-device memory of which first-run guides have been seen.
enum FirstRunFlags {
    /// Forgets them all, so the next start looks brand new.
    static func reset(userID: UUID?) {
        UserDefaults.standard.removeObject(forKey: TutorialView.seenKey)
        if let userID {
            UserDefaults.standard.removeObject(forKey: TourController.doneKey(for: userID))
        }
    }
}

/// A few swipeable pages explaining the app, skippable from every page and
/// replayable from Settings.
struct TutorialView: View {

    static let seenKey = "baseline.onboarding.tutorialSeen"

    static var hasBeenSeen: Bool { UserDefaults.standard.bool(forKey: seenKey) }

    static func markSeen() { UserDefaults.standard.set(true, forKey: seenKey) }

    let onDone: () -> Void

    @State private var page = 0

    private struct Page {
        let symbol: String
        let title: String
        let body: String
    }

    private let pages = [
        Page(symbol: "house.fill", title: "Your household's money, together",
             body: "Record spending and income, track accounts, set budgets and keep an eye on bills that repeat."),
        Page(symbol: "person.2.fill", title: "Shared with your family",
             body: "Everyone you invite sees and edits the same ledger. Invite people from Settings."),
        Page(symbol: "arrow.triangle.2.circlepath", title: "Works offline",
             body: "Add entries anywhere. Changes sync on their own the next time you're online."),
        Page(symbol: "lock.fill", title: "Private by default",
             body: "Only your household can see your ledger. Turn on Face ID in Settings to lock the app too."),
    ]

    var body: some View {
        ZStack {
            Palette.canvas.ignoresSafeArea()
            VStack(spacing: Spacing.l) {
                HStack {
                    Spacer()
                    Button("Skip", action: onDone)
                        .buttonStyle(QuietButtonStyle())
                }

                TabView(selection: $page) {
                    ForEach(pages.indices, id: \.self) { index in
                        pageView(pages[index]).tag(index)
                    }
                }
                .tabViewStyle(.page(indexDisplayMode: .always))
                .indexViewStyle(.page(backgroundDisplayMode: .always))

                Button(page == pages.count - 1 ? "Get started" : "Next") {
                    if page == pages.count - 1 {
                        onDone()
                    } else {
                        withAnimation { page += 1 }
                    }
                }
                .buttonStyle(PrimaryButtonStyle())
            }
            .padding(Spacing.screenMargin)
            .frame(maxWidth: 480)
        }
    }

    private func pageView(_ page: Page) -> some View {
        VStack(spacing: Spacing.m) {
            Spacer()
            Image(systemName: IconCatalog.resolved(page.symbol))
                .font(.system(size: 56))
                .foregroundStyle(Palette.brand)
                .accessibilityHidden(true)
            Text(page.title)
                .font(Typography.titleL)
                .foregroundStyle(Palette.textPrimary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            Text(page.body)
                .font(Typography.body)
                .foregroundStyle(Palette.textSecondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            Spacer()
        }
        .padding(.horizontal, Spacing.m)
        .accessibilityElement(children: .combine)
    }
}

/// The setup steps for a new household, one at a time.
struct FirstRunSetupView: View {

    let service: HouseholdSetupService
    let onFinished: () -> Void

    @Environment(AppEnvironment.self) private var appEnvironment
    @State private var model = FirstRunSetupModel()
    @State private var isConfirmingSkip = false

    var body: some View {
        NavigationStack {
            ZStack {
                Palette.canvas.ignoresSafeArea()
                VStack(spacing: 0) {
                    progress
                    if let message = model.errorMessage {
                        ErrorBanner(message: message) { model.dismissError() }
                            .padding(.horizontal, Spacing.screenMargin)
                    }
                    ScrollView {
                        stepContent
                            .padding(Spacing.screenMargin)
                            .frame(maxWidth: 560)
                            .frame(maxWidth: .infinity)
                    }
                    footer
                }
            }
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Use defaults") { isConfirmingSkip = true }
                        .disabled(model.isSaving)
                }
            }
            .confirmationDialog("Start with the defaults?", isPresented: $isConfirmingSkip, titleVisibility: .visible) {
                Button("Use defaults") {
                    Task { if await model.skip(using: service) { onFinished() } }
                }
                Button("Keep setting up", role: .cancel) {}
            } message: {
                Text("One Cash account in \(model.currency) with no opening balance, and all the suggested categories. You can change any of it later.")
            }
        }
        .disabled(model.isSaving)
    }

    private var title: String {
        switch model.step {
        case .currency: return "Your currency"
        case .accounts: return "Your accounts"
        case .categories: return "Your categories"
        case .envelopes: return "Your envelopes"
        case .summary: return "All set"
        }
    }

    private var progress: some View {
        ProgressView(value: Double(model.step.rawValue + 1), total: Double(FirstRunSetupModel.Step.allCases.count))
            .tint(Palette.brand)
            .padding(.horizontal, Spacing.screenMargin)
            .padding(.vertical, Spacing.s)
            .accessibilityLabel("Step \(model.step.rawValue + 1) of \(FirstRunSetupModel.Step.allCases.count)")
    }

    @ViewBuilder
    private var stepContent: some View {
        switch model.step {
        case .currency: SetupCurrencyStep(model: model)
        case .accounts: SetupAccountsStep(model: model)
        case .categories: SetupCategoriesStep(model: model)
        case .envelopes: SetupEnvelopesStep(model: model)
        case .summary: SetupSummaryStep(model: model)
        }
    }

    private var footer: some View {
        HStack(spacing: Spacing.m) {
            if model.step != .currency {
                Button("Back") { model.back() }
                    .buttonStyle(QuietButtonStyle())
            }
            if model.step == .summary {
                Button("Start using Baseline") {
                    // The day envelope amounts count from, in the calendar the
                    // envelope screens use.
                    let today = EnvelopeCalculator.day(Date(), calendar: appEnvironment.calendar)
                    Task { if await model.finish(using: service, today: today) { onFinished() } }
                }
                .buttonStyle(PrimaryButtonStyle())
                .disabled(!model.canContinue)
            } else {
                Button("Continue") { model.next() }
                    .buttonStyle(PrimaryButtonStyle())
                    .disabled(!model.canContinue)
            }
        }
        .padding(Spacing.screenMargin)
        .background(Palette.canvas)
    }
}
