import Foundation
import CoreData
import HealthKit

struct DashboardBodyMetricHistorySnapshot {
    let descending: [BodyMetrics]
    let ascending: [BodyMetrics]
}

extension CoreDataManager {
    func fetchDashboardBodyMetricHistory(for userId: String) async -> DashboardBodyMetricHistorySnapshot {
        let context = persistentContainer.newBackgroundContext()
        return await context.perform {
            let request: NSFetchRequest<CachedBodyMetrics> = CachedBodyMetrics.fetchRequest()
            request.predicate = NSPredicate(
                format: "userId == %@ AND isMarkedDeleted == NO", userId
            )
            request.sortDescriptors = [NSSortDescriptor(key: "date", ascending: false)]
            request.fetchBatchSize = 20

            let descending = ((try? context.fetch(request)) ?? []).compactMap { $0.toBodyMetrics() }
            return DashboardBodyMetricHistorySnapshot(
                descending: descending,
                ascending: descending.sorted { $0.date < $1.date }
            )
        }
    }

func markGlp1DoseLogDeleted(id: String, userId: String) async -> Bool {
        let context = viewContext

        return await context.perform {
            let request: NSFetchRequest<CachedGlp1DoseLog> = CachedGlp1DoseLog.fetchRequest()
            request.predicate = NSCompoundPredicate(andPredicateWithSubpredicates: [
                NSPredicate(format: "id == %@", id),
                NSPredicate(format: "userId == %@", userId)
            ])
            request.fetchLimit = 1

            guard let cached = try? context.fetch(request).first else {
                return false
            }

            let now = Date()
            cached.isMarkedDeleted = true
            cached.updatedAt = now
            cached.isSynced = false
            cached.syncStatus = "pending"

            do {
                if context.hasChanges {
                    try context.save()
                }
                return true
            } catch {
                #if DEBUG
                let appError = AppError.coreData(operation: "markGlp1DoseLogDeleted", underlying: error)
                let contextInfo = ErrorContext(
                    feature: "coreData",
                    operation: "markGlp1DoseLogDeleted",
                    screen: nil,
                    userId: userId
                )
                ErrorReporter.shared.capture(appError, context: contextInfo)
                #endif
                return false
            }
        }
    }

func fetchGlp1Medications(for userId: String) async -> [Glp1Medication] {
        let context = viewContext

        return await context.perform {
            let request: NSFetchRequest<CachedGlp1Medication> = CachedGlp1Medication.fetchRequest()
            request.predicate = NSPredicate(format: "userId == %@", userId)
            request.sortDescriptors = [NSSortDescriptor(key: "startedAt", ascending: true)]

            do {
                let cached = try context.fetch(request)
                return cached.compactMap { $0.toGlp1Medication() }
            } catch {
                #if DEBUG
                let appError = AppError.coreData(operation: "fetchGlp1Medications", underlying: error)
                let contextInfo = ErrorContext(
                    feature: "coreData",
                    operation: "fetchGlp1Medications",
                    screen: nil,
                    userId: userId
                )
                ErrorReporter.shared.capture(appError, context: contextInfo)
                #endif
                return []
            }
        }
    }

func saveGlp1Medications(
        _ medications: [Glp1Medication],
        userId: String,
        markAsSynced: Bool = true
    ) {
        guard !medications.isEmpty else { return }

        let context = viewContext

        context.perform {
            for medication in medications {
                let request: NSFetchRequest<CachedGlp1Medication> = CachedGlp1Medication.fetchRequest()
                request.predicate = NSPredicate(format: "id == %@", medication.id)
                request.fetchLimit = 1

                let cached: CachedGlp1Medication

                if let existing = try? context.fetch(request).first {
                    if let owner = existing.userId, !owner.isEmpty, owner != userId {
                        continue
                    }
                    cached = existing
                } else {
                    cached = CachedGlp1Medication(context: context)
                    cached.id = medication.id
                    cached.createdAt = medication.createdAt
                }

                // Keep a strictly newer local edit. An equal or newer payload still applies.
                if let storedUpdatedAt = cached.updatedAt, storedUpdatedAt > medication.updatedAt {
                    continue
                }

                cached.userId = userId
                cached.displayName = medication.displayName
                cached.genericName = medication.genericName
                cached.drugClass = medication.drugClass
                cached.brand = medication.brand
                cached.route = medication.route
                cached.frequency = medication.frequency
                cached.doseUnit = medication.doseUnit
                cached.isCompounded = medication.isCompounded
                cached.hkIdentifier = medication.hkIdentifier
                cached.startedAt = medication.startedAt
                cached.endedAt = medication.endedAt
                cached.notes = medication.notes
                cached.updatedAt = medication.updatedAt
                cached.isSynced = markAsSynced
                cached.syncStatus = markAsSynced ? "synced" : "pending"
            }

            do {
                if context.hasChanges {
                    try context.save()
                }
            } catch {
                #if DEBUG
                let appError = AppError.coreData(operation: "saveGlp1Medications", underlying: error)
                let contextInfo = ErrorContext(
                    feature: "coreData",
                    operation: "saveGlp1Medications",
                    screen: nil,
                    userId: userId
                )
                ErrorReporter.shared.capture(appError, context: contextInfo)
                #endif
            }
        }
    }

func endActiveGlp1Medications(for userId: String, endedAt: Date) {
        let context = viewContext

        context.perform {
            let request: NSFetchRequest<CachedGlp1Medication> = CachedGlp1Medication.fetchRequest()
            request.predicate = NSPredicate(format: "userId == %@ AND endedAt == nil", userId)

            do {
                let medications = try context.fetch(request)
                for medication in medications {
                    medication.endedAt = endedAt
                    medication.updatedAt = endedAt
                    medication.isSynced = false
                    medication.syncStatus = "pending"
                }

                if context.hasChanges {
                    try context.save()
                }
            } catch {
                #if DEBUG
                let appError = AppError.coreData(operation: "endActiveGlp1Medications", underlying: error)
                let contextInfo = ErrorContext(
                    feature: "coreData",
                    operation: "endActiveGlp1Medications",
                    screen: nil,
                    userId: userId
                )
                ErrorReporter.shared.capture(appError, context: contextInfo)
                #endif
            }
        }
    }

    #if DEBUG
    /// The weekly check-in UI fixture reuses two ids and a new user on every launch.
    func replaceUITestGlp1WeeklyCheckInFixture(userId: String) async {
        let context = viewContext
        await context.perform {
            let medications: NSFetchRequest<CachedGlp1Medication> = CachedGlp1Medication.fetchRequest()
            medications.predicate = NSPredicate(format: "id == %@", "ui_test_glp1_medication")
            (try? context.fetch(medications))?.forEach(context.delete)
            let doses: NSFetchRequest<CachedGlp1DoseLog> = CachedGlp1DoseLog.fetchRequest()
            doses.predicate = NSPredicate(format: "id == %@", "ui_test_glp1_dose_due")
            (try? context.fetch(doses))?.forEach(context.delete)
            if context.hasChanges {
                try? context.save()
            }
        }
        let calendar = Calendar.current
        let now = Date()
        let startedAt = calendar.date(byAdding: .day, value: -42, to: now) ?? now
        let lastDoseDate = calendar.date(byAdding: .day, value: -9, to: now) ?? now
        let medication = Glp1Medication(
            id: "ui_test_glp1_medication",
            userId: userId,
            displayName: "Zepbound",
            genericName: "tirzepatide",
            drugClass: "dual GIP/GLP-1 receptor agonist",
            brand: "Zepbound",
            route: "subcutaneous",
            frequency: "once weekly",
            doseUnit: "mg/week",
            isCompounded: false,
            hkIdentifier: "hk.glp1.tirzepatide.zepbound.weekly",
            startedAt: startedAt,
            endedAt: nil,
            notes: nil,
            createdAt: startedAt,
            updatedAt: now
        )
        let doseLog = Glp1DoseLog(
            id: "ui_test_glp1_dose_due",
            userId: userId,
            takenAt: calendar.startOfDay(for: lastDoseDate),
            medicationId: medication.id,
            doseAmount: 5.0,
            doseUnit: "mg/week",
            drugClass: medication.drugClass,
            brand: medication.brand,
            isCompounded: medication.isCompounded,
            supplierType: nil,
            supplierName: nil,
            notes: "UI test weekly check-in seed",
            createdAt: lastDoseDate,
            updatedAt: now
        )
        saveGlp1Medications([medication], userId: userId)
        saveGlp1DoseLogs([doseLog], userId: userId)
        _ = await fetchGlp1Medications(for: userId)
        _ = await fetchGlp1DoseLogs(for: userId)
    }
    #endif
}
