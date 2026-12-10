import SwiftUI

/// The form for creating or editing one category: a name, what it may label, an
/// icon and a colour.
///
/// ## Why this form has no view model and the account editor does
/// A view model earns its place when state has to be kept *consistent* — the
/// account editor reconciles a typed balance, a sign flag and a signed `Money`, and
/// that logic is worth having somewhere testable. A category is four independent
/// values and one validator call; wrapping it in an `@Observable` class would add a
/// file and a construction ceremony without moving a decision out of the view. The
/// service is still the only write path and `CategoryDraftValidator` still the only
/// judge of a savable draft.
///
/// ## What this form deliberately cannot change
/// * `isSystem` — set once, by the seeder. A built-in category may be renamed and
///   restyled (it is a real row a user can budget against); it just cannot stop
///   being the fallback. `CategoryMapper.apply` ignores the flag entirely.
/// * `isArchived` — archiving is its own reversible action on the list. If a draft
///   carried it, saving a rename could silently un-hide a category.
/// * `sortIndex` — manual ordering belongs to the list, so the existing value is
///   carried through rather than reset by a rename.
struct CategoryEditorView: View {

    @Environment(\.dismiss) private var dismiss

    private let categoryService: CategoryService
    private let existing: CategorySnapshot?
    private let validator = CategoryDraftValidator()

    @State private var name: String
    @State private var kind: CategoryKind
    @State private var symbolName: String
    @State private var colorHex: String
    @State private var errorMessage: String?

    /// While a save is in flight, so a second tap cannot save twice.
    @State private var isSaving = false
    @State private var isPresentingSymbolPicker = false

    /// Only the category service is kept from `environment`. `existing` is the
    /// category to edit, or `nil` to create a new one.
    init(environment: AppEnvironment, existing: CategorySnapshot? = nil) {
        self.categoryService = environment.categoryService
        self.existing = existing
        _name = State(initialValue: existing?.name ?? "")
        _kind = State(initialValue: existing?.kind ?? .expense)
        _symbolName = State(initialValue: existing?.symbolName ?? Self.defaultSymbolName)
        _colorHex = State(initialValue: existing?.colorHex ?? ColorPickerGrid.defaultSwatchHex)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: Spacing.l) {
                    if let errorMessage {
                        ErrorBanner(message: errorMessage) { self.errorMessage = nil }
                    }

                    previewCard
                    detailsCard
                    appearanceCard
                }
                .padding(.horizontal, Spacing.screenMargin)
                .padding(.vertical, Spacing.l)
            }
            .background(Palette.canvas)
            .navigationTitle(existing == nil ? "New category" : "Edit category")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { Task { await attemptSave() } }
                        .disabled(!canSave || isSaving)
                }
            }
            .sheet(isPresented: $isPresentingSymbolPicker) {
                SymbolPickerView(
                    title: "Category icon",
                    groups: IconCatalog.categoryGroups,
                    selectedSymbolName: symbolName
                ) { chosen in
                    symbolName = chosen
                }
            }
        }
    }

    /// The row as it will appear in every picker and ledger entry. Shown because the
    /// icon and colour are chosen in isolation further down the form, and the only
    /// question about them is whether the result is recognisable in a long list.
    private var previewCard: some View {
        SurfaceCard {
            HStack(spacing: Spacing.m) {
                SymbolBadge(
                    symbolName: symbolName,
                    tint: LedgerStyle.tint(forHex: colorHex),
                    size: .large
                )

                VStack(alignment: .leading, spacing: Spacing.hair) {
                    Text(trimmedName.isEmpty ? "Your category" : trimmedName)
                        .font(Typography.titleL)
                        .foregroundStyle(trimmedName.isEmpty ? Palette.textTertiary : Palette.textPrimary)
                        .lineLimit(2)

                    Text(kindExplanation)
                        .font(Typography.caption)
                        .foregroundStyle(Palette.textTertiary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    private var detailsCard: some View {
        SurfaceCard {
            VStack(alignment: .leading, spacing: Spacing.l) {
                nameField
                divider
                kindSelector
            }
        }
    }

    private var nameField: some View {
        VStack(alignment: .leading, spacing: Spacing.xs) {
            Text("Name")
                .font(Typography.label)
                .foregroundStyle(Palette.textSecondary)

            TextField("Groceries, Rent, Salary…", text: $name)
                .font(Typography.body)
                .foregroundStyle(Palette.textPrimary)
                .textFieldStyle(.plain)
                .autocorrectionDisabled()

            fieldError(nameErrorMessage)
        }
    }

    /// `ScopeSelector` is index-based so the design system never has to know what
    /// a `CategoryKind` is; the translation lives here.
    private var kindSelector: some View {
        VStack(alignment: .leading, spacing: Spacing.xs) {
            Text("Used for")
                .font(Typography.label)
                .foregroundStyle(Palette.textSecondary)

            ScopeSelector(
                titles: CategoryKind.allCases.map { $0.displayName },
                selectedIndex: kindIndex
            )
        }
    }

    private var kindIndex: Binding<Int> {
        Binding(
            get: { CategoryKind.allCases.firstIndex(of: kind) ?? 0 },
            set: { index in
                guard CategoryKind.allCases.indices.contains(index) else { return }
                kind = CategoryKind.allCases[index]
            }
        )
    }

    private var appearanceCard: some View {
        SurfaceCard {
            VStack(alignment: .leading, spacing: Spacing.l) {
                iconRow
                fieldError(symbolErrorMessage)
                divider
                ColorPickerGrid(selectionHex: $colorHex)
                fieldError(colorErrorMessage)
            }
        }
    }

    private var iconRow: some View {
        Button {
            isPresentingSymbolPicker = true
        } label: {
            HStack(spacing: Spacing.m) {
                Text("Icon")
                    .font(Typography.label)
                    .foregroundStyle(Palette.textSecondary)

                Spacer(minLength: Spacing.s)

                Text(IconCatalog.displayName(for: symbolName) ?? "Choose")
                    .font(Typography.label)
                    .foregroundStyle(Palette.textPrimary)
                    .lineLimit(1)

                Image(systemName: IconCatalog.resolved("chevron.right"))
                    .font(Typography.caption)
                    .foregroundStyle(Palette.textTertiary)
            }
            .frame(minHeight: Spacing.rowMinHeight)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    // MARK: - Draft and validation

    private var trimmedName: String {
        name.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// What will be persisted. The name is trimmed here so the value stored is the
    /// one the validator measured — the rule `ValidationRules.nameErrors(for:)`
    /// documents.
    private var draft: CategoryDraft {
        CategoryDraft(
            name: trimmedName,
            kind: kind,
            symbolName: symbolName,
            colorHex: colorHex,
            sortIndex: existing?.sortIndex ?? 0
        )
    }

    private var validationErrors: [ValidationError] { validator.validate(draft) }

    private var canSave: Bool { validationErrors.isEmpty }

    /// A new, untouched form is invalid by definition, and complaining before
    /// anybody has typed reads as a broken screen. `canSave` stays honest
    /// throughout, so the Save control never lies.
    private var isPristine: Bool { existing == nil && name.isEmpty }

    private var nameErrorMessage: String? { message(for: [.emptyName, .nameTooLong]) }
    private var symbolErrorMessage: String? { message(for: [.emptySymbolName]) }
    private var colorErrorMessage: String? { message(for: [.invalidColorHex]) }

    private func message(for candidates: [ValidationError]) -> String? {
        guard !isPristine else { return nil }
        return validationErrors.first { candidates.contains($0) }?.message
    }

    private var kindExplanation: String {
        switch kind {
        case .expense: return "Offered when you record money going out."
        case .income: return "Offered when you record money coming in."
        case .both: return "Offered in either direction — useful for refunds and transfers."
        }
    }

    private var divider: some View {
        Rectangle().fill(Palette.hairline).frame(height: Spacing.hairlineWidth)
    }

    @ViewBuilder
    private func fieldError(_ message: String?) -> some View {
        if let message {
            Text(message)
                .font(Typography.caption)
                .foregroundStyle(Palette.negative)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    // MARK: - Actions

    /// Validates, writes through the service, and closes — or stays open with the
    /// reason on the banner. Nothing is written until this runs, which is why
    /// Cancel needs no confirmation.
    private func attemptSave() async {
        guard !isSaving else { return }
        let errors = validationErrors
        guard errors.isEmpty else {
            errorMessage = ServiceError.validationFailed(errors).message
            return
        }

        isSaving = true
        defer { isSaving = false }
        do {
            if let existing {
                try await categoryService.update(existing.id, with: draft)
            } else {
                try await categoryService.create(draft)
            }
            dismiss()
        } catch let serviceError as ServiceError {
            errorMessage = serviceError.message
        } catch {
            errorMessage = "Couldn't save this category. Please try again."
        }
    }

    /// The first icon on the category allowlist, resolved through the catalog so
    /// the default can never drift off it and render as a blank glyph.
    private static var defaultSymbolName: String {
        IconCatalog.allCategoryIcons.first?.symbolName ?? IconCatalog.fallbackSymbolName
    }
}

#Preview {
    CategoryEditorView(environment: PreviewSupport.environment)
        .environment(PreviewSupport.environment)
        .preferredColorScheme(.dark)
}
