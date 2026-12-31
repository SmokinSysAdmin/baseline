import type { DateRange, DateRangeScope, MonthKey } from './types'

// Calendar arithmetic in the browser's local time zone, matching what
// Foundation's `Calendar` does on the phone: adding months or years keeps the
// time of day and clamps the day to the end of a shorter month (Jan 31 + 1
// month = Feb 28), and adding days keeps the wall-clock time across DST.

const daysInMonth = (year: number, monthIndex: number): number => new Date(year, monthIndex + 1, 0).getDate()

export function addMonths(date: Date, months: number): Date {
  const target = new Date(date.getFullYear(), date.getMonth() + months, 1)
  const day = Math.min(date.getDate(), daysInMonth(target.getFullYear(), target.getMonth()))
  return new Date(
    target.getFullYear(), target.getMonth(), day,
    date.getHours(), date.getMinutes(), date.getSeconds(), date.getMilliseconds(),
  )
}

export const addYears = (date: Date, years: number): Date => addMonths(date, years * 12)

export function addDays(date: Date, days: number): Date {
  return new Date(
    date.getFullYear(), date.getMonth(), date.getDate() + days,
    date.getHours(), date.getMinutes(), date.getSeconds(), date.getMilliseconds(),
  )
}

export const startOfDay = (date: Date): Date => new Date(date.getFullYear(), date.getMonth(), date.getDate())

export const contains = (range: DateRange, date: Date): boolean =>
  range.start.getTime() <= date.getTime() && date.getTime() < range.end.getTime()

// MARK: - Months

export const monthOf = (date: Date): MonthKey => ({ year: date.getFullYear(), month: date.getMonth() + 1 })

export const nextMonth = (m: MonthKey): MonthKey =>
  m.month === 12 ? { year: m.year + 1, month: 1 } : { year: m.year, month: m.month + 1 }

export const previousMonth = (m: MonthKey): MonthKey =>
  m.month === 1 ? { year: m.year - 1, month: 12 } : { year: m.year, month: m.month - 1 }

export const compareMonths = (a: MonthKey, b: MonthKey): number => a.year - b.year || a.month - b.month

export const sameMonth = (a: MonthKey, b: MonthKey): boolean => compareMonths(a, b) === 0

export const monthInterval = (m: MonthKey): DateRange => ({
  start: new Date(m.year, m.month - 1, 1),
  end: new Date(m.year, m.month, 1),
})

export const monthContains = (m: MonthKey, date: Date): boolean => contains(monthInterval(m), date)

// MARK: - Scopes (week / month / year)

/** `firstWeekday` uses Foundation's numbering: 1 = Sunday … 7 = Saturday. */
export function rangeFor(scope: DateRangeScope, date: Date, firstWeekday = 1): DateRange {
  switch (scope) {
    case 'week': {
      const day = startOfDay(date)
      const offset = (day.getDay() - (firstWeekday - 1) + 7) % 7
      const start = addDays(day, -offset)
      return { start, end: addDays(start, 7) }
    }
    case 'month':
      return monthInterval(monthOf(date))
    case 'year':
      return { start: new Date(date.getFullYear(), 0, 1), end: new Date(date.getFullYear() + 1, 0, 1) }
  }
}

/** Moves a range by whole units, recomputed from the shifted start. */
export function shifted(range: DateRange, steps: number, scope: DateRangeScope, firstWeekday = 1): DateRange {
  if (steps === 0) return range
  const start =
    scope === 'week' ? addDays(range.start, steps * 7)
    : scope === 'month' ? addMonths(range.start, steps)
    : addYears(range.start, steps)
  return rangeFor(scope, start, firstWeekday)
}
