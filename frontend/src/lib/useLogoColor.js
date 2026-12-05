import { useEffect, useState } from "react";

// A team's main color, taken from its logo (colleges have no stored colors): the most common saturated hue among the
// logo's opaque pixels, ignoring near-white and near-black. Logos are served by Cloudinary with CORS open, so they can
// be read through a canvas. Results are cached per URL for the page's lifetime.
const cache = new Map();
const pending = new Map();

function extract(img) {
  const size = 32;
  const canvas = document.createElement("canvas");
  canvas.width = size;
  canvas.height = size;
  const ctx = canvas.getContext("2d", { willReadFrequently: true });
  ctx.drawImage(img, 0, 0, size, size);
  const { data } = ctx.getImageData(0, 0, size, size);
  const bins = new Map();
  let opaque = 0;
  for (let i = 0; i < data.length; i += 4) {
    const [r, g, b, a] = [data[i], data[i + 1], data[i + 2], data[i + 3]];
    if (a < 160) continue;
    opaque += 1;
    const max = Math.max(r, g, b);
    const min = Math.min(r, g, b);
    const value = max / 255;
    const saturation = max === 0 ? 0 : (max - min) / max;
    if (saturation < 0.28 || value < 0.2 || (value > 0.92 && saturation < 0.4)) continue;
    let hue = 0;
    if (max !== min) {
      if (max === r) hue = ((g - b) / (max - min)) % 6;
      else if (max === g) hue = (b - r) / (max - min) + 2;
      else hue = (r - g) / (max - min) + 4;
    }
    const bin = Math.round(((hue * 60 + 360) % 360) / 15);
    const entry = bins.get(bin) || { count: 0, r: 0, g: 0, b: 0 };
    entry.count += 1;
    entry.r += r;
    entry.g += g;
    entry.b += b;
    bins.set(bin, entry);
  }
  let best = null;
  bins.forEach((entry) => {
    if (!best || entry.count > best.count) best = entry;
  });
  if (!best || best.count < opaque * 0.06) return null; // black / white / grey logo
  return [best.r / best.count, best.g / best.count, best.b / best.count].map(Math.round);
}

function load(url) {
  if (pending.has(url)) return pending.get(url);
  const promise = new Promise((resolve) => {
    const img = new Image();
    img.crossOrigin = "anonymous";
    img.onload = () => {
      let color = null;
      try {
        color = extract(img);
      } catch {
        color = null;
      }
      cache.set(url, color);
      resolve(color);
    };
    img.onerror = () => {
      cache.set(url, null);
      resolve(null);
    };
    img.src = url;
  });
  pending.set(url, promise);
  return promise;
}

export default function useLogoColor(url) {
  const [color, setColor] = useState(() => (url ? cache.get(url) ?? null : null));
  useEffect(() => {
    if (!url) return undefined;
    if (cache.has(url)) {
      setColor(cache.get(url));
      return undefined;
    }
    let live = true;
    load(url).then((value) => live && setColor(value));
    return () => {
      live = false;
    };
  }, [url]);
  return color;
}

// Two shades of the team color for a tile background: dark enough that a logo in the same color still stands out.
export function tileBackground(color) {
  if (!color) return "linear-gradient(160deg, #3a3a3a, #1c1c1c)";
  const shade = (factor) => `rgb(${color.map((c) => Math.round(c * factor)).join(",")})`;
  return `linear-gradient(160deg, ${shade(0.62)}, ${shade(0.3)})`;
}
