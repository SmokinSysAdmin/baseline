// Public by design: the URL and publishable key identify the project, and
// row-level security decides what anyone signed in can read or change. The
// same values ship in the iPhone app (Baseline/Sync/BackendConfig.swift).
export const SUPABASE_URL = 'https://pdkoprnfiswltcipdwik.supabase.co'
export const SUPABASE_PUBLISHABLE_KEY = 'sb_publishable_D5txBcKCMoIAjgv6LOqEVw_kHRg1Mms'

/** Email sign-in needs custom SMTP first; see BackendConfig.emailSignInEnabled. */
export const EMAIL_SIGN_IN_ENABLED = false
