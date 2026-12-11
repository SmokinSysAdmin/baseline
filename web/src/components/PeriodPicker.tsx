import { ChevronLeft, ChevronRight } from 'lucide-react'

/** "‹ March 2027 ›" with buttons to step back and forward. */
export function PeriodPicker({ label, onPrevious, onNext }: { label: string; onPrevious: () => void; onNext: () => void }) {
  return (
    <div className="period">
      <button className="icon-btn" onClick={onPrevious} aria-label="Previous"><ChevronLeft size={18} /></button>
      <span>{label}</span>
      <button className="icon-btn" onClick={onNext} aria-label="Next"><ChevronRight size={18} /></button>
    </div>
  )
}
