import { loginPrompt } from '../state/auth'
import { AuthShell } from './AuthShell'
import { LoginForm } from './LoginForm'
import { Screen } from './ui'
import { toast } from '../lib/toast'

/**
 * The app's QuickLoginSheet as a full page: opened by `requireLogin()` when a
 * guest tries to book. Back returns to the form they were filling in.
 */
export function LoginDialog() {
  const prompt = loginPrompt.use()
  if (!prompt) return null

  const close = () => loginPrompt.set(null)

  return (
    <Screen title={prompt.title} plain onClose={close}>
      <AuthShell>
        <LoginForm
          headingId="login-dlg-title"
          title={prompt.title}
          subtitle={prompt.subtitle}
          onDone={() => {
            const action = prompt.onSuccess
            close()
            toast('✓ Signed in. You can now continue booking.')
            // Let this page's history entry go first, so a navigation lands after it.
            let ran = false
            const run = () => {
              if (ran) return
              ran = true
              window.removeEventListener('popstate', run)
              action?.()
            }
            window.addEventListener('popstate', run)
            setTimeout(run, 400)
          }}
        />
      </AuthShell>
    </Screen>
  )
}
