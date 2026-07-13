import Foundation
import CloudKit
import Observation

// What travels through iCloud: the team + full copies of its project notes.
nonisolated struct TeamCloudEnvelope: Codable {
    var team: Team
    var notes: [Note] = []
}

// MARK: - Team Cloud Service
// The postal service between teammates' Macs. Apple's servers carry the mail;
// nobody (including us) runs a server, and it's free for every user.

@Observable
@MainActor
final class TeamCloudService {
    var statusMessage = ""
    private(set) var isBusy = false

    private var container: CKContainer { CKContainer.default() }

    // MARK: Owner: put the team in iCloud and mint an invite link

    func share(team: Team, teamNotes: [Note]) async -> (TeamCloudInfo, URL)? {
        isBusy = true
        defer { isBusy = false }
        statusMessage = "Putting the team in iCloud…"
        do {
            let status = try await container.accountStatus()
            guard status == .available else {
                statusMessage = "Sign into iCloud on this Mac first (System Settings → Apple Account)."
                return nil
            }

            // 1. A private "room" (zone) just for this team
            let zoneName = "team-\(team.id.uuidString)"
            let zoneID = CKRecordZone.ID(zoneName: zoneName, ownerName: CKCurrentUserDefaultName)
            _ = try await container.privateCloudDatabase.modifyRecordZones(
                saving: [CKRecordZone(zoneID: zoneID)], deleting: [])

            // 2. The team's data goes in the room
            let recordID = CKRecord.ID(recordName: "team", zoneID: zoneID)
            let record = CKRecord(recordType: "TeamEnvelope", recordID: recordID)
            var payloadTeam = team
            payloadTeam.cloud = nil
            record["payload"] = try JSONEncoder().encode(
                TeamCloudEnvelope(team: payloadTeam, notes: teamNotes))

            // 3. A share = the room's front-door key, as a link
            let share = CKShare(recordZoneID: zoneID)
            share.publicPermission = .readWrite  // anyone with the link may join
            share[CKShare.SystemFieldKey.title] = "MyNote team \"\(team.name)\"" as CKRecordValue

            let (saveResults, _) = try await container.privateCloudDatabase.modifyRecords(
                saving: [record, share], deleting: [])

            var shareURL: URL?
            for (_, result) in saveResults {
                if case .success(let saved) = result, let savedShare = saved as? CKShare {
                    shareURL = savedShare.url
                }
            }
            guard let shareURL else {
                statusMessage = "iCloud didn't hand back an invite link — try again in a minute."
                return nil
            }

            statusMessage = "Team is live in iCloud! Invite link copied."
            return (TeamCloudInfo(zoneName: zoneName, ownerName: nil,
                                  shareURL: shareURL.absoluteString), shareURL)
        } catch {
            statusMessage = "Sharing failed: \(error.localizedDescription)"
            return nil
        }
    }

    // MARK: Member: join with a pasted invite link

    func acceptShare(urlString: String) async -> TeamCloudInfo? {
        let trimmed = urlString.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: trimmed), trimmed.contains("icloud.com") else {
            statusMessage = "That doesn't look like an iCloud invite link."
            return nil
        }
        isBusy = true
        defer { isBusy = false }
        statusMessage = "Joining team…"
        do {
            let metadata = try await fetchMetadata(for: url)
            _ = try await container.accept(metadata)
            let zoneID = metadata.share.recordID.zoneID
            statusMessage = "Joined! Syncing the team…"
            return TeamCloudInfo(zoneName: zoneID.zoneName,
                                 ownerName: zoneID.ownerName,
                                 shareURL: trimmed,
                                 pendingFirstSync: true)
        } catch {
            statusMessage = "Couldn't join: \(error.localizedDescription)"
            return nil
        }
    }

    private func fetchMetadata(for url: URL) async throws -> CKShare.Metadata {
        try await withCheckedThrowingContinuation { continuation in
            let operation = CKFetchShareMetadataOperation(shareURLs: [url])
            operation.perShareMetadataResultBlock = { _, result in
                continuation.resume(with: result)
            }
            container.add(operation)
        }
    }

    // MARK: Everyone: pull, merge, push

    func sync(team: Team, teamNotes: [Note]) async -> (team: Team, notes: [Note])? {
        guard let cloud = team.cloud else { return nil }
        isBusy = true
        defer { isBusy = false }

        // Owners read their own room; members read the shared copy.
        let database = cloud.ownerName == nil
            ? container.privateCloudDatabase
            : container.sharedCloudDatabase
        let zoneID = CKRecordZone.ID(zoneName: cloud.zoneName,
                                     ownerName: cloud.ownerName ?? CKCurrentUserDefaultName)
        let recordID = CKRecord.ID(recordName: "team", zoneID: zoneID)

        do {
            var record: CKRecord
            var serverEnvelope: TeamCloudEnvelope?
            do {
                record = try await database.record(for: recordID)
                if let data = record["payload"] as? Data {
                    serverEnvelope = try? JSONDecoder().decode(TeamCloudEnvelope.self, from: data)
                }
            } catch let error as CKError where error.code == .unknownItem {
                record = CKRecord(recordType: "TeamEnvelope", recordID: recordID)
            }

            var cloudInfo = cloud
            var mergedTeam = team
            var mergedNotes = teamNotes
            if let serverEnvelope {
                if cloudInfo.pendingFirstSync {
                    // First sync after joining: take everything as-is
                    mergedTeam = serverEnvelope.team
                    mergedNotes = serverEnvelope.notes
                } else {
                    mergedTeam = merge(local: team, server: serverEnvelope.team)
                    mergedNotes = mergeNotes(local: teamNotes, server: serverEnvelope.notes)
                }
            }
            cloudInfo.pendingFirstSync = false

            mergedTeam.cloud = nil
            record["payload"] = try JSONEncoder().encode(
                TeamCloudEnvelope(team: mergedTeam, notes: mergedNotes))
            _ = try await database.modifyRecords(saving: [record], deleting: [])

            mergedTeam.cloud = cloudInfo
            statusMessage = "Team synced \(Date().formatted(date: .omitted, time: .shortened))."
            return (mergedTeam, mergedNotes)
        } catch {
            statusMessage = "Team sync hiccup: \(error.localizedDescription)"
            return nil
        }
    }

    /// Chat is sacred: union of every message, nothing ever lost.
    /// Members and projects are merged additively.
    private func merge(local: Team, server: Team) -> Team {
        var merged = local

        var seenMessages = Set<UUID>()
        merged.chat = (local.chat + server.chat)
            .filter { seenMessages.insert($0.id).inserted }
            .sorted { $0.date < $1.date }

        let knownMembers = Set(local.members.map(\.id))
        merged.members += server.members.filter { !knownMembers.contains($0.id) }

        let knownProjects = Set(local.projects.map(\.id))
        merged.projects += server.projects.filter { !knownProjects.contains($0.id) }
        for serverProject in server.projects {
            if let i = merged.projects.firstIndex(where: { $0.id == serverProject.id }) {
                let knownNotes = Set(merged.projects[i].noteIDs)
                merged.projects[i].noteIDs += serverProject.noteIDs.filter { !knownNotes.contains($0) }
            }
        }
        return merged
    }

    /// Notes: the newer version of each note wins.
    private func mergeNotes(local: [Note], server: [Note]) -> [Note] {
        var byID: [UUID: Note] = [:]
        for note in server { byID[note.id] = note }
        for note in local {
            if let existing = byID[note.id] {
                if note.dateModified >= existing.dateModified {
                    byID[note.id] = note
                }
            } else {
                byID[note.id] = note
            }
        }
        return Array(byID.values)
    }
}
