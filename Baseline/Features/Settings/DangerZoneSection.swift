import Supabase
import SwiftUI

/// Erasing the household's data, and deleting the account.
///
/// Both are irreversible, so each needs something typed, not just a tap:
/// the household's name to erase it, and the word DELETE to delete the
/// account. Erasing is shown only to the person who created the household;
/// the server refuses anyone else regardless.
struct DangerZoneSection: View {

    @Environment(AppEnvironment.self) private var appEnvironment

    @State private var isErasing = false
    @State private var isDeleting = false
    @State private var errorMessage: String?

    private var isOwner: Bool {
        guard let session = appEnvironment.session, let household = appEnvironment.ledger.household else { return false }
        return household.createdBy == session.currentUserID
    }

    // Each sheet hangs off the button that opens it. In a List, a modifier on
    // the Section is copied onto every row, so a sheet attached there was
    // presented once per row and the duplicates dismissed each other.
    var body: some View {
        SwiftUI.Section {
            if let errorMessage {
                ErrorBanner(message: errorMessage) { self.errorMessage = nil }
                    .settingsRowChrome()
            }

            if isOwner {
                Button { isErasing = true } label: {
                    row(title: "Erase household data", detail: "Remove every entry, account, category and budget for everyone, and start setup again.")
                }
                .settingsRowChrome()
                .sheet(isPresented: $isErasing) {
                    TypedConfirmationSheet(
                        title: "Erase household data",
                        explanation: "This deletes every entry, account, category, budget and recurring item in \u{201C}\(appEnvironment.ledger.household?.name ?? "this household")\u{201D} for every family member. Members stay in the household. This can't be undone.",
                        prompt: "Type the household's name to confirm",
                        expected: appEnvironment.ledger.household?.name ?? "",
                        actionTitle: "Erase everything"
                    ) {
                        try await appEnvironment.session?.eraseHousehold(confirmingName: $0)
                    }
                }
            }

            Button { isDeleting = true } label: {
                row(title: "Delete my account", detail: "Permanently delete your login and every household you created, with all its data.")
            }
            .disabled(appEnvironment.session == nil)
            .settingsRowChrome()
            .sheet(isPresented: $isDeleting) {
                TypedConfirmationSheet(
                    title: "Delete my account",
                    explanation: "This permanently deletes your login and every household you created, including everything recorded in them for every member. Households you only joined keep their data. This can't be undone.",
                    prompt: "Type DELETE to confirm",
                    expected: "DELETE",
                    actionTitle: "Delete my account"
                ) { _ in
                    try await appEnvironment.session?.deleteAccount()
                }
            }
        } header: {
            SectionHeader(title: "Danger zone")
                .settingsHeaderChrome()
        }
    }

    private func row(title: String, detail: String) -> some View {
        VStack(alignment: .leading, spacing: Spacing.xs) {
            Text(title)
                .font(Typography.label)
                .foregroundStyle(Palette.negative)
            Text(detail)
                .font(Typography.caption)
                .foregroundStyle(Palette.textTertiary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, minHeight: Spacing.rowMinHeight, alignment: .leading)
        .contentShape(Rectangle())
    }
}

/// A sheet that runs an irreversible action only after the user types an
/// exact phrase.
private struct TypedConfirmationSheet: View {

    let title: String
    let explanation: String
    let prompt: String
    let expected: String
    let actionTitle: String
    let action: (String) async throws -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var typed = ""
    @State private var isWorking = false
    @State private var errorMessage: String?

    private var matches: Bool {
        !expected.isEmpty
            && typed.trimmingCharacters(in: .whitespaces).lowercased() == expected.trimmingCharacters(in: .whitespaces).lowercased()
    }

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: Spacing.l) {
                Text(explanation)
                    .font(Typography.body)
                    .foregroundStyle(Palette.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                if let errorMessage {
                    ErrorBanner(message: errorMessage) { self.errorMessage = nil }
                }
                TextField(prompt, text: $typed)
                    .textFieldStyle(.roundedBorder)
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
                Button(actionTitle) {
                    Task { await run() }
                }
                .buttonStyle(QuietButtonStyle(destructive: true))
                .disabled(!matches || isWorking)
                Spacer()
            }
            .padding(Spacing.screenMargin)
            .background(Palette.canvas)
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                        .disabled(isWorking)
                }
            }
            .overlay { if isWorking { ProgressView() } }
        }
        .interactiveDismissDisabled(isWorking)
    }

    private func run() async {
        isWorking = true
        defer { isWorking = false }
        do {
            try await action(typed)
            dismiss()
        } catch let error as PostgrestError {
            errorMessage = error.code == "42501" ? "Only the person who created the household can do this." : error.message
        } catch let error as ServiceError {
            errorMessage = error.message
        } catch {
            errorMessage = "That didn't work. Check your connection and try again; nothing was changed."
        }
    }
}
