import { lazy, Suspense, useEffect, type ReactNode } from 'react'
import { ActiveVisitBar } from './components/ActiveVisitBar'
import { Header } from './components/Header'
import { Hero, TrustBand } from './components/Hero'
import { CentresAndAdvice, ExpressBanner } from './components/HomeSections'
import { LoginDialog } from './components/LoginDialog'
import { Faq, Footer, HowItWorks } from './components/Sections'
import { Toaster } from './components/ui'
import { ALL_SLUG, categories, categoryById, serviceHref, servicePickPath } from './data/categories'
import { centreById, equipmentById, nurseById } from './data/providers'
import { getServices } from './state/catalog'
import { useContentStatus } from './state/content'
import { autoDetectLocation } from './state/location'
import { PageLoading } from './components/ui'
import { LoginPage, ProfilePage } from './pages/AccountPages'
import { BookingDetailPage, BookingsPage } from './pages/BookingsPages'
import { ReceiptPage } from './pages/ReceiptPage'
import { CategoryPage, NotFound } from './pages/CategoryPage'
import { CentreBookingPage, CentrePage, CentresPage } from './pages/CentresPages'
import { EquipmentPage } from './pages/EquipmentPages'
import { CheckoutPage } from './pages/CheckoutPage'
import { Redirect } from './components/Redirect'
import { CentresComingSoonPage, MedicinesComingSoonPage } from './pages/ComingSoonPage'
import { features } from './data/features'
import { DeleteAccountPage, PrivacyPage, TermsPage } from './pages/LegalPages'
import { NursePage, NursesPage } from './pages/NursesPages'
import { useReveal, useSpotlight } from './motion'
import { usePath } from './router'

// The partner portal is its own experience (no customer header/footer) and its own chunk.
const PartnerApp = lazy(() => import('./partner/PartnerApp'))

const HOME_TITLE = 'ALLCURO — Home Nursing & Elder Care'

function Home() {
  return (
    <>
      {/* Same order as the app's home screen. How it works is hidden on phones (home.css), as asked. */}
      <Hero />
      <ExpressBanner />
      <CentresAndAdvice />
      <TrustBand />
      <HowItWorks />
      <Faq />
      <ActiveVisitBar />
    </>
  )
}

/** Where an old `/book-nurse?…` link goes now. */
function oldBookingTarget() {
  const q = new URLSearchParams(window.location.search)
  const service = q.get('service')
  const nurse = q.get('nurse')
  if (service) return `/service/${encodeURIComponent(service)}${q.get('sub') ? `?sub=${encodeURIComponent(q.get('sub')!)}` : ''}`
  if (nurse) return `/nurses/${encodeURIComponent(nurse)}`
  return q.get('kind') === 'doctor' ? '/services/doctor-care' : '/services/nursing'
}

/** Path patterns → page + tab title. The first match wins. */
const routes: { pattern: RegExp; page: (id: string) => ReactNode; title: (id: string) => string | undefined }[] = [
  {
    pattern: /^\/services\/([\w-]+)$/,
    page: (slug) => <CategoryPage key={slug} slug={slug} />,
    title: (slug) => {
      const label = slug === ALL_SLUG ? 'All Services' : categories.find((c) => c.slug === slug)?.label
      return label && `${label} at Home`
    },
  },
  {
    pattern: /^\/service\/([\w-]+)$/,
    // A service opens its category with the service picked (its professionals beside the list);
    // a redirected one (e.g. Physiotherapist → /services/physiotherapy) shows that page.
    page: (id) => {
      const to = serviceHref(id)
      if (to.startsWith('/services/')) return <Redirect to={to} />
      const s = getServices().find((x) => x.id === id)
      const slug = s && categoryById[s.category]?.slug
      return slug ? <Redirect to={servicePickPath(slug, id, new URLSearchParams(window.location.search).get('sub'))} /> : <NotFound />
    },
    title: (id) => getServices().find((s) => s.id === id)?.name,
  },
  // Old booking links: choosing now happens on the service and professional pages.
  { pattern: /^\/book-nurse$/, page: () => <Redirect to={oldBookingTarget()} />, title: () => 'Book a Home Visit' },
  { pattern: /^\/checkout$/, page: () => <CheckoutPage />, title: () => 'Checkout' },
  { pattern: /^\/nurses$/, page: () => <NursesPage />, title: () => 'Verified Nurses' },
  { pattern: /^\/nurses\/([\w-]+)$/, page: (id) => <NursePage id={id} />, title: (id) => nurseById(id)?.name },
  // Care centre booking isn't live yet (features.centres): every centre page shows "Coming soon".
  ...(features.centres
    ? []
    : [{ pattern: /^\/centres(\/.*)?$/, page: () => <CentresComingSoonPage />, title: () => 'Care Centres — Coming Soon' }]),
  { pattern: /^\/centres$/, page: () => <CentresPage />, title: () => 'Care Centres' },
  { pattern: /^\/centres\/([\w-]+)$/, page: (id) => <CentrePage id={id} />, title: (id) => centreById(id)?.name },
  {
    pattern: /^\/centres\/([\w-]+)\/book$/,
    page: (id) => <CentreBookingPage key={id} id={id} />,
    title: () => 'Care Centre Admission',
  },
  { pattern: /^\/equipment$/, page: () => <EquipmentPage />, title: () => 'Medical Equipment on Rent' },
  {
    pattern: /^\/equipment\/([\w-]+)\/rent$/,
    page: (id) => <Redirect to={`/equipment?rent=${encodeURIComponent(id)}`} />,
    title: (id) => equipmentById(id) && `Rent ${equipmentById(id)!.name}`,
  },
  // Medicine ordering isn't live yet: both pages show "Coming soon".
  { pattern: /^\/medicines(\/cart)?$/, page: () => <MedicinesComingSoonPage />, title: () => 'Order Medicines — Coming Soon' },
  { pattern: /^\/bookings$/, page: () => <BookingsPage />, title: () => 'My Bookings' },
  { pattern: /^\/bookings\/([\w-]+)$/, page: (id) => <BookingDetailPage key={id} id={id} />, title: (id) => `Booking ${id}` },
  { pattern: /^\/bookings\/([\w-]+)\/receipt$/, page: (id) => <ReceiptPage key={id} id={id} />, title: () => 'Payment receipt' },
  { pattern: /^\/login$/, page: () => <LoginPage />, title: () => 'Sign in' },
  { pattern: /^\/profile$/, page: () => <ProfilePage />, title: () => 'My Profile' },
  { pattern: /^\/privacy$/, page: () => <PrivacyPage />, title: () => 'Privacy Policy' },
  { pattern: /^\/terms$/, page: () => <TermsPage />, title: () => 'Terms & Conditions' },
  { pattern: /^\/delete-account$/, page: () => <DeleteAccountPage />, title: () => 'Delete Account' },
]

export default function App() {
  const path = usePath().replace(/(.)\/$/, '$1')
  if (path === '/partner' || path.startsWith('/partner/'))
    return (
      <Suspense fallback={null}>
        <PartnerApp />
      </Suspense>
    )
  return <CustomerSite path={path} />
}

function CustomerSite({ path }: { path: string }) {
  useReveal(path)
  useSpotlight()
  // Every page reads data loaded from Supabase; re-render them all once it arrives.
  const status = useContentStatus()
  // Find the visitor's location as soon as the site opens.
  useEffect(() => autoDetectLocation(), [])

  const route = routes.find((r) => r.pattern.test(path))
  const param = route ? (path.match(route.pattern)?.[1] ?? '') : ''

  // On every page change: jump to the #section if one was asked for, else to the top.
  useEffect(() => {
    const target = window.location.hash && document.getElementById(window.location.hash.slice(1))
    if (target) target.scrollIntoView()
    else window.scrollTo({ top: 0, behavior: 'instant' })

    const label = route?.title(param)
    document.title = label ? `${label} — ALLCURO` : HOME_TITLE
  }, [path, route, param, status])

  const bare = path === '/checkout'
  let page
  if (status === 'loading') page = path === '/' ? <Home /> : <PageLoading />
  else if (route) page = route.page(param)
  else if (path === '/') page = <Home />
  else page = <NotFound />

  return (
    <>
      <a href="#main" className="skip-link">
        Skip to content
      </a>
      {/* Checkout is its own minimal page: no site header or footer. */}
      {!bare && <Header />}
      <main id="main">{page}</main>
      {!bare && <Footer />}
      <LoginDialog />
      <Toaster />
    </>
  )
}
