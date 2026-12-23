import { useEffect, useState } from 'react'
import { supabase } from '../lib/supabase'

// Doctors choose the Doctor Care services they offer and, under each, the
// sub-services (areas of specialisation) they take — at sign-up and in their
// public profile. Saved to public.partner_offerings (+ sub_service_ids) through
// public.partner_set_services; customers are only offered a doctor for what
// they ticked.

export const DOCTOR_CATEGORY = 'Doctor Care'

export interface DoctorCatalogService {
  id: string
  name: string
  category_id: string
  extra_category_ids: string[] | null
  sub_services: { id: string; name: string; detail?: string }[] | null
}

/** serviceId → ticked sub-service ids. */
export type ServicePicks = Record<string, string[]>

const inDoctorCare = (s: DoctorCatalogService) => s.category_id === DOCTOR_CATEGORY || (s.extra_category_ids ?? []).includes(DOCTOR_CATEGORY)

/** Live Doctor Care services with their sub-services. null while loading. */
export function useDoctorCatalog(): DoctorCatalogService[] | null {
  const [list, setList] = useState<DoctorCatalogService[] | null>(null)
  useEffect(() => {
    if (!supabase) return
    let live = true
    void supabase
      .from('services')
      .select('id, name, category_id, extra_category_ids, sub_services')
      .eq('is_active', true)
      .order('sort_order')
      .then(({ data }) => {
        if (live) setList(((data ?? []) as DoctorCatalogService[]).filter(inDoctorCare))
      })
    return () => {
      live = false
    }
  }, [])
  return supabase ? list : []
}

export const subsOf = (s: DoctorCatalogService) => (Array.isArray(s.sub_services) ? s.sub_services : [])

/** What's still missing ('' = fine): at least one service, and an area under each service that has areas. */
export function picksProblem(catalog: DoctorCatalogService[], picks: ServicePicks): string {
  const chosen = catalog.filter((s) => s.id in picks)
  if (!chosen.length) return 'Choose at least one service you offer.'
  const bare = chosen.find((s) => subsOf(s).length > 0 && !(picks[s.id] ?? []).length)
  return bare ? `Tick at least one area under ${bare.name}.` : ''
}

/** Names for partners.specialisations (shown as tags to families): the ticked areas, else the service. */
export function picksToTags(catalog: DoctorCatalogService[], picks: ServicePicks): string[] {
  return catalog
    .filter((s) => s.id in picks)
    .flatMap((s) => {
      const subs = subsOf(s).filter((x) => (picks[s.id] ?? []).includes(x.id))
      return subs.length ? subs.map((x) => x.name) : [s.name]
    })
}

/** Saves the partner's catalog services + ticks; returns the saved picks. */
export async function saveServicePicks(partnerId: string, picks: ServicePicks): Promise<ServicePicks> {
  if (!supabase) return picks
  const { data, error } = await supabase.rpc('partner_set_services', {
    p_partner: partnerId,
    p_services: Object.entries(picks).map(([serviceId, subIds]) => ({ serviceId, subIds })),
  })
  if (error) throw new Error(error.message)
  return Object.fromEntries(((data ?? []) as { service_id: string; sub_service_ids: string[] | null }[]).map((o) => [o.service_id, o.sub_service_ids ?? []]))
}

