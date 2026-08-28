//
//  Storage+Signed.swift
//  RyukSign
//
//  Created by samara on 17.04.2025.
//

import CoreData
import UIKit.UIImpactFeedbackGenerator

// MARK: - Class extension: Signed Apps
extension Storage {
    func addSigned(
        uuid: String,
        source: URL? = nil,
        certificate: CertificatePair? = nil,

        appName: String? = nil,
        appIdentifier: String? = nil,
        originalAppIdentifier: String? = nil,
        appVersion: String? = nil,
        appIcon: String? = nil,
        appDescription: String? = nil,

        completion: @escaping (Signed) -> Void
    ) {
        let generator = UIImpactFeedbackGenerator(style: .light)

        let new = Signed(context: context)

        new.uuid = uuid
        new.source = source
        new.date = Date()
        new.certificate = certificate
        new.sortIndex = nextSignedSortIndex()

        // Identifier before PPQ protection / modifications
        new.originalIdentifier = originalAppIdentifier ?? appIdentifier
        new.identifier = appIdentifier
        new.name = appName
        new.icon = appIcon
        new.version = appVersion
        new.appDescription = appDescription

        saveContext()
        generator.impactOccurred()
        completion(new)
    }

    /// Returns signed apps whose current or original identifier matches the
    /// supplied bundle id. Used by the "Remove Older Version" signing option.
    func signedApps(matchingIdentifier identifier: String, excludingUUID: String? = nil) -> [Signed] {
        let request: NSFetchRequest<Signed> = Signed.fetchRequest()
        request.predicate = NSPredicate(
            format: "identifier == %@ OR originalIdentifier == %@",
            identifier, identifier
        )
        let all = (try? context.fetch(request)) ?? []
        guard let excludingUUID, !excludingUUID.isEmpty else { return all }
        return all.filter { $0.uuid != excludingUUID }
    }

    /// Deletes every signed app whose current or original identifier matches the
    /// supplied bundle id. Used by the "Remove Older Version" signing option.
    func deleteSigned(matchingIdentifier identifier: String, excludingUUID: String? = nil) {
        for signed in signedApps(matchingIdentifier: identifier, excludingUUID: excludingUUID) {
            context.delete(signed)
        }
        saveContext()
    }

    // Below the current lowest so new apps land at the top
    func nextSignedSortIndex() -> Int32 {
        let request: NSFetchRequest<Signed> = Signed.fetchRequest()
        request.sortDescriptors = [NSSortDescriptor(key: "sortIndex", ascending: true)]
        request.fetchLimit = 1

        let lowest = (try? context.fetch(request))?.first?.sortIndex ?? 1
        return lowest - 1
    }
}
