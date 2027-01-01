// node --experimental-strip-types --test supabase/functions/tests/search.test.mjs
import assert from "node:assert/strict";
import { test } from "node:test";
import { DiscogsError, searchBarcode, searchTitle, variants } from "../discogs/search.ts";

const fake = (answers, seen = []) => async (url, init) => {
  seen.push({ code: new URL(url).searchParams.get("barcode"), auth: init.headers.Authorization });
  return Response.json({ results: answers[seen.at(-1).code] ?? [] });
};

test("UPC et EAN-13 sont deux écritures du même code", () => {
  assert.deepEqual(variants("093624941422"), ["093624941422", "0093624941422"]);
  assert.deepEqual(variants("0093624941422"), ["0093624941422", "093624941422"]);
  assert.deepEqual(variants("5099902987613"), ["5099902987613"]);
});

test("essaie l'autre écriture quand la première ne donne rien", async () => {
  const seen = [];
  const release = { title: "Linkin Park - Hybrid Theory", barcode: ["0 93624-94142 2", "MATRICE A1"] };
  const r = await searchBarcode("0093624941422", { key: "k", secret: "s" }, fake({ "093624941422": [release] }, seen));
  assert.equal(r[0].title, "Linkin Park - Hybrid Theory");
  assert.deepEqual(seen.map((s) => s.code), ["0093624941422", "093624941422"]);
  assert.equal(seen[0].auth, "Discogs key=k, secret=s");
});

test("écarte une fiche dont les codes sont différents", async () => {
  const r = await searchBarcode("5099902987613", { key: "k", secret: "s" }, fake({ "5099902987613": [{ title: "X", barcode: ["123"] }] }));
  assert.deepEqual(r, []);
});

test("une erreur de Discogs n'est pas prise pour « rien trouvé »", async () => {
  await assert.rejects(searchBarcode("5099902987613", { key: "k", secret: "s" }, async () => new Response("", { status: 429 })), DiscogsError);
});

test("recherche à la main : vinyles par titre et artiste, code-barres extrait", async () => {
  let asked;
  const r = await searchTitle("Discovery", "", { key: "k", secret: "s" }, async (url) => {
    asked = new URL(url).searchParams;
    return Response.json({ results: [{ title: "Daft Punk - Discovery", barcode: ["VIRGIN A1", "7 24384 96061 2"] }] });
  });
  assert.equal(asked.get("release_title"), "Discovery");
  assert.equal(asked.get("format"), "Vinyl");
  assert.equal(asked.has("artist"), false);
  assert.equal(r[0].barcode, "724384960612");
});
