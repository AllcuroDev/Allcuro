/** Small "Required" / "Optional" chip shown before a setup step's description. */
export function RequirementTag({ required }: { required: boolean }) {
  return <span className={`p-req-tag ${required ? 'is-required' : 'is-optional'}`}>{required ? 'Required' : 'Optional'}</span>
}
