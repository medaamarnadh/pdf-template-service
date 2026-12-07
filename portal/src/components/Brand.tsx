/** Formcast logo: a tile whose "F" is built from form fields — the top field filled (teal) and cast outward. */
export function BrandMark({ size = 28 }: { size?: number }) {
  return (
    <svg className="brand-mark" width={size} height={size} viewBox="0 0 32 32" aria-hidden="true" focusable="false">
      <rect width="32" height="32" rx="8" fill="var(--brand-tile)" stroke="var(--brand-edge)" />
      <rect x="9" y="8" width="4" height="16" rx="2" fill="#FFFFFF" />
      <rect x="9" y="8" width="13" height="4" rx="2" fill="#3FBBA6" />
      <circle cx="25.5" cy="10" r="1.6" fill="#3FBBA6" opacity=".55" />
      <rect x="9" y="15" width="9" height="4" rx="2" fill="#FFFFFF" />
    </svg>)
}

export default function Brand({ size = 28, tagline = false }: { size?: number; tagline?: boolean }) {
  return (
    <span className="brand">
      <BrandMark size={size} />
      <span className="brand-text">
        <span className="brand-name" style={{ fontSize: Math.round(size * 0.64) }}>form<em>cast</em></span>
        {tagline && <span className="brand-tag">Map once. Fill every PDF from JSON.</span>}
      </span>
    </span>)
}
