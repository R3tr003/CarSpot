import Foundation
import Supabase

/// Novità del catalogo da Supabase (`car_makes`, `car_models`, `car_variants`, `car_model_details`):
/// solo le righe con `updated_at` successivo, comprese quelle cancellate (`deleted_at`).
struct SupabaseCatalogService: CatalogService {
    let client: SupabaseClient

    private static let pageSize = 1000

    func changes(since: Date) async throws -> CatalogChanges {
        let from = Self.afterMillisecond(of: since)
        var changes = CatalogChanges()

        for row in try await pages("car_makes", since: from, as: MakeRow.self) {
            if row.deleted_at != nil { changes.deletedMakeIds.insert(row.id) } else { changes.makes.append(row.model) }
        }
        for row in try await pages("car_models", since: from, as: ModelRow.self) {
            if row.deleted_at != nil { changes.deletedModelIds.insert(row.id) } else { changes.models.append(row.model) }
        }
        for row in try await pages("car_variants", since: from, as: VariantRow.self) {
            if row.deleted_at != nil { changes.deletedVariantIds.insert(row.id) } else { changes.variants.append(row.model) }
        }
        changes.details = try await pages("car_model_details", since: from, columns: DetailsRow.columns,
                                          order: "model_id", as: DetailsRow.self).map(\.model)
        return changes
    }

    /// Postgres salva `updated_at` al microsecondo, la cache dell'app al millisecondo: con
    /// `gt` sul valore troncato l'ultima riga tornava a ogni avvio (cache riscritta e album
    /// ricostruito). Si parte dal millisecondo successivo, in ISO 8601 UTC. Conti in interi:
    /// con i `Double` a quest'ordine di grandezza il millisecondo si perde nella formattazione.
    static func afterMillisecond(of date: Date) -> String {
        let micro = Int64((date.timeIntervalSince1970 * 1_000_000).rounded())
        let ms = micro / 1000 + 1
        let seconds = Date(timeIntervalSince1970: TimeInterval(ms / 1000))
        let base = seconds.formatted(Date.ISO8601FormatStyle()).dropLast()  // senza la "Z"
        return base + String(format: ".%03lldZ", ms % 1000)
    }

    /// Pagine da 1000 righe, in ordine stabile.
    private func pages<Row: Decodable & Sendable>(_ table: String, since: String, columns: String = "*",
                                                  order: String = "id", as: Row.Type) async throws -> [Row] {
        var all: [Row] = []
        var offset = 0
        while true {
            let page: [Row] = try await client.from(table)
                .select(columns)
                .gt("updated_at", value: since)
                .order("updated_at", ascending: true)
                .order(order, ascending: true)
                .range(from: offset, to: offset + Self.pageSize - 1)
                .execute()
                .value
            all += page
            if page.count < Self.pageSize { return all }
            offset += Self.pageSize
        }
    }

    // MARK: - Righe remote (snake_case)

    private struct MakeRow: Decodable, Sendable {
        let id: String
        let name: String
        let country: String?
        let aliases: [String]?
        let updated_at: String
        let deleted_at: String?

        var model: CatalogMake {
            CatalogMake(id: id, name: name, country: country, aliases: aliases ?? [],
                        updatedAt: CatalogJSON.parseDate(updated_at) ?? .distantPast)
        }
    }

    private struct ModelRow: Decodable, Sendable {
        let id: String
        let make_id: String
        let name: String
        let body_type: String
        let year_start: Int?
        let year_end: Int?
        let popularity: Int?
        let aliases: [String]?
        let updated_at: String
        let deleted_at: String?

        var model: CatalogModel {
            CatalogModel(id: id, makeId: make_id, name: name,
                         bodyType: BodyType(rawValue: body_type) ?? .berlina,
                         yearStart: year_start, yearEnd: year_end, popularity: popularity ?? 0,
                         aliases: aliases ?? [],
                         updatedAt: CatalogJSON.parseDate(updated_at) ?? .distantPast)
        }
    }

    private struct VariantRow: Decodable, Sendable {
        let id: String
        let model_id: String
        let name: String
        let is_base: Bool
        let year_start: Int?
        let year_end: Int?
        let aliases: [String]?
        let image_path: String?
        let image_width: Int?
        let image_height: Int?
        let image_title: String?
        let image_author: String?
        let image_license: String?
        let image_license_url: String?
        let image_source_url: String?
        let image_modified: Bool?
        let rarity: String?
        let updated_at: String
        let deleted_at: String?

        var model: CatalogVariant {
            var image: CatalogImage?
            if let image_path {
                image = CatalogImage(
                    path: image_path, width: image_width ?? 0, height: image_height ?? 0,
                    title: image_title ?? "", author: image_author ?? "", license: image_license ?? "",
                    licenseURL: image_license_url.flatMap(URL.init(string:)),
                    sourceURL: image_source_url.flatMap(URL.init(string:)),
                    modified: image_modified ?? false
                )
            }
            return CatalogVariant(id: id, modelId: model_id, name: name, isBase: is_base,
                                  yearStart: year_start, yearEnd: year_end, aliases: aliases ?? [],
                                  updatedAt: CatalogJSON.parseDate(updated_at) ?? .distantPast,
                                  image: image, rarity: rarity.flatMap(Rarity.init(rawValue:)))
        }
    }

    /// Solo le colonne di `CatalogModelDetails`: indizi visivi e fonti restano sul server.
    private struct DetailsRow: Decodable, Sendable {
        static let columns = "model_id,segment,powertrains,power_kw_min,power_kw_max,top_speed_kmh,acceleration_s,"
            + "length_mm,weight_kg,seats,price_eur_from,units_built,designer,built_in,generations,"
            + "description_it,description_en,fun_fact_it,fun_fact_en,data_quality,updated_at"

        let model_id: String
        let segment: String?
        let powertrains: [String]?
        let power_kw_min: Int?
        let power_kw_max: Int?
        let top_speed_kmh: Int?
        let acceleration_s: Double?
        let length_mm: Int?
        let weight_kg: Int?
        let seats: Int?
        let price_eur_from: Int?
        let units_built: Int?
        let designer: String?
        let built_in: [String]?
        let generations: [CatalogModelDetails.Generation]?
        let description_it: String?
        let description_en: String?
        let fun_fact_it: String?
        let fun_fact_en: String?
        let data_quality: String
        let updated_at: String

        var model: CatalogModelDetails {
            CatalogModelDetails(
                modelId: model_id, segment: segment.flatMap(CatalogModelDetails.Segment.init(rawValue:)),
                powertrains: (powertrains ?? []).compactMap(CatalogModelDetails.Powertrain.init(rawValue:)),
                powerKwMin: power_kw_min, powerKwMax: power_kw_max, topSpeedKmh: top_speed_kmh,
                accelerationS: acceleration_s, lengthMm: length_mm, weightKg: weight_kg, seats: seats,
                priceEurFrom: price_eur_from, unitsBuilt: units_built, designer: designer,
                builtIn: built_in ?? [], generations: generations ?? [],
                descriptionIt: description_it, descriptionEn: description_en,
                funFactIt: fun_fact_it, funFactEn: fun_fact_en, dataQuality: data_quality,
                updatedAt: CatalogJSON.parseDate(updated_at) ?? .distantPast
            )
        }
    }
}
