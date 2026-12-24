import { NavLink, Outlet } from 'react-router'
import { BarChart3, Home, Inbox, Settings, Target } from 'lucide-react'
import { useHousehold } from './HouseholdContext'

const TABS = [
  { to: '/', label: 'Home', icon: Home },
  { to: '/ledger', label: 'Ledger', icon: Inbox },
  { to: '/envelopes', label: 'Envelopes', icon: Target },
  { to: '/insights', label: 'Insights', icon: BarChart3 },
  { to: '/settings', label: 'Settings', icon: Settings },
]

/** Side navigation on wide screens, a tab bar along the bottom on phones. */
export function AppShell() {
  const { household } = useHousehold()
  return (
    <div className="shell">
      <nav className="nav" aria-label="Main">
        <div className="brand">
          <img src="/icon.png" alt="" width={28} height={28} />
          <div>
            <strong>Baseline</strong>
            <span className="muted small">{household.name}</span>
          </div>
        </div>
        {TABS.map(({ to, label, icon: Icon }) => (
          <NavLink key={to} to={to} end={to === '/'} className="nav-link">
            <Icon size={20} aria-hidden />
            <span>{label}</span>
          </NavLink>
        ))}
      </nav>
      <main className="content">
        <Outlet />
      </main>
    </div>
  )
}
