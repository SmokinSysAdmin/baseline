import { useMemo, useState } from 'react'
import { Link } from 'react-router'
import { useHousehold } from '../../app/HouseholdContext'
import { Amount, Balance, EmptyState, PageHeader, Section } from '../../components/ui'
import { balanceOf, cashflow, ledgerCurrency, totalsByCurrency } from '../../domain/calculators'
import { rangeFor } from '../../domain/calendar'
import { signedAmount, UNASSIGNED_ACCOUNT_NAME } from '../../domain/types'
import { SymbolBadge } from '../../lib/icons'
import { formatDate, formatDay } from '../../lib/format'
import { TransactionRow } from '../ledger/TransactionRow'
import { NewEntryButton } from '../ledger/NewEntryButton'
import { envelopeList } from '../../domain/envelopes'
import { LeftToAssign } from '../envelopes/LeftToAssign'

export function HomePage() {
  const { ledger } = useHousehold()
  const [now] = useState(() => new Date())
  const accounts = ledger.accounts.filter((a) => !a.isArchived)
  const totals = totalsByCurrency(ledger.accounts, ledger.transactions)
  // Entries with no account are shown beside the totals, never folded into
  // them, as on the phone (HomeViewModel.unassignedTotals).
  const unassigned = new Map<string, number>()
  for (const t of ledger.transactions) {
    if (t.accountID === null) {
      unassigned.set(t.currencyCode, (unassigned.get(t.currencyCode) ?? 0) + signedAmount(t))
    }
  }
  for (const [currency, value] of unassigned) if (value === 0) unassigned.delete(currency)

  const homeCurrency = ledgerCurrency(ledger.accounts)
  const envelopes = useMemo(
    () => envelopeList(ledger.categories, ledger.envelopeEntries, ledger.transactions).envelopes,
    [ledger.categories, ledger.envelopeEntries, ledger.transactions],
  )
  const month = cashflow(ledger.transactions, rangeFor('month', now))
  const upcoming = ledger.rules.filter((r) => r.isActive).slice(0, 5)
  const recent = ledger.transactions.slice(0, 6)

  return (
    <>
      <PageHeader title="Home" actions={<NewEntryButton />} />
      <div className="grid two">
        <div className="card hero">
          <span className="muted small">Net worth</span>
          {[...totals].map(([currency, value]) => (
            <Balance key={currency} value={value} currency={currency} className="big" />
          ))}
          {totals.size === 0 && <Balance value={0} currency={homeCurrency} className="big" />}
          {unassigned.size > 0 && (
            <p className="muted small">Plus money in entries with no account, listed under Accounts.</p>
          )}
          {totals.size > 1 && <p className="muted small">Each currency is totalled separately; nothing is converted.</p>}
          <LeftToAssign netWorth={totals.get(homeCurrency) ?? 0} envelopes={envelopes} currency={homeCurrency} />
        </div>
        <div className="card">
          <span className="muted small">This month</span>
          <dl className="stats">
            <div><dt>Income</dt><dd><Amount value={month.income} kind="income" currency={homeCurrency} /></dd></div>
            <div><dt>Spent</dt><dd><Amount value={month.expenses} kind="expense" currency={homeCurrency} /></dd></div>
            <div><dt>Net</dt><dd><Balance value={month.net} currency={homeCurrency} /></dd></div>
          </dl>
        </div>
      </div>

      <Section title="Accounts">
        <div className="list card">
          {accounts.map((a) => (
            <div className="list-row" key={a.id}>
              <SymbolBadge symbol={a.symbolName} color={a.colorHex} />
              <span className="grow">{a.name}</span>
              <Balance value={balanceOf(a, ledger.transactions)} currency={a.currencyCode} />
            </div>
          ))}
          {[...unassigned].map(([currency, value]) => (
            <div className="list-row" key={`unassigned-${currency}`}>
              <SymbolBadge symbol="tray" color="#5C6B6E" />
              <span className="grow muted">{UNASSIGNED_ACCOUNT_NAME}</span>
              <Balance value={value} currency={currency} />
            </div>
          ))}
        </div>
      </Section>

      <div className="grid two">
        <Section title="Coming up">
          {upcoming.length === 0 ? (
            <p className="muted">No recurring bills or income set up.</p>
          ) : (
            <div className="list card">
              {upcoming.map((r) => (
                <div className="list-row" key={r.id}>
                  <div className="grow">
                    <div>{r.name}</div>
                    <div className="muted small">{formatDay(r.nextDueDate) === 'Today' ? 'Today' : formatDate(r.nextDueDate)}</div>
                  </div>
                  <Amount value={r.amount} kind={r.kind} currency={homeCurrency} />
                </div>
              ))}
            </div>
          )}
        </Section>
        <Section title="Recent activity" action={<Link to="/ledger" className="small">See all</Link>}>
          {recent.length === 0 ? (
            <EmptyState title="Nothing recorded yet" text="Entries you add show up here." />
          ) : (
            <div className="list card">
              {recent.map((t) => <TransactionRow key={t.id} transaction={t} showDate />)}
            </div>
          )}
        </Section>
      </div>
    </>
  )
}
