import { useEffect } from 'react'
import { Link } from '../components/Link'
import { ServiceGridExplorer } from '../components/ServiceGridExplorer'
import { ALL_SLUG, categories, categoryPath, servicePickPath } from '../data/categories'
import { navigate, useQuery } from '../router'

// Whether the open service was picked from this list (then closing it goes Back to the list).
let pickedHere = false

export function CategoryPage({ slug }: { slug: string }) {
  const isAll = slug === ALL_SLUG
  const category = categories.find((c) => c.slug === slug)
  const serviceId = useQuery('service')
  const subId = useQuery('sub')

  // Phones show the professionals in place of the list: start them at the top.
  useEffect(() => {
    if (serviceId && window.matchMedia('(max-width: 767px)').matches) window.scrollTo({ top: 0 })
  }, [serviceId])

  // /services/care-centres has no service list; send old links to its page.
  const redirect = category?.href
  useEffect(() => {
    if (redirect) navigate(redirect, { replace: true })
  }, [redirect])

  if (!isAll && !category) return <NotFound />
  if (redirect) return null

  return (
    <>
      <div className="container cat-page-crumbs">
        <nav className="crumbs" aria-label="Breadcrumb">
          <Link to="/">Home</Link>
          <span aria-hidden="true">›</span>
          <span aria-current="page">{isAll ? 'All Services' : category!.label}</span>
        </nav>
      </div>

      <ServiceGridExplorer
        initialSlug={slug}
        onCategoryChange={(newSlug) => {
          navigate(categoryPath(newSlug))
        }}
        selectedId={serviceId}
        subId={subId}
        // The first pick adds a history entry (Back returns to the list); switching service replaces it.
        onPick={(id) => {
          if (!serviceId) pickedHere = true
          navigate(servicePickPath(slug, id), { replace: !!serviceId })
        }}
        onSub={(id) => navigate(servicePickPath(slug, serviceId, id), { replace: true })}
        onClear={() => {
          if (pickedHere) window.history.back()
          else navigate(categoryPath(slug), { replace: true })
          pickedHere = false
        }}
      />

    </>
  )
}

export function NotFound() {
  return (
    <div className="container not-found">
      <h1>Page not found</h1>
      <p>This page does not exist. You can see all our services or go back home.</p>
      <div className="hero-actions">
        <Link to={categoryPath(ALL_SLUG)} className="btn btn-primary btn-lg">
          See all services
        </Link>
        <Link to="/" className="btn btn-outline btn-lg">
          Go home
        </Link>
      </div>
    </div>
  )
}
