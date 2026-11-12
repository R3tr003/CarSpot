"""Test delle regole pure della pipeline: python3 -I -m unittest tools/catalog/test_catalog.py"""
import sys
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
from build_catalog import (body_type, clean_company, is_excluded, merge_generations, model_name,  # noqa: E402
                           split_homonyms, strip_generation, strip_make)
from build_details import auto_values, quote_ok, row_for, wiki_values  # noqa: E402
from catalog_common import normalize, slug  # noqa: E402
from export import app_details  # noqa: E402
from fetch_details import generation_name  # noqa: E402


def item(starts, ends=(), images=(), sitelinks=10, itwiki=True):
    return {"starts": list(starts), "ends": list(ends), "images": list(images), "sitelinks": sitelinks,
            "itwiki": itwiki, "dewiki": False, "frwiki": False}


class TestText(unittest.TestCase):
    def test_slug(self):
        self.assertEqual(slug("Alfa Romeo"), "alfa-romeo")
        self.assertEqual(slug("Citroën ë-C4"), "citroen-e-c4")

    def test_normalize(self):
        self.assertEqual(normalize("  Dobló "), "doblo")
        self.assertEqual(normalize("Mercedes-Benz  Classe A"), "mercedes benz classe a")

    def test_strip_generation(self):
        self.assertEqual(strip_generation("Volkswagen Golf Mk7"), "Volkswagen Golf")
        self.assertEqual(strip_generation("Fiat 500 (2007)"), "Fiat 500")
        self.assertEqual(strip_generation("BMW 3 Series (E46)"), "BMW 3 Series")
        self.assertEqual(strip_generation("Renault Clio IV"), "Renault Clio")
        self.assertEqual(strip_generation("Toyota Corolla twelfth generation"), "Toyota Corolla twelfth generation")
        self.assertEqual(strip_generation("Citroën C3"), "Citroën C3")

    def test_strip_make(self):
        self.assertEqual(strip_make("Volkswagen Golf", "Volkswagen"), "Golf")
        self.assertEqual(strip_make("Mercedes-Benz Classe A", "Mercedes-Benz"), "Classe A")
        self.assertEqual(strip_make("Golf", "Volkswagen"), "Golf")

    def test_model_name_non_mangia_il_modello(self):
        self.assertEqual(model_name({"en": "Volvo XC90"}, "Volvo Cars"), "XC90")
        self.assertEqual(model_name({"en": "Volvo XC90 II"}, "Volvo Cars"), "XC90")
        self.assertEqual(model_name({"en": "Hyundai i30 (FD)"}, "Hyundai Motor Company"), "i30")
        self.assertEqual(model_name({"en": "Aston Martin DB11"}, "Aston Martin Lagonda"), "DB11")
        self.assertEqual(model_name({"en": "Ferrari F40"}, "Ferrari"), "F40")
        self.assertEqual(model_name({"en": "Hyundai i10"}, "Hyundai"), "i10")
        self.assertEqual(model_name({"en": "Volkswagen Golf Mk8"}, "Volkswagen"), "Golf")
        # Una marca a più parole non fa sparire le generazioni di una serie (restano sotto "Corvette").
        self.assertEqual(model_name({"en": "Chevrolet Corvette"}, "Chevrolet Corvette"), "Corvette")

    def test_clean_company(self):
        self.assertEqual(clean_company("Ferrari S.p.A."), "Ferrari")
        self.assertEqual(clean_company("AB Volvo"), "Volvo")
        self.assertEqual(clean_company("British Motor Corporation"), "British Motor Corporation")


class TestVariants(unittest.TestCase):
    def test_variant_suffix(self):
        from build_catalog import variant_suffix_ok
        self.assertTrue(variant_suffix_ok("Golf GTI", "Golf"))
        self.assertFalse(variant_suffix_ok("128 Mk1 Sedan", "128"))
        self.assertFalse(variant_suffix_ok("Ducato (third generation) Facelift 2014", "Ducato"))
        self.assertFalse(variant_suffix_ok("F15", "X5"))
        self.assertFalse(variant_suffix_ok("Citroën Synergie", "Ulysse"))

    def test_curated_name(self):
        from build_catalog import curated_variant_name
        self.assertEqual(curated_variant_name("Golf", "GTI"), "Golf GTI")
        self.assertEqual(curated_variant_name("Serie 2", "=M2"), "M2")


class TestYears(unittest.TestCase):
    def test_description(self):
        from build_catalog import years_from_description
        self.assertEqual(years_from_description("autovettura del 1996 prodotta dalla Audi"), (1996, None))
        self.assertEqual(years_from_description("car produced by Alfa Romeo from 2000 to 2010"), (2000, 2010))
        self.assertEqual(years_from_description("car manufactured between 2005 and 2011"), (2005, 2011))
        self.assertEqual(years_from_description("570 hp"), (None, None))


class TestRules(unittest.TestCase):
    labels = {"Q1": "concept car", "Q2": "sport utility vehicle", "Q3": "car model", "Q4": "c-segment"}

    def test_excluded(self):
        self.assertTrue(is_excluded(["Q1"], self.labels))
        self.assertFalse(is_excluded(["Q3", "Q4"], self.labels))

    def test_body(self):
        self.assertEqual(body_type(["Q2", "Q3"], self.labels), "suv")
        self.assertEqual(body_type(["Q4"], self.labels), "berlina")

    def test_merge_generations(self):
        merged = merge_generations([item([1997], [2003], ["a.jpg"]), item([2019], [], ["b.jpg"], 40)])
        self.assertEqual(merged["yearStart"], 1997)
        self.assertIsNone(merged["yearEnd"])
        self.assertEqual(merged["image"], "b.jpg")
        self.assertEqual(merged["popularity"], 40)

    def test_split_homonyms(self):
        clusters = split_homonyms([item([2007]), item([1957], [1975])])
        self.assertEqual(len(clusters), 2)
        self.assertEqual(split_homonyms([item([2008], [2012]), item([2012])]).__len__(), 1)


class TestDetails(unittest.TestCase):
    TEXT = {"description_it": "Compatta.", "description_en": "Compact.", "visual_cues_en": "small hatchback"}

    def test_numeri_wikidata_vincono_e_verified(self):
        facts = {"length_mm": 4284, "umbrella": "Q1", "field_sources": {"length_mm": ["Q2"]}}
        row = row_for("m", facts, {**self.TEXT, "estimates": {"length_mm": 9999}}, [])
        self.assertEqual(row["length_mm"], 4284)
        self.assertEqual(row["data_quality"], "verified")
        self.assertEqual(row["sources"], [{"kind": "wikidata", "id": "Q1"}, {"kind": "wikidata", "id": "Q2"}])

    def test_una_stima_rende_estimated(self):
        facts = {"length_mm": 4284, "field_sources": {"length_mm": ["Q2"]}}
        row = row_for("m", facts, {**self.TEXT, "estimates": {"seats": 5}}, [])
        self.assertEqual(row["seats"], 5)
        self.assertEqual(row["data_quality"], "estimated")
        self.assertEqual(row["sources"][-1], {"kind": "estimate", "fields": ["seats"]})

    def test_fuori_intervallo_e_troppo_lungo_si_tolgono(self):
        problems = []
        text = {**self.TEXT, "fun_fact_it": "x" * 301, "estimates": {"top_speed_kmh": 16}}
        row = row_for("m", {}, text, problems)
        self.assertIsNone(row["top_speed_kmh"])
        self.assertIsNone(row["fun_fact_it"])
        self.assertEqual(row["data_quality"], "estimated")
        self.assertEqual(len(problems), 2)

    def test_skip_e_potenza_singola(self):
        self.assertIsNone(row_for("m", {}, {"skip": True}, []))
        row = row_for("m", {}, {**self.TEXT, "estimates": {"power_kw_max": 100}}, [])
        self.assertEqual((row["power_kw_min"], row["power_kw_max"]), (100, 100))

    def test_lunghezza_solo_se_ultima_generazione(self):
        gens = [{"name": "I", "yearStart": 1974}, {"name": "VIII", "yearStart": 2019}]
        text = {**self.TEXT, "generations": gens}
        row = row_for("m", {"length_mm": 4284, "length_mm_year": 2019}, text, [])
        self.assertEqual(row["length_mm"], 4284)
        for year in (1974, None):  # di una generazione vecchia o senza data: non è il dato del modello
            row = row_for("m", {"length_mm": 4640, "length_mm_year": year}, text, [])
            self.assertIsNone(row["length_mm"])
            self.assertEqual(row["data_quality"], "estimated")
        # Una generazione sola: vale.
        self.assertEqual(row_for("m", {"weight_kg": 900, "weight_kg_year": None}, self.TEXT, [])["weight_kg"], 900)

    def test_scheda_app_senza_indizi_ne_fonti(self):
        row = row_for("m", {}, {**self.TEXT, "generations": [{"name": "I", "yearStart": 2000}]}, [])
        out = app_details(row, "2026-11-06T00:00:00Z")
        self.assertEqual(out["modelId"], "m")
        self.assertEqual(out["generations"], [{"name": "I", "yearStart": 2000}])
        self.assertNotIn("visual_cues_en", out)
        self.assertNotIn("sources", out)
        self.assertEqual(out["builtIn"], [])

    def test_nome_generazione(self):
        self.assertEqual(generation_name("Volkswagen Golf Mk8", "Volkswagen", "Golf"), "Mk8")
        self.assertEqual(generation_name("Fiat Panda (2012)", "Fiat", "Panda"), "2012")


class TestWikiQuotes(unittest.TestCase):
    EVIDENCE = "| Motoren = Ottomotoren: 2,0–6,3 Liter (66–463 kW) / 400 kW (544 PS) || 210 km/h || 5,4 s\n" \
               "Prezzo di listino 24.500.000 lire; insgesamt über 600.000 Fahrzeuge; top speed 155 mph"

    def test_citazione_vera(self):
        self.assertTrue(quote_ok("power_kw_max", 463, "(66–463 kW)", self.EVIDENCE))
        self.assertTrue(quote_ok("acceleration_s", 5.4, "5,4 s", self.EVIDENCE))
        self.assertTrue(quote_ok("units_built", 600000, "über 600.000 Fahrzeuge", self.EVIDENCE))

    def test_conversioni(self):
        self.assertTrue(quote_ok("power_kw_max", 400, "(544 PS)", self.EVIDENCE))
        self.assertTrue(quote_ok("top_speed_kmh", 249, "155 mph", self.EVIDENCE))
        self.assertTrue(quote_ok("price_eur_from", 12653, "24.500.000 lire", self.EVIDENCE))
        ev = 'A5 2.0 TDI (143PS) || 8"1 || bei 2,4 Millionen Euro'
        self.assertTrue(quote_ok("power_kw_min", 105, "(143PS)", ev))
        self.assertTrue(quote_ok("acceleration_s", 8.1, '8"1', ev))
        self.assertTrue(quote_ok("price_eur_from", 2400000, "2,4 Millionen Euro", ev))

    def test_citazione_falsa_o_numero_diverso(self):
        self.assertFalse(quote_ok("top_speed_kmh", 250, "210 km/h", self.EVIDENCE))
        self.assertFalse(quote_ok("top_speed_kmh", 210, "211 km/h", self.EVIDENCE))
        self.assertFalse(quote_ok("power_kw_max", 463, "", self.EVIDENCE))

    def test_estrattore_deterministico(self):
        ev = [{"id": "S1", "url": "u", "text": "| von = 1979\n| bis =\n| Motoren = (53–243 kW)\n"
               "| 420 kW (571 PS) || 210 km/h (mit Paket: 240 km/h) || 4,4 s || 2015\n"
               "Ladeleistung 11 kW; der Brabus erreicht 270 km/h"}]
        a = auto_values(ev)
        self.assertEqual(a["year_start"]["value"], 1979)
        self.assertIsNone(a["year_end"]["value"])
        self.assertEqual((a["power_kw_min"]["value"], a["power_kw_max"]["value"]), (53, 420))
        self.assertEqual(a["top_speed_kmh"]["value"], 240)  # Brabus escluso
        self.assertEqual(a["acceleration_s"]["value"], 4.4)
        # Velocità incoerente con la potenza (riga di un'altra auto): scartata, la riempie la stima.
        odd = auto_values([{"id": "S1", "url": "u", "text": "| 33 kW || 223 km/h || 2,9 s"}])
        self.assertNotIn("top_speed_kmh", odd)
        self.assertNotIn("acceleration_s", odd)
        evd = {"S1": ev[0]}
        _, urls, est = wiki_values("x", a, evd, problems := [])
        self.assertFalse(problems)
        self.assertEqual(set(urls), {"year_start", "power_kw_min", "power_kw_max", "top_speed_kmh", "acceleration_s"})

    def test_valori_wiki(self):
        ev = {"S1": {"url": "https://de.wikipedia.org/wiki/X", "text": self.EVIDENCE}}
        w = {"top_speed_kmh": {"value": 210, "src": "S1", "quote": "210 km/h"},
             "acceleration_s": {"value": 4.0, "src": "S1", "quote": "5,4 s"},
             "price_eur_from": {"value": 30000, "estimate": True},
             "units_built": {"value": 5000, "estimate": True}}
        problems = []
        values, urls, estimated = wiki_values("x", w, ev, problems)
        self.assertEqual(urls, {"top_speed_kmh": "https://de.wikipedia.org/wiki/X"})
        self.assertEqual(sorted(estimated), ["acceleration_s", "price_eur_from"])
        self.assertNotIn("units_built", values)  # esemplari: mai stimati
        self.assertEqual(len(problems), 1)


if __name__ == "__main__":
    unittest.main()
