import { BrowserRouter, Navigate, Route, Routes } from 'react-router'
import { AuthProvider, useAuth } from './auth/AuthProvider'
import { SignInPage } from './auth/SignInPage'
import { AppShell } from './app/AppShell'
import { HouseholdGate, Splash } from './app/HouseholdGate'
import { HomePage } from './features/home/HomePage'
import { LedgerPage } from './features/ledger/LedgerPage'
import { EnvelopesPage } from './features/envelopes/EnvelopesPage'
import { BanksPage } from './features/settings/BanksPage'
import { SetupImportPage } from './features/settings/SetupImportPage'
import { ImportPage } from './features/import/ImportPage'
import { TransactionDetailPage } from './features/ledger/TransactionDetailPage'
import { BudgetsPage } from './features/budgets/BudgetsPage'
import { InsightsPage } from './features/insights/InsightsPage'
import { SettingsPage } from './features/settings/SettingsPage'
import { AccountsPage } from './features/accounts/AccountsPage'
import { CategoriesPage } from './features/categories/CategoriesPage'
import { RecurringPage } from './features/recurring/RecurringPage'

function Routed() {
  const { session, loading } = useAuth()
  if (loading) return <Splash text="Starting…" />
  if (!session) return <SignInPage />
  return (
    // Keyed by user so nothing from one person's session survives into the next.
    <HouseholdGate key={session.user.id} userID={session.user.id} email={session.user.email ?? null}>
      <Routes>
        <Route element={<AppShell />}>
          <Route index element={<HomePage />} />
          <Route path="ledger" element={<LedgerPage />} />
          <Route path="ledger/:id" element={<TransactionDetailPage />} />
          <Route path="import" element={<ImportPage />} />
          <Route path="envelopes" element={<EnvelopesPage />} />
          <Route path="budgets" element={<BudgetsPage />} />
          <Route path="insights" element={<InsightsPage />} />
          <Route path="settings" element={<SettingsPage />} />
          <Route path="settings/accounts" element={<AccountsPage />} />
          <Route path="settings/categories" element={<CategoriesPage />} />
          <Route path="settings/recurring" element={<RecurringPage />} />
          <Route path="settings/banks" element={<BanksPage />} />
          <Route path="settings/import-setup" element={<SetupImportPage />} />
          <Route path="*" element={<Navigate to="/" replace />} />
        </Route>
      </Routes>
    </HouseholdGate>
  )
}

export default function App() {
  return (
    <AuthProvider>
      <BrowserRouter>
        <Routed />
      </BrowserRouter>
    </AuthProvider>
  )
}
