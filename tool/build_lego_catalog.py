#!/usr/bin/env python3
"""Génère assets/lego_sets.tsv à partir des fichiers publics de Rebrickable.

Source : https://rebrickable.com/downloads/ (sets.csv.gz et themes.csv.gz)
Licence : usage libre, personnel ou commercial, à condition de citer Rebrickable comme source.
Rebrickable limite les téléchargements automatiques à un par jour : ne relancez pas ce script en boucle.

Usage :
    python3 tool/build_lego_catalog.py                    # télécharge les fichiers
    python3 tool/build_lego_catalog.py sets.csv themes.csv  # fichiers déjà décompressés
"""
import csv
import datetime
import gzip
import io
import sys
import urllib.request

BASE = "https://cdn.rebrickable.com/media/downloads/"
UA = "MaBibliotheque/1.0 (outil de generation du catalogue)"


def read(name, local):
    if local:
        with open(local, encoding="utf-8", newline="") as f:
            return f.read()
    req = urllib.request.Request(BASE + name + ".csv.gz", headers={"User-Agent": UA})
    with urllib.request.urlopen(req, timeout=60) as r:
        return gzip.decompress(r.read()).decode("utf-8")


def main():
    sets_path = sys.argv[1] if len(sys.argv) > 2 else None
    themes_path = sys.argv[2] if len(sys.argv) > 2 else None
    themes = {r["id"]: r for r in csv.DictReader(io.StringIO(read("themes", themes_path)))}

    def root_theme(theme_id):
        seen = set()
        while theme_id in themes and themes[theme_id]["parent_id"] and theme_id not in seen:
            seen.add(theme_id)
            theme_id = themes[theme_id]["parent_id"]
        return themes[theme_id]["name"] if theme_id in themes else ""

    rows = []
    for r in csv.DictReader(io.StringIO(read("sets", sets_path))):
        clean = lambda s: " ".join(s.replace("\t", " ").split())
        rows.append((r["set_num"], clean(r["name"]), r["year"], clean(root_theme(r["theme_id"])), r["num_parts"]))

    rows.sort(key=lambda t: t[0])
    with open("assets/lego_sets.tsv", "w", encoding="utf-8", newline="\n") as f:
        f.write(f"#rebrickable\t{datetime.date.today().isoformat()}\n")
        for row in rows:
            f.write("\t".join(row) + "\n")
    print(f"{len(rows)} sets écrits dans assets/lego_sets.tsv")


if __name__ == "__main__":
    main()
