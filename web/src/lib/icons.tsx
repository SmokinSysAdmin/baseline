import {
  AlertTriangle, ArrowDownCircle, ArrowDownLeft, ArrowUpRight, Banknote, BarChart3, BedDouble, Bike, BookOpen,
  Briefcase, BriefcaseBusiness, Bus, Calendar, Car, Coffee, CreditCard, Cross, DollarSign, Droplet, Euro, FileText,
  Film, Flame, Footprints, Fuel, Gamepad2, Gift, GraduationCap, Heart, HelpCircle, Home, Info, Landmark, Leaf,
  Lightbulb, Lock, Mail, MoreHorizontal, Music, Phone, Pill, Plane, PoundSterling, Repeat, Scissors, Settings, Shirt,
  ShoppingBag, ShoppingCart, Sparkles, Stethoscope, Tag, Target, TrendingUp, Umbrella, Users, Utensils,
  UtensilsCrossed, Wallet, Wifi, Wine, Wrench, Drama, Inbox, PawPrint, type LucideIcon,
} from 'lucide-react'

// The ledger stores SF Symbol names (the iPhone's icon set). The web draws
// the closest Lucide icon for each; anything unknown gets a tag.
const SYMBOLS: Record<string, LucideIcon> = {
  'airplane': Plane, 'arrow.down.circle.fill': ArrowDownCircle, 'arrow.down.left': ArrowDownLeft,
  'arrow.triangle.2.circlepath': Repeat, 'arrow.up.right': ArrowUpRight, 'bag.fill': ShoppingBag,
  'banknote.fill': Banknote, 'bed.double.fill': BedDouble, 'bicycle': Bike, 'book.fill': BookOpen,
  'briefcase.fill': Briefcase, 'building.columns.fill': Landmark, 'bus': Bus, 'calendar': Calendar,
  'car.fill': Car, 'cart.fill': ShoppingCart, 'case.fill': BriefcaseBusiness, 'chart.bar.fill': BarChart3,
  'chart.line.uptrend.xyaxis': TrendingUp, 'creditcard.fill': CreditCard, 'cross.case.fill': Cross,
  'cup.and.saucer.fill': Coffee, 'doc.text.fill': FileText, 'dollarsign.circle.fill': DollarSign,
  'drop.fill': Droplet, 'ellipsis.circle.fill': MoreHorizontal, 'envelope.fill': Mail,
  'eurosign.circle.fill': Euro, 'exclamationmark.triangle.fill': AlertTriangle, 'figure.walk': Footprints,
  'film.fill': Film, 'flame.fill': Flame, 'fork.knife': Utensils, 'fuelpump.fill': Fuel,
  'gamecontroller.fill': Gamepad2, 'gearshape.fill': Settings, 'gift.fill': Gift, 'giftcard.fill': CreditCard,
  'graduationcap.fill': GraduationCap, 'heart.fill': Heart, 'house.fill': Home, 'info.circle.fill': Info,
  'leaf.fill': Leaf, 'lightbulb.fill': Lightbulb, 'lock.fill': Lock, 'music.note': Music,
  'pawprint.fill': PawPrint, 'person.2.fill': Users, 'phone.fill': Phone, 'pills.fill': Pill,
  'questionmark.circle': HelpCircle, 'scissors': Scissors, 'sparkles': Sparkles,
  'sterlingsign.circle.fill': PoundSterling, 'stethoscope': Stethoscope, 'tag.fill': Tag,
  'takeoutbag.and.cup.and.straw.fill': UtensilsCrossed, 'target': Target, 'theatermasks.fill': Drama,
  'tray': Inbox, 'tshirt.fill': Shirt, 'umbrella.fill': Umbrella, 'wallet.pass.fill': Wallet, 'wifi': Wifi,
  'wineglass.fill': Wine, 'wrench.and.screwdriver.fill': Wrench,
}

/** A round badge with the category's or account's icon in its colour. */
export function SymbolBadge({ symbol, color, size = 34 }: { symbol: string; color: string; size?: number }) {
  const Icon = SYMBOLS[symbol] ?? Tag
  const tint = /^#[0-9a-f]{6}$/i.test(color) ? color : '#5C6B6E'
  return (
    <span className="badge" style={{ width: size, height: size, background: `${tint}33`, color: tint }} aria-hidden>
      <Icon size={size * 0.5} strokeWidth={2.2} />
    </span>
  )
}

export const SYMBOL_NAMES = Object.keys(SYMBOLS)
