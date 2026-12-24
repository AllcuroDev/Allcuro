import { useEffect } from 'react'
import { navigate } from '../router'

/** Old links: replace this entry with the page that took over. */
export function Redirect({ to }: { to: string }) {
  useEffect(() => navigate(to, { replace: true }), [to])
  return null
}
