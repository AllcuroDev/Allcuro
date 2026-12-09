import { useState } from 'react'
import { artUrl } from '../lib/artwork'

// Category and service artwork from Supabase Storage (see lib/artwork.ts).
// Nothing is bundled: a shimmer shows while an image loads.

/** A pixel number, or any CSS length (e.g. `clamp(56px, 5vw, 72px)`) for icons that scale with the screen. */
export type IconSize = number | string

const css = (size: IconSize) => (typeof size === 'number' ? `${size}px` : size)
/** `size × factor`, kept fluid when size is a CSS length. */
const scaled = (size: IconSize, factor: number): IconSize =>
  typeof size === 'number' ? Math.round(size * factor) : `calc(${size} * ${factor})`

interface ArtworkProps {
  image?: string
  icon: string
  size: IconSize
  prefer?: 'category' | 'service'
}

/** Artwork from Supabase Storage, with a shimmer until it has loaded. */
export function Artwork({ image, icon, size, prefer }: ArtworkProps) {
  const src = artUrl(image, icon, prefer)
  return <LoadingImage key={src} src={src} size={size} />
}

function LoadingImage({ src, size }: { src: string; size: IconSize }) {
  const [state, setState] = useState<'loading' | 'loaded' | 'failed'>(src ? 'loading' : 'failed')
  return (
    <span
      className={`art-frame${state === 'loading' ? ' is-loading' : ''}${state === 'failed' ? ' is-empty' : ''}`}
      style={{ width: css(size), height: css(size) }}
      aria-hidden="true"
    >
      {src && state !== 'failed' && (
        <img
          src={src}
          alt=""
          loading="lazy"
          decoding="async"
          onLoad={() => setState('loaded')}
          onError={() => setState('failed')}
        />
      )}
    </span>
  )
}

interface TileProps {
  name: string
  image?: string
  wash: string
  size?: IconSize
}

/** Soft-washed tile holding a service's logo. */
export function IconTile({ name, image, wash, size = 56 }: TileProps) {
  return (
    <span className="icon-tile" style={{ width: css(size), height: css(size), background: wash }}>
      <Artwork image={image} icon={name} size={scaled(size, 0.88)} />
    </span>
  )
}

/** Neutral tile holding a category logo (same artwork as the app's home grid). */
export function ArtTile({ image, icon, size = 56 }: { image?: string; icon: string; size?: IconSize }) {
  return (
    <span className="art-tile" style={{ width: css(size), height: css(size) }}>
      <Artwork image={image} icon={icon} prefer="category" size={scaled(size, 0.86)} />
    </span>
  )
}
