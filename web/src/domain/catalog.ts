import type { CategoryDraft } from './validation'

// The choices the app's editors offer (ColorPickerGrid, IconCatalog,
// StarterCatalog), so records made on the web look at home on the phone.

export const SWATCHES = [
  '#0F5257', '#166E74', '#2F8E95', '#B9DCDF', '#C8871F', '#E8A33D',
  '#F3C077', '#EFAE3C', '#3FC08C', '#F0736A', '#47585B', '#8A9C9F',
]
export const DEFAULT_SWATCH = '#0F5257'

export interface IconGroup { title: string; icons: { symbol: string; label: string }[] }

const g = (title: string, pairs: [string, string][]): IconGroup =>
  ({ title, icons: pairs.map(([symbol, label]) => ({ symbol, label })) })

export const CATEGORY_ICON_GROUPS: IconGroup[] = [
  g('Food & drink', [['fork.knife', 'Restaurant'], ['cart.fill', 'Groceries'], ['cup.and.saucer.fill', 'Coffee'], ['takeoutbag.and.cup.and.straw.fill', 'Takeout'], ['wineglass.fill', 'Drinks']]),
  g('Transport', [['car.fill', 'Car'], ['fuelpump.fill', 'Fuel'], ['bus', 'Transit'], ['airplane', 'Flights'], ['bicycle', 'Cycling']]),
  g('Home', [['house.fill', 'Housing'], ['bed.double.fill', 'Furnishing'], ['lightbulb.fill', 'Electricity'], ['drop.fill', 'Water'], ['flame.fill', 'Heating'], ['wrench.and.screwdriver.fill', 'Repairs']]),
  g('Health', [['heart.fill', 'Health'], ['cross.case.fill', 'Medical'], ['pills.fill', 'Pharmacy'], ['figure.walk', 'Fitness'], ['stethoscope', 'Clinic']]),
  g('Entertainment', [['gamecontroller.fill', 'Games'], ['film.fill', 'Movies'], ['music.note', 'Music'], ['book.fill', 'Books'], ['theatermasks.fill', 'Events']]),
  g('Bills', [['doc.text.fill', 'Bills'], ['creditcard.fill', 'Card payment'], ['wifi', 'Internet'], ['phone.fill', 'Phone'], ['umbrella.fill', 'Insurance']]),
  g('Income', [['briefcase.fill', 'Salary'], ['dollarsign.circle.fill', 'Payment'], ['chart.bar.fill', 'Investments'], ['gift.fill', 'Gift'], ['arrow.down.circle.fill', 'Deposit']]),
  g('Savings', [['building.columns.fill', 'Bank'], ['lock.fill', 'Locked away'], ['target', 'Goal'], ['leaf.fill', 'Long term'], ['sparkles', 'Windfall']]),
  g('Everything else', [['tag.fill', 'General'], ['graduationcap.fill', 'Education'], ['tshirt.fill', 'Clothing'], ['pawprint.fill', 'Pets'], ['scissors', 'Personal care'], ['ellipsis.circle.fill', 'Other']]),
]

export const ACCOUNT_ICON_GROUPS: IconGroup[] = [
  g('Cash & cards', [['banknote.fill', 'Cash'], ['creditcard.fill', 'Credit card'], ['wallet.pass.fill', 'Wallet'], ['giftcard.fill', 'Gift card']]),
  g('Banking', [['building.columns.fill', 'Bank account'], ['lock.fill', 'Savings vault'], ['chart.line.uptrend.xyaxis', 'Investments'], ['case.fill', 'Business']]),
  g('Currencies', [['dollarsign.circle.fill', 'Dollar'], ['eurosign.circle.fill', 'Euro'], ['sterlingsign.circle.fill', 'Pound']]),
]

const c = (name: string, kind: 'expense' | 'income', symbolName: string, colorHex: string, sortIndex: number): CategoryDraft =>
  ({ name, kind, symbolName, colorHex, sortIndex })

export const STARTER_CATEGORIES: CategoryDraft[] = [
  c('Groceries', 'expense', 'cart.fill', '#1F6F78', 0),
  c('Eating Out', 'expense', 'fork.knife', '#2A8B7A', 1),
  c('Coffee & Snacks', 'expense', 'cup.and.saucer.fill', '#C08A2E', 2),
  c('Getting Around', 'expense', 'bus', '#3C6296', 3),
  c('Fuel & Parking', 'expense', 'fuelpump.fill', '#7A4A86', 4),
  c('Rent & Home', 'expense', 'house.fill', '#2E7391', 5),
  c('Power & Water', 'expense', 'lightbulb.fill', '#A08A33', 6),
  c('Phone & Internet', 'expense', 'wifi', '#56508F', 7),
  c('Health & Pharmacy', 'expense', 'cross.case.fill', '#B14A55', 8),
  c('Sport & Fitness', 'expense', 'figure.walk', '#3E8F4E', 9),
  c('Going Out', 'expense', 'film.fill', '#9C4470', 10),
  c('Clothes', 'expense', 'tshirt.fill', '#C4722F', 11),
  c('Pets', 'expense', 'pawprint.fill', '#6E9440', 12),
  c('Subscriptions', 'expense', 'doc.text.fill', '#BB5A3C', 13),
  c('Pay', 'income', 'briefcase.fill', '#2F7D5B', 20),
  c('Side Work', 'income', 'dollarsign.circle.fill', '#157F86', 21),
  c('Gifts & Refunds', 'income', 'gift.fill', '#D1A03A', 22),
]

/** The browser's regional currency, or USD. */
export function regionCurrency(): string {
  try {
    const region = new Intl.Locale(navigator.language).maximize().region
    const code = region ? REGION_CURRENCY[region] : undefined
    return code ?? 'USD'
  } catch {
    return 'USD'
  }
}

const REGION_CURRENCY: Record<string, string> = {
  US: 'USD', CA: 'CAD', GB: 'GBP', AU: 'AUD', NZ: 'NZD', IE: 'EUR', DE: 'EUR', FR: 'EUR', ES: 'EUR', IT: 'EUR',
  NL: 'EUR', BE: 'EUR', AT: 'EUR', PT: 'EUR', FI: 'EUR', MX: 'MXN', JP: 'JPY', CH: 'CHF', SE: 'SEK', NO: 'NOK',
  DK: 'DKK', IN: 'INR', ZA: 'ZAR', BR: 'BRL', SG: 'SGD', HK: 'HKD', PH: 'PHP',
}

/** Every ISO currency the browser knows, for the currency picker. */
export function currencyCodes(): string[] {
  try {
    return Intl.supportedValuesOf('currency')
  } catch {
    return Object.values(REGION_CURRENCY).filter((v, i, a) => a.indexOf(v) === i).sort()
  }
}
