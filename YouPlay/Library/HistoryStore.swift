import Foundation
import Observation

/// A video in the history, and where it was left.
struct HistoryEntry: Codable, Identifiable, Sendable {
	let id: String
	let title: String
	let channelID: String
	let channelName: String
	let thumbnailURL: URL?
	let duration: String?
	var watchedAt: Date
	/// Missing for a stream watched live, which has nothing to go back to.
	var position: Double?
	var length: Double?

	init(_ video: Video, position: Double?, length: Double?) {
		id = video.id
		title = video.title
		channelID = video.channelID
		channelName = video.channelName
		thumbnailURL = video.thumbnailURL
		duration = video.duration
		watchedAt = .now
		self.position = position
		self.length = length
	}

	var video: Video {
		Video(id: id, title: title, channelID: channelID, channelName: channelName, thumbnailURL: thumbnailURL, duration: duration)
	}

	/// How much of it was watched, from 0 to 1.
	var progress: Double? {
		guard let position, let length, length > 0 else { return nil }
		return min(max(position / length, 0), 1)
	}

	/// Where it starts again: from the beginning if it was left right at the start or almost at the end.
	var resumeTime: Double? {
		guard let position, let length, position > Self.resumeMargin, position < length - Self.resumeMargin else { return nil }
		return position
	}

	private static let resumeMargin: Double = 10
}

/// The videos watched, kept in a JSON file in Documents, most recent first. `HistoryRecorder` fills it.
@MainActor
@Observable
final class HistoryStore {
	private nonisolated static let fileURL = URL.documentsDirectory.appending(path: "history.json")
	private static let pausedKey = "isHistoryPaused"
	private static let limit = 500

	private(set) var entries: [String: HistoryEntry] = [:]

	/// While paused nothing gets added or updated, but what's there stays.
	var isPaused = UserDefaults.standard.bool(forKey: pausedKey) {
		didSet { UserDefaults.standard.set(isPaused, forKey: Self.pausedKey) }
	}

	init() {
		guard
			let data = try? Data(contentsOf: Self.fileURL),
			let saved = try? JSONDecoder().decode([HistoryEntry].self, from: data)
		else { return }
		entries = Dictionary(saved.map { ($0.id, $0) }) { first, _ in first }
	}

	var recent: [HistoryEntry] {
		entries.values.sorted { $0.watchedAt > $1.watchedAt }
	}

	func entry(for id: String) -> HistoryEntry? {
		entries[id]
	}

	/// Adds the video, or moves it back to the top.
	func record(_ video: Video, position: Double?, length: Double?) {
		guard !isPaused else { return }
		entries[video.id] = HistoryEntry(video, position: position, length: length)
		if entries.count > Self.limit, let oldest = entries.values.min(by: { $0.watchedAt < $1.watchedAt }) {
			entries[oldest.id] = nil
		}
		save()
	}

	/// Only for a video still in the history: one removed while playing stays out.
	func updatePosition(of id: String, to position: Double?, length: Double?) {
		guard !isPaused, var entry = entries[id], entry.position != position || entry.length != length else { return }
		entry.position = position
		entry.length = length
		entries[id] = entry
		save()
	}

	func remove(_ id: String) {
		entries[id] = nil
		save()
	}

	func clear() {
		entries = [:]
		save()
	}

	var backup: [HistoryEntry] {
		recent
	}

	/// The history in a backup, if it has one. Of a video in both, the most recent viewing wins.
	func importBackup(_ data: Data) {
		struct Backup: Decodable {
			let history: [HistoryEntry]?
		}
		guard let imported = (try? JSONDecoder().decode(Backup.self, from: data))?.history, !imported.isEmpty else { return }
		for entry in imported where entry.watchedAt > entries[entry.id]?.watchedAt ?? .distantPast {
			entries[entry.id] = entry
		}
		entries = Dictionary(recent.prefix(Self.limit).map { ($0.id, $0) }) { first, _ in first }
		save()
	}

	@ObservationIgnored private var saveTask: Task<Void, Never>?

	/// Positions change every few seconds while playing: each write waits for the previous one, so an older
	/// history can't land on top of a newer one.
	private func save() {
		let data = try? JSONEncoder().encode(recent)
		saveTask = Task.detached(priority: .utility) { [previous = saveTask] in
			await previous?.value
			try? data?.write(to: Self.fileURL, options: .atomic)
		}
	}
}
