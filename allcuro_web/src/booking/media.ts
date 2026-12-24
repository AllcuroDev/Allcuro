import { useSyncExternalStore } from 'react'

const QUERY = '(max-width: 767px)'

const subscribe = (onChange: () => void) => {
  const m = window.matchMedia(QUERY)
  m.addEventListener('change', onChange)
  return () => m.removeEventListener('change', onChange)
}

/** Phone-sized screen: sheets instead of side panels. */
export const useIsMobile = () => useSyncExternalStore(subscribe, () => window.matchMedia(QUERY).matches)
