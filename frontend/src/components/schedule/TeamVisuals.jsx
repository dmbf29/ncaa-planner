import useLogoColor, { tileBackground } from "../../lib/useLogoColor";

// Small shared pieces for the coach scheduling page: logos, stars, rating badges and team-colored tiles.

export function TeamLogo({ college, className = "h-8 w-8" }) {
  if (college?.logoUrl) {
    return <img src={college.logoUrl} alt="" crossOrigin="anonymous" className={`${className} shrink-0 object-contain`} loading="lazy" />;
  }
  return (
    <span className={`${className} flex shrink-0 items-center justify-center rounded-full bg-charcoal/80 text-[10px] font-bold text-white`}>
      {(college?.abbrev || college?.name || "?").slice(0, 4)}
    </span>
  );
}

export function Stars({ value, className = "h-3 w-3" }) {
  if (value == null) return null;
  return (
    <span className="inline-flex items-center gap-px" aria-label={`${value} stars`}>
      {[0, 1, 2, 3, 4].map((index) => {
        const fill = Math.max(0, Math.min(1, value - index));
        return (
          <span key={index} className={`relative inline-block ${className}`}>
            <svg viewBox="0 0 20 20" className="absolute inset-0 h-full w-full fill-current opacity-30">
              <path d="M10 1.5l2.6 5.4 5.9.8-4.3 4.1 1 5.9L10 14.9l-5.2 2.8 1-5.9L1.5 7.7l5.9-.8z" />
            </svg>
            {fill > 0 && (
              <span className="absolute inset-0 overflow-hidden" style={{ width: `${fill * 100}%` }}>
                <svg viewBox="0 0 20 20" className={`${className} fill-current`}>
                  <path d="M10 1.5l2.6 5.4 5.9.8-4.3 4.1 1 5.9L10 14.9l-5.2 2.8 1-5.9L1.5 7.7l5.9-.8z" />
                </svg>
              </span>
            )}
          </span>
        );
      })}
    </span>
  );
}

export function RatingBadge({ label, value, size = "md" }) {
  const dims = size === "lg" ? "h-16 w-16 text-2xl" : "h-12 w-12 text-lg";
  return (
    <div className={`flex ${dims} flex-col items-center justify-center rounded-full border-2 border-white/80 font-varsity leading-none text-white`}>
      <span>{value ?? "–"}</span>
      <span className="mt-0.5 font-sans text-[9px] font-bold tracking-wider text-white/80">{label}</span>
    </div>
  );
}

export function RankBubble({ option, className = "" }) {
  if (!option.ranked) return null;
  return (
    <span
      className={`flex h-6 min-w-6 items-center justify-center rounded-full border border-white/70 bg-black/40 px-1 text-[11px] font-bold text-white ${className}`}
    >
      {option.rank ?? "R"}
    </span>
  );
}

// A team on its own color, like the game's picker grid.
export function ColorPanel({ college, className = "", children, style = {}, text = false }) {
  const color = useLogoColor(college?.logoUrl);
  return (
    <div className={className} style={{ background: tileBackground(color, { text }), ...style }}>
      {children}
    </div>
  );
}
