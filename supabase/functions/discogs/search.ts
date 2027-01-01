// Recherche d'un disque par code-barres dans Discogs. Sans dépendance à Deno : testable avec Node.

export type Release = {
  title: string;
  year: string;
  format: string[];
  format_quantity: number;
  label: string[];
  genre: string[];
  cover_image: string;
  thumb: string;
  /** Code-barres de l'édition, chiffres seuls ; vide si Discogs ne le connaît pas. */
  barcode: string;
};

/** Identifiants de l'application créée sur Discogs (« Consumer Key » et « Consumer Secret »). */
export type Credentials = { key: string; secret: string };

export class DiscogsError extends Error {
  status: number;
  constructor(status: number) {
    super(`Discogs a répondu ${status}`);
    this.status = status;
  }
}

const digits = (s: string) => s.replace(/\D/g, "").replace(/^0+/, "");

/** Le même code peut être enregistré en UPC (12 chiffres) ou en EAN-13 (un zéro devant). */
export function variants(code: string): string[] {
  const other = code.length === 13 && code.startsWith("0")
    ? code.slice(1)
    : code.length === 12
    ? `0${code}`
    : null;
  return other ? [code, other] : [code];
}

// deno-lint-ignore no-explicit-any
async function search(params: Record<string, string>, { key, secret }: Credentials, fetcher: typeof fetch): Promise<any[]> {
  const query = new URLSearchParams({ type: "release", ...params });
  const res = await fetcher(`https://api.discogs.com/database/search?${query}`, {
    headers: {
      "Authorization": `Discogs key=${key}, secret=${secret}`,
      "User-Agent": "MaBibliotheque/2.5 +https://github.com/oolon31/mablibliotheque",
    },
    signal: AbortSignal.timeout(8000),
  });
  if (!res.ok) throw new DiscogsError(res.status);
  return (await res.json()).results ?? [];
}

// deno-lint-ignore no-explicit-any
const toRelease = (r: any): Release => ({
  title: r.title ?? "",
  year: String(r.year ?? ""),
  format: r.format ?? [],
  format_quantity: r.format_quantity ?? 1,
  label: r.label ?? [],
  genre: r.genre ?? [],
  cover_image: r.cover_image ?? "",
  thumb: r.thumb ?? "",
  // La liste mêle codes-barres et gravures de matrice : on garde le premier UPC ou EAN.
  barcode: (Array.isArray(r.barcode) ? r.barcode : [])
    .map((c: unknown) => String(c).replace(/[\s-]/g, ""))
    .find((c: string) => /^\d{12,13}$/.test(c)) ?? "",
});

export async function searchBarcode(
  code: string,
  credentials: Credentials,
  fetcher: typeof fetch = fetch,
): Promise<Release[]> {
  for (const variant of variants(code)) {
    const found = (await search({ per_page: "25", barcode: variant }, credentials, fetcher)).filter((r) => {
      // Quand Discogs donne les codes de la fiche, l'un d'eux doit être le nôtre.
      const codes = Array.isArray(r.barcode) ? r.barcode : [];
      return codes.length === 0 || codes.some((c: unknown) => digits(String(c)) === digits(code));
    });
    if (found.length > 0) return found.map(toRelease);
  }
  return [];
}

/** Recherche à la main : vinyles par titre et/ou artiste. */
export async function searchTitle(
  title: string,
  artist: string,
  credentials: Credentials,
  fetcher: typeof fetch = fetch,
): Promise<Release[]> {
  const params: Record<string, string> = { per_page: "50", format: "Vinyl" };
  if (title) params.release_title = title;
  if (artist) params.artist = artist;
  return (await search(params, credentials, fetcher)).map(toRelease);
}
