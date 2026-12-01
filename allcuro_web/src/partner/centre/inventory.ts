import { useEffect } from 'react'
import { persistedStore } from '../../lib/store'
import { supabase } from '../../lib/supabase'
import { toast } from '../../lib/toast'
import { usePartnerSession } from '../session'
import type { BedSlot, EquipmentCategory, EquipmentCondition, EquipmentItem, Room, StaffMember, StaffRoleType } from './data'

// The centre's rooms, care staff and equipment — public.centre_rooms /
// centre_staff / centre_equipment (supabase/FEATURES_API.md), scoped to the
// centre's partners row. Loaded when the portal opens (and when the tab comes
// back into view), written through on every change. The local copy is only a
// cache so pages render instantly; partners.total_beds / beds_available follow
// the rooms through a database trigger.
//
// Built without Supabase the lists just live in this browser.

export interface InventoryState {
  partnerId: string | null
  phase: 'idle' | 'loading' | 'ready' | 'error' | 'offline'
  rooms: Room[]
  staff: StaffMember[]
  equipment: EquipmentItem[]
}

const EMPTY: InventoryState = { partnerId: null, phase: 'idle', rooms: [], staff: [], equipment: [] }

export const inventoryStore = persistedStore<InventoryState>('partner.centre.v3.inventory', EMPTY)

// ---------------------------------------------------------------- row mapping

interface RoomRow {
  id: string
  partner_id: string
  ward: string
  room_number: string
  rate_per_day: number | string
  amenities: string[] | null
  beds: unknown
  sort_order: number
}

interface StaffRow {
  id: string
  partner_id: string
  name: string
  role_type: StaffRoleType
  qualification: string
  experience_years: number
  ratio: string
  shift_rate: number | string
  is_certified: boolean
  certificate_expiring: boolean
}

interface EquipmentRow {
  id: string
  partner_id: string
  title: string
  category: EquipmentCategory
  condition: EquipmentCondition
  daily_rate: number | string
  monthly_rate: number | string
  deposit_amount: number | string
  stock_quantity: number
  specifications: string
  is_available: boolean
}

const num = (v: unknown) => (typeof v === 'number' ? v : Number(v) || 0)

const bedsFrom = (raw: unknown): BedSlot[] =>
  Array.isArray(raw)
    ? raw
        .filter((b): b is Record<string, unknown> => !!b && typeof b === 'object')
        .map((b, i) => ({ id: String(b.id ?? `bed-${i + 1}`), label: String(b.label ?? `Bed ${i + 1}`), occupied: b.occupied === true }))
    : []

const roomFrom = (r: RoomRow): Room => ({
  id: r.id,
  ward: r.ward,
  roomNumber: r.room_number,
  rate: num(r.rate_per_day),
  amenities: r.amenities ?? [],
  beds: bedsFrom(r.beds),
})

const roomTo = (r: Room) => ({
  ward: r.ward,
  room_number: r.roomNumber,
  rate_per_day: r.rate,
  amenities: r.amenities,
  beds: r.beds.map((b) => ({ id: b.id, label: b.label, occupied: b.occupied })),
})

const staffFrom = (r: StaffRow): StaffMember => ({
  id: r.id,
  name: r.name,
  roleType: r.role_type,
  qualification: r.qualification,
  experienceYears: r.experience_years,
  ratio: r.ratio,
  shiftRate: num(r.shift_rate),
  isCertified: r.is_certified,
  certificateExpiring: r.certificate_expiring,
})

const staffTo = (m: StaffMember) => ({
  name: m.name,
  role_type: m.roleType,
  qualification: m.qualification,
  experience_years: Math.max(0, Math.round(m.experienceYears)),
  ratio: m.ratio,
  shift_rate: m.shiftRate,
  is_certified: m.isCertified,
  certificate_expiring: m.certificateExpiring,
})

const equipmentFrom = (r: EquipmentRow): EquipmentItem => ({
  id: r.id,
  title: r.title,
  category: r.category,
  condition: r.condition,
  dailyRate: num(r.daily_rate),
  monthlyRate: num(r.monthly_rate),
  depositAmount: num(r.deposit_amount),
  stockQuantity: r.stock_quantity,
  specifications: r.specifications,
  isAvailable: r.is_available,
})

const equipmentTo = (e: EquipmentItem) => ({
  title: e.title,
  category: e.category,
  condition: e.condition,
  daily_rate: e.dailyRate,
  monthly_rate: e.monthlyRate,
  deposit_amount: e.depositAmount,
  stock_quantity: Math.max(0, Math.round(e.stockQuantity)),
  specifications: e.specifications,
  is_available: e.isAvailable,
})

// ---------------------------------------------------------------- load / sync

async function load(partnerId: string) {
  if (!supabase) return
  const [rooms, staff, equipment] = await Promise.all([
    supabase.from('centre_rooms').select('id, partner_id, ward, room_number, rate_per_day, amenities, beds, sort_order').eq('partner_id', partnerId).order('sort_order').order('created_at'),
    supabase.from('centre_staff').select('id, partner_id, name, role_type, qualification, experience_years, ratio, shift_rate, is_certified, certificate_expiring').eq('partner_id', partnerId).order('created_at'),
    supabase.from('centre_equipment').select('id, partner_id, title, category, condition, daily_rate, monthly_rate, deposit_amount, stock_quantity, specifications, is_available').eq('partner_id', partnerId).order('created_at'),
  ])
  if (inventoryStore.get().partnerId !== partnerId) return
  const error = rooms.error ?? staff.error ?? equipment.error
  if (error) {
    console.warn('Centre inventory not loaded:', error.message)
    inventoryStore.set((s) => ({ ...s, phase: 'error' }))
    return
  }
  inventoryStore.set({
    partnerId,
    phase: 'ready',
    rooms: ((rooms.data ?? []) as RoomRow[]).map(roomFrom),
    staff: ((staff.data ?? []) as StaffRow[]).map(staffFrom),
    equipment: ((equipment.data ?? []) as EquipmentRow[]).map(equipmentFrom),
  })
}

function startSync(partnerId: string | null): () => void {
  const prev = inventoryStore.get()
  if (!supabase) {
    inventoryStore.set((s) => ({ ...s, phase: 'offline' }))
    return () => {}
  }
  if (!partnerId) {
    inventoryStore.set({ ...EMPTY, phase: 'ready' })
    return () => {}
  }
  // Keep the cache for this centre (instant render); drop another account's.
  inventoryStore.set(prev.partnerId === partnerId ? { ...prev, phase: 'loading' } : { ...EMPTY, partnerId, phase: 'loading' })
  void load(partnerId)
  // Reload after any pending writes so a refresh never undoes an edit in flight.
  const onVisible = () => document.visibilityState === 'visible' && void chain.then(() => load(partnerId))
  document.addEventListener('visibilitychange', onVisible)
  return () => document.removeEventListener('visibilitychange', onVisible)
}

/** Mounted once by PartnerApp for centres. */
export function CentreInventorySync() {
  const s = usePartnerSession()
  const partnerId = s.isLoggedIn && s.role === 'centre' ? (s.partnerIds?.centre ?? null) : null
  useEffect(() => startSync(partnerId), [partnerId])
  return null
}

// ---------------------------------------------------------------- write-through

type Table = 'centre_rooms' | 'centre_staff' | 'centre_equipment'
type Op = { kind: 'insert'; row: Record<string, unknown> } | { kind: 'update'; id: string; row: Record<string, unknown> } | { kind: 'delete'; id: string }

let chain: Promise<unknown> = Promise.resolve()

/**
 * Applies a change locally right away, then writes it to the table (in order).
 * If the database refuses, the lists are reloaded from it and the error shown.
 */
function write(table: Table, op: Op) {
  const partnerId = inventoryStore.get().partnerId
  if (!supabase || !partnerId) return
  const db = supabase
  chain = chain.then(async () => {
    const q = db.from(table)
    const { error } =
      op.kind === 'insert'
        ? await q.insert({ ...op.row, partner_id: partnerId })
        : op.kind === 'update'
          ? await q.update(op.row).eq('id', op.id).eq('partner_id', partnerId)
          : await q.delete().eq('id', op.id).eq('partner_id', partnerId)
    if (error) {
      console.warn(`${table} not saved:`, error.message)
      toast(`Couldn’t save that change: ${error.message}`, 'danger')
      await load(partnerId)
    }
  })
}

const uuid = () =>
  typeof crypto !== 'undefined' && 'randomUUID' in crypto
    ? crypto.randomUUID()
    : 'xxxxxxxx-xxxx-4xxx-yxxx-xxxxxxxxxxxx'.replace(/[xy]/g, (c) => {
        const r = (Math.random() * 16) | 0
        return (c === 'x' ? r : (r & 0x3) | 0x8).toString(16)
      })

export const newRowId = uuid

// Rooms
export function insertRoom(room: Room) {
  const sortOrder = inventoryStore.get().rooms.length
  inventoryStore.set((s) => ({ ...s, rooms: [...s.rooms, room] }))
  write('centre_rooms', { kind: 'insert', row: { id: room.id, ...roomTo(room), sort_order: sortOrder } })
}

export function patchRoom(id: string, fn: (r: Room) => Room) {
  const current = inventoryStore.get().rooms.find((r) => r.id === id)
  if (!current) return
  const next = fn(current)
  inventoryStore.set((s) => ({ ...s, rooms: s.rooms.map((r) => (r.id === id ? next : r)) }))
  write('centre_rooms', { kind: 'update', id, row: roomTo(next) })
}

export function deleteRoom(id: string) {
  inventoryStore.set((s) => ({ ...s, rooms: s.rooms.filter((r) => r.id !== id) }))
  write('centre_rooms', { kind: 'delete', id })
}

// Staff
export function insertStaff(m: StaffMember) {
  inventoryStore.set((s) => ({ ...s, staff: [...s.staff, m] }))
  write('centre_staff', { kind: 'insert', row: { id: m.id, ...staffTo(m) } })
}

export function patchStaff(id: string, fn: (m: StaffMember) => StaffMember) {
  const current = inventoryStore.get().staff.find((m) => m.id === id)
  if (!current) return
  const next = fn(current)
  inventoryStore.set((s) => ({ ...s, staff: s.staff.map((m) => (m.id === id ? next : m)) }))
  write('centre_staff', { kind: 'update', id, row: staffTo(next) })
}

export function deleteStaff(id: string) {
  inventoryStore.set((s) => ({ ...s, staff: s.staff.filter((m) => m.id !== id) }))
  write('centre_staff', { kind: 'delete', id })
}

// Equipment
export function insertEquipment(e: EquipmentItem) {
  inventoryStore.set((s) => ({ ...s, equipment: [...s.equipment, e] }))
  write('centre_equipment', { kind: 'insert', row: { id: e.id, ...equipmentTo(e) } })
}

export function patchEquipment(id: string, fn: (e: EquipmentItem) => EquipmentItem) {
  const current = inventoryStore.get().equipment.find((e) => e.id === id)
  if (!current) return
  const next = fn(current)
  inventoryStore.set((s) => ({ ...s, equipment: s.equipment.map((e) => (e.id === id ? next : e)) }))
  write('centre_equipment', { kind: 'update', id, row: equipmentTo(next) })
}

export function deleteEquipment(id: string) {
  inventoryStore.set((s) => ({ ...s, equipment: s.equipment.filter((e) => e.id !== id) }))
  write('centre_equipment', { kind: 'delete', id })
}
