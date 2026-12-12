import Foundation
import RealmSwift

/// 自定义滤镜管理器
class SCCustomFilterManager {
    static let shared = SCCustomFilterManager()
    private let realm: Realm?

    private func database() throws -> Realm {
        guard let realm else { throw SCError.error("暂时无法访问预设，请稍后重试。") }
        return realm
    }

    private init() {
        realm = SCCameraSettingsManager.shared.realm
    }

    func saveFilter(name: String, parameters: [String: Float]) throws -> SCCustomFilter {
        let realm = try database()
        if let existing = realm.objects(SCCustomFilter.self).filter("name == %@", name).first {
            try realm.write {
                existing.apply(parameters: parameters)
                existing.updatedAt = Date()
                realm.add(existing, update: .modified)
            }
            return existing
        } else {
            let filter = SCCustomFilter()
            filter.name = name
            filter.apply(parameters: parameters)
            try realm.write {
                realm.add(filter, update: .modified)
            }
            return filter
        }
    }

    func updateFilter(id: String, name: String?, parameters: [String: Float]?) throws {
        let realm = try database()
        guard let obj = realm.object(ofType: SCCustomFilter.self, forPrimaryKey: id) else { return }
        try realm.write {
            if let name = name { obj.name = name }
            if let parameters = parameters { obj.apply(parameters: parameters) }
            obj.updatedAt = Date()
            realm.add(obj, update: .modified)
        }
    }

    func deleteFilter(id: String) throws {
        let realm = try database()
        guard let obj = realm.object(ofType: SCCustomFilter.self, forPrimaryKey: id) else { return }
        try realm.write {
            realm.delete(obj)
        }
    }

    func allFilters() -> [SCCustomFilter] {
        guard let realm else { return [] }
        return Array(realm.objects(SCCustomFilter.self).sorted(byKeyPath: "createdAt", ascending: false))
    }
}


