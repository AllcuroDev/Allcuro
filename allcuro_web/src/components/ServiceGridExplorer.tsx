import { useState, useMemo, useEffect, useRef } from 'react'
import { ArtTile, IconTile } from './CareIcon'
import { ArrowIcon, CheckIcon, ClockIcon, SearchIcon } from './Icons'
import { ALL_SLUG, categories, categoryById, inCategory, SERVICE_REDIRECTS } from '../data/categories'
import { navigate } from '../router'
import { useCategoryImages, useServices } from '../state/catalog'
import type { Service } from '../data/types'
import { ProsPanel } from '../booking/ProsPanel'
import { Sheet } from '../booking/Sheet'
import { useIsMobile } from '../booking/media'

interface Props {
  initialSlug?: string
  onCategoryChange?: (slug: string) => void
  id?: string
  /** The service whose professionals are shown (desktop: beside the list; phones: instead of it). */
  selectedId?: string | null
  subId?: string | null
  onPick?: (serviceId: string) => void
  onSub?: (subId: string) => void
  onClear?: () => void
}

// "All Services" leads the dock, then each care type (built per render: categories load from Supabase).
const dockItems = () => [
  { id: ALL_SLUG, slug: ALL_SLUG, label: 'All Services', icon: 'see_all' } as { id: string; slug: string; label: string; icon: string; href?: string },
  ...categories.map((c) => ({ id: c.id, slug: c.slug, label: c.label, icon: c.icon, href: c.href })),
]

export function ServiceGridExplorer({
  initialSlug = 'nursing',
  onCategoryChange,
  id = 'services-explorer',
  selectedId,
  subId = null,
  onPick,
  onSub,
  onClear,
}: Props) {
  const mobile = useIsMobile()
  const [changing, setChanging] = useState(false)
  const [activeSlug, setActiveSlug] = useState<string>(initialSlug)
  const [searchQuery, setSearchQuery] = useState('')
  const [activeSubcat, setActiveSubcat] = useState<string>('all')
  const dockRef = useRef<HTMLDivElement>(null)
  const services = useServices()
  const categoryImages = useCategoryImages()

  // On narrow screens the dock scrolls sideways; centre the active tab in it.
  useEffect(() => {
    const dock = dockRef.current
    const tab = dock?.querySelector<HTMLElement>('.dock-tab.is-active')
    if (!dock || !tab) return
    dock.scrollLeft = tab.offsetLeft - (dock.clientWidth - tab.offsetWidth) / 2
  }, [activeSlug])

  const handleCategorySelect = (slug: string) => {
    // Care Centres has no service list of its own — it opens the centres page.
    const href = dockItems().find((c) => c.slug === slug)?.href
    if (href) return navigate(href)
    setActiveSlug(slug)
    setActiveSubcat('all')
    setSearchQuery('')
    onCategoryChange?.(slug)
  }

  const isAll = activeSlug === ALL_SLUG
  const currentCategory = categories.find((c) => c.slug === activeSlug)

  // Filter services by category
  const categoryServices = useMemo(() => {
    if (isAll) return services
    if (!currentCategory) return services
    return services.filter((s) => inCategory(s, currentCategory.id))
  }, [services, isAll, currentCategory])

  // Extract unique subcategories for filter pills
  const subcategories = useMemo(() => {
    const set = new Set<string>()
    categoryServices.forEach((s) => {
      if (s.subcategory) set.add(s.subcategory)
    })
    return ['all', ...Array.from(set)]
  }, [categoryServices])

  // Filter by subcategory and search query
  const filteredServices = useMemo(() => {
    return categoryServices.filter((s) => {
      const matchesSubcat = activeSubcat === 'all' || s.subcategory === activeSubcat
      const q = searchQuery.toLowerCase().trim()
      const matchesSearch =
        !q ||
        s.name.toLowerCase().includes(q) ||
        s.description.toLowerCase().includes(q) ||
        s.subcategory.toLowerCase().includes(q) ||
        s.category.toLowerCase().includes(q) ||
        s.professional.toLowerCase().includes(q)
      return matchesSubcat && matchesSearch
    })
  }, [categoryServices, activeSubcat, searchQuery])

  const selected = selectedId ? services.find((s) => s.id === selectedId) : undefined
  // A service that opens another page (Physiotherapist → the physiotherapy list) goes there.
  const pick = (s: Service) => {
    const to = SERVICE_REDIRECTS[s.id]
    if (to) return navigate(to)
    setChanging(false)
    if (onPick) onPick(s.id)
    else navigate(`/service/${s.id}`)
  }

  // Phones: the chosen service's professionals take the whole screen, with
  // "Change service" opening the category's list from the top.
  if (selected && mobile)
    return (
      <section className="services-explorer-section sx-mobile-pick" id={id}>
        <div className="container">
          <ProsPanel
            key={selected.id}
            service={selected}
            subId={subId}
            onSub={(x) => onSub?.(x)}
            layout="full"
            onClose={() => onClear?.()}
            onChangeService={() => setChanging(true)}
          />
        </div>
        {changing && (
          <Sheet from="top" title="Change service" subtitle={isAll ? 'All Services' : currentCategory?.label} onClose={() => setChanging(false)}>
            <div className="sx-change-list">
              {categoryServices.map((s) => (
                <button key={s.id} type="button" className={`sx-change-item ${s.id === selected.id ? 'is-on' : ''}`} onClick={() => pick(s)}>
                  <IconTile name={s.icon} image={s.imageUrl} wash={(categoryById[s.category] ?? categories[0]).wash} size="40px" />
                  <span className="sx-change-text">
                    <strong>{s.name}</strong>
                    <small>
                      {s.duration} · {s.price}
                    </small>
                  </span>
                  {s.id === selected.id && <CheckIcon size={18} />}
                </button>
              ))}
            </div>
          </Sheet>
        )}
      </section>
    )

  const title = isAll ? 'All Services' : currentCategory?.label
  const blurb = isAll
    ? 'Every nursing, elder care, therapy and doctor service we offer, with prices.'
    : currentCategory?.blurb

  return (
    <section className="services-explorer-section" id={id}>
      <div className="container">
        <div className="category-dock-wrapper" ref={dockRef}>
          <nav className="category-dock" aria-label="Care categories">
            {dockItems().map((c) => {
              const isActive = c.slug === activeSlug
              return (
                <button
                  key={c.slug}
                  type="button"
                  className={`dock-tab ${isActive ? 'is-active' : ''}`}
                  onClick={() => handleCategorySelect(c.slug)}
                  aria-pressed={isActive}
                >
                  <span className="dock-art">
                    <ArtTile image={categoryImages[c.id]} icon={c.icon} size="var(--dock-icon)" />
                  </span>
                  <span className="dock-label">{c.label}</span>
                </button>
              )
            })}
          </nav>
        </div>

        <div className="sx-head">
          <div>
            <h1 className="sx-title">{title}</h1>
            <p className="sx-blurb">{blurb}</p>
          </div>
          <label className="search-input-wrap">
            <SearchIcon size={18} />
            <input
              type="search"
              value={searchQuery}
              onChange={(e) => setSearchQuery(e.target.value)}
              placeholder="Search services"
              className="explorer-search-input"
              aria-label="Search services"
            />
            {searchQuery && (
              <button type="button" className="search-clear-btn" onClick={() => setSearchQuery('')} aria-label="Clear search">
                ×
              </button>
            )}
          </label>
        </div>

        <div className="sx-bar">
          {subcategories.length > 2 ? (
            <div className="subcat-pills" role="group" aria-label="Filter by type">
              {subcategories.map((sub) => (
                <button
                  key={sub}
                  type="button"
                  className={`subcat-pill ${activeSubcat === sub ? 'is-active' : ''}`}
                  onClick={() => setActiveSubcat(sub)}
                  aria-pressed={activeSubcat === sub}
                >
                  {sub === 'all' ? 'All' : sub}
                </button>
              ))}
            </div>
          ) : (
            <span />
          )}
          <span className="sx-count">
            {filteredServices.length} {filteredServices.length === 1 ? 'service' : 'services'}
          </span>
        </div>

        <div className={`sx-layout ${selected ? 'has-pick' : ''}`}>
        <div className="sx-list">
        {filteredServices.length > 0 ? (
          <div className="services-grid">
            {filteredServices.map((service, index) => (
              <ServiceCard
                key={service.id}
                service={service}
                index={index}
                selected={service.id === selected?.id}
                onSelect={() => pick(service)}
              />
            ))}
          </div>
        ) : (
          <div className="no-services-found">
            <p>No services match &ldquo;{searchQuery}&rdquo;</p>
            <button
              type="button"
              className="btn btn-outline"
              onClick={() => {
                setSearchQuery('')
                setActiveSubcat('all')
              }}
            >
              Reset filters
            </button>
          </div>
        )}
        </div>
        {selected && (
          <aside className="sx-pros" aria-label={`${selected.name}: choose a professional`}>
            <ProsPanel key={selected.id} service={selected} subId={subId} onSub={(x) => onSub?.(x)} layout="side" onClose={() => onClear?.()} />
          </aside>
        )}
        </div>
      </div>

    </section>
  )
}

function ServiceCard({ service: s, index, selected, onSelect }: { service: Service; index: number; selected?: boolean; onSelect: () => void }) {
  const cat = categoryById[s.category] ?? categories[0]

  return (
    <button
      type="button"
      className={`service-card spotlight ${selected ? 'is-on' : ''}`}
      aria-pressed={selected}
      style={{ '--i': index % 12 } as React.CSSProperties}
      onClick={onSelect}
      aria-label={`${s.name}, ${s.price}. See professionals`}
    >
      <IconTile name={s.icon} image={s.imageUrl} wash={cat.wash} size="var(--card-icon)" />
      <span className="card-body">
        <span className="card-title">{s.name}</span>
        <span className="card-meta">
          {s.badge && <span className="card-badge">{s.badge}</span>}
          <ClockIcon size={13} />
          <span className="card-meta-text">
            {s.duration} · {s.professional}
          </span>
        </span>
      </span>
      <span className="card-price">
        {s.price}
        <ArrowIcon size={14} />
      </span>
    </button>
  )
}
