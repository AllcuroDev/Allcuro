// Category and service artwork comes only from Supabase Storage (`service-images`
// bucket; the source files are the repo's supabase_icons/).

const storageBase = ((import.meta.env.SUPABASE_URL as string | undefined) ?? '').replace(/\/$/, '')

/** Files in the bucket's `services/` folder. */
const serviceKeys = new Set(['airflow', 'baby', 'baby_bath', 'bandage', 'bath', 'bed', 'blood_drop', 'bottle', 'bp_sugar', 'brain', 'brush', 'caregiver', 'catheter', 'clean', 'clipboard', 'companionship', 'diaper', 'doctor', 'dumbbell', 'ecg', 'feeding', 'grooming', 'heartbeat', 'home_nurse', 'injection', 'iv_drip', 'lungs', 'med_kit', 'med_reminder', 'memory', 'mother', 'mother_baby', 'nasal_tube', 'nebulizer', 'nutrition', 'onesie', 'patch', 'pouch', 'pregnancy', 'scissors', 'sponge_bath', 'toilet', 'urine_bag', 'vitals', 'walker', 'wheelchair'])
/** Files in the bucket's `categories/` folder. */
const categoryKeys = new Set(['care_centre', 'caregiver', 'diagnostics', 'doctor', 'elder_care', 'equipment', 'hospital_companion', 'medicines', 'mother_baby', 'nursing', 'order_medicine', 'physio', 'see_all', 'wellness'])

/**
 * The image to show: the row's own `image_url` when set, else the bucket's file
 * for its icon key — `categories/` first for category tiles, `services/` first
 * for service tiles. '' when there is neither.
 */
export function artUrl(image: string | undefined, key: string, prefer: 'category' | 'service' = 'service'): string {
  if (image) return image
  if (!storageBase || !key) return ''
  const folders = prefer === 'category' ? (['categories', 'services'] as const) : (['services', 'categories'] as const)
  for (const folder of folders) {
    if ((folder === 'services' ? serviceKeys : categoryKeys).has(key)) {
      return `${storageBase}/storage/v1/object/public/service-images/${folder}/${key}.png`
    }
  }
  return ''
}
