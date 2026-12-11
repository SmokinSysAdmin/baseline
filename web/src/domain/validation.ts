import { addDays, addYears, compareMonths } from './calendar'
import type { AccountKind, Cadence, Category, CategoryKind, MonthKey, TransactionKind } from './types'
import { categoryAllows, isTransfer } from './types'

// Port of Baseline/Domain/Validation, with the same rules and messages.

export const MAX_NAME_LENGTH = 60
export const MAX_AMOUNT = 99_999_999_99
export const MAX_FUTURE_DAYS = 365
export const MAX_PAST_YEARS = 50

export const MESSAGES = {
  emptyName: 'Enter a name.',
  nameTooLong: "Shorten the name — it's too long.",
  nonPositiveAmount: 'Enter an amount greater than zero.',
  amountTooLarge: 'Enter a smaller amount.',
  negativeAmount: "This amount can't be negative.",
  missingAccount: 'Choose an account.',
  missingCategory: 'Choose a category.',
  categoryKindMismatch: "This category can't be used for this kind of entry.",
  dateTooFarInFuture: "Choose a date that isn't so far in the future.",
  dateTooFarInPast: "Choose a date that isn't so far in the past.",
  invalidColorHex: 'Choose a valid color.',
  emptySymbolName: 'Choose an icon.',
  invalidCurrencyCode: 'Enter a valid three-letter currency code, like USD.',
  budgetEndBeforeStart: "The end month can't come before the start month.",
  noBudgetLimits: 'Add at least one category limit.',
  duplicateBudgetLimitCategory: 'Each category can only have one limit.',
  negativeLimit: "This limit can't be negative.",
  recurringEndBeforeAnchor: "The end date can't come before the start date.",
} as const

export type ValidationError = keyof typeof MESSAGES

export function nameErrors(name: string): ValidationError[] {
  const trimmed = name.trim()
  const errors: ValidationError[] = []
  if (!trimmed) errors.push('emptyName')
  // Counted in characters as Swift counts them, so an emoji is one.
  if ([...new Intl.Segmenter().segment(trimmed)].length > MAX_NAME_LENGTH) errors.push('nameTooLong')
  return errors
}

export const isValidColorHex = (hex: string): boolean => /^#([0-9a-fA-F]{6}|[0-9a-fA-F]{8})$/.test(hex)
export const isValidCurrencyCode = (code: string): boolean => /^[A-Z]{3}$/.test(code)

export interface TransactionDraft {
  amount: number
  kind: TransactionKind
  date: Date
  note: string
  payee: string
  accountID: string | null
  categoryID: string | null
}

export function validateTransaction(d: TransactionDraft, category: Category | undefined, now = new Date()): ValidationError[] {
  const errors: ValidationError[] = []
  if (d.amount <= 0) errors.push('nonPositiveAmount')
  else if (d.amount > MAX_AMOUNT) errors.push('amountTooLarge')
  if (!d.accountID) errors.push('missingAccount')
  if (isTransfer(d.kind)) {
    // The server refuses a transfer with a category.
    if (d.categoryID) errors.push('categoryKindMismatch')
  } else {
    if (!d.categoryID) errors.push('missingCategory')
    if (category && !categoryAllows(category.kind, d.kind)) errors.push('categoryKindMismatch')
  }
  if (d.date < addYears(now, -MAX_PAST_YEARS)) errors.push('dateTooFarInPast')
  else if (d.date > addDays(now, MAX_FUTURE_DAYS)) errors.push('dateTooFarInFuture')
  return errors
}

export interface AccountDraft {
  name: string
  kind: AccountKind
  openingBalance: number
  currencyCode: string
  symbolName: string
  colorHex: string
  sortIndex: number
}

export function validateAccount(d: AccountDraft): ValidationError[] {
  const errors = nameErrors(d.name)
  if (Math.abs(d.openingBalance) > MAX_AMOUNT) errors.push('amountTooLarge')
  if (!isValidCurrencyCode(d.currencyCode)) errors.push('invalidCurrencyCode')
  if (!d.symbolName) errors.push('emptySymbolName')
  if (!isValidColorHex(d.colorHex)) errors.push('invalidColorHex')
  return errors
}

export interface CategoryDraft {
  name: string
  kind: CategoryKind
  symbolName: string
  colorHex: string
  sortIndex: number
}

export function validateCategory(d: CategoryDraft): ValidationError[] {
  const errors = nameErrors(d.name)
  if (!d.symbolName) errors.push('emptySymbolName')
  if (!isValidColorHex(d.colorHex)) errors.push('invalidColorHex')
  return errors
}

export interface BudgetDraft {
  name: string
  startMonth: MonthKey
  endMonth: MonthKey | null
  repeatsMonthly: boolean
  totalLimit: number | null
  colorHex: string
  limits: { categoryID: string; limit: number }[]
}

export function validateBudget(d: BudgetDraft): ValidationError[] {
  const errors = nameErrors(d.name)
  if (!isValidColorHex(d.colorHex)) errors.push('invalidColorHex')
  if (d.endMonth && compareMonths(d.endMonth, d.startMonth) < 0) errors.push('budgetEndBeforeStart')
  if (d.totalLimit !== null && d.totalLimit < 0) errors.push('negativeAmount')
  if (d.limits.length === 0) errors.push('noBudgetLimits')
  if (new Set(d.limits.map((l) => l.categoryID)).size !== d.limits.length) errors.push('duplicateBudgetLimitCategory')
  if (d.limits.some((l) => l.limit < 0)) errors.push('negativeLimit')
  return errors
}

export interface RecurringDraft {
  name: string
  amount: number
  kind: TransactionKind
  cadence: Cadence
  anchorDate: Date
  endDate: Date | null
  autoPost: boolean
  note: string
  accountID: string | null
  categoryID: string | null
}

export function validateRecurring(d: RecurringDraft): ValidationError[] {
  const errors = nameErrors(d.name)
  if (d.amount <= 0) errors.push('nonPositiveAmount')
  else if (d.amount > MAX_AMOUNT) errors.push('amountTooLarge')
  if (d.endDate && d.endDate < d.anchorDate) errors.push('recurringEndBeforeAnchor')
  return errors
}

export const messagesFor = (errors: readonly ValidationError[]): string[] => [...new Set(errors)].map((e) => MESSAGES[e])
