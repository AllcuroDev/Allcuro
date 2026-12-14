import { useEffect, useState } from 'react'
import { enablePush, syncPush, usePushPermission, type PushApp } from '../lib/push'

// "Turn on notifications" strip inside a notifications panel (customer bell and
// partner portal bell). Renders nothing when push is off in this build, the
// browser can't do it, or the visitor already answered the browser prompt.
// While mounted it also keeps an already-granted browser registered for [app].
export function PushPrompt({ app, className = 'push-prompt' }: { app: PushApp; className?: string }) {
  const permission = usePushPermission()
  const [busy, setBusy] = useState(false)
  const [failed, setFailed] = useState(false)

  useEffect(() => {
    void syncPush(app)
  }, [app])

  if (permission === 'denied' && failed) {
    return <p className={className}>Notifications are blocked. Allow them for this site in your browser settings.</p>
  }
  if (permission !== 'default') return null

  const turnOn = async () => {
    setBusy(true)
    const ok = await enablePush(app)
    setBusy(false)
    setFailed(!ok)
  }

  return (
    <div className={className}>
      <span>
        {app === 'partner'
          ? 'Get new visits and approvals even when this tab is closed.'
          : 'Get booking updates even when this tab is closed.'}
      </span>
      <button type="button" disabled={busy} onClick={() => void turnOn()}>
        {busy ? 'Turning on…' : 'Turn on notifications'}
      </button>
    </div>
  )
}
