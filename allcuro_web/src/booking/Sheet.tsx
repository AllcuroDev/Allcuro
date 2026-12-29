import { useEffect, useRef, type ReactNode } from 'react'
import { CloseIcon } from '../components/Icons'

let seq = Date.now()

/**
 * A sheet over the page: slides up from the bottom (or down from the top) on
 * phones, a centred card on wider screens. Escape, the backdrop and the
 * browser's Back button close it.
 */
export function Sheet({
  title,
  subtitle,
  onClose,
  footer,
  from = 'bottom',
  className = '',
  children,
}: {
  title: ReactNode
  subtitle?: ReactNode
  onClose: () => void
  footer?: ReactNode
  from?: 'bottom' | 'top'
  className?: string
  children: ReactNode
}) {
  const close = useRef(onClose)
  useEffect(() => {
    close.current = onClose
  })

  useEffect(() => {
    const token = ++seq
    window.history.pushState({ inApp: true, sheet: token }, '', window.location.href)
    const path = window.location.pathname
    let done = false
    const onPop = () => {
      if (done || window.history.state?.sheet === token) return
      done = true // closing may itself navigate (a sheet kept in the URL), which lands here again
      // Gone to another page (Continue → checkout): it takes the sheet with it; closing would navigate back.
      if (window.location.pathname === path) close.current()
    }
    const onKey = (e: KeyboardEvent) => e.key === 'Escape' && close.current()
    window.addEventListener('popstate', onPop)
    window.addEventListener('keydown', onKey)
    document.body.classList.add('no-scroll')
    return () => {
      window.removeEventListener('popstate', onPop)
      window.removeEventListener('keydown', onKey)
      document.body.classList.remove('no-scroll')
      // Closed by the page itself: drop our history entry. Deferred, so a
      // navigation in the same tick (Continue → checkout) wins.
      setTimeout(() => {
        if (window.history.state?.sheet === token) window.history.back()
      }, 0)
    }
  }, [])

  return (
    <div className={`sheet-overlay sheet-from-${from}`} onClick={(e) => e.target === e.currentTarget && onClose()}>
      <div className={`sheet ${className}`} role="dialog" aria-modal="true" aria-label={typeof title === 'string' ? title : undefined}>
        <div className="sheet-head">
          <div>
            <h2>{title}</h2>
            {subtitle && <p>{subtitle}</p>}
          </div>
          <button type="button" className="icon-btn" onClick={onClose} aria-label="Close">
            <CloseIcon size={20} />
          </button>
        </div>
        <div className="sheet-body">{children}</div>
        {footer && <div className="sheet-foot">{footer}</div>}
      </div>
    </div>
  )
}
