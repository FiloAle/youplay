import SwiftUI

/// Followed channels or watched videos, picked from the filter as the Home picks its categories.
struct LibraryScreen: View {
	private enum Section: String, CaseIterable, Identifiable {
		case followed = "Seguiti"
		case history = "Cronologia"

		var id: Self { self }
	}

	@Environment(PlayerModel.self) private var player
	@Environment(SubscriptionStore.self) private var subscriptions
	@Environment(HistoryStore.self) private var history
	@Environment(AppRouter.self) private var router
	@State private var section = Section.followed
	@State private var isImporting = false
	@State private var isManagingCategories = false
	@State private var isConfirmingClear = false
	@State private var importError: String?
	@State private var newCategoryChannelID: String?

	var body: some View {
		@Bindable var router = router

		NavigationStack(path: $router.libraryPath) {
			Group {
				switch section {
				case .followed: FollowedList(newCategoryChannelID: $newCategoryChannelID)
				case .history: HistoryList()
				}
			}
			.miniPlayerInset(player)
			.screenTitle("Libreria", detail: section.rawValue)
			.toolbar {
				actionsMenu
				filterMenu
			}
			.channelNavigation()
		}
		// Like a category in the Home: a section starts from the top with the title expanded, which only a new stack can do.
		.id(section)
		.newCategoryAlert(channelID: $newCategoryChannelID)
		.sheet(isPresented: $isManagingCategories) { ManageCategoriesSheet() }
		.fileImporter(isPresented: $isImporting, allowedContentTypes: [.json]) { importBackup($0) }
		.alert("Importazione non riuscita", isPresented: hasImportError) {
			Button("OK", role: .cancel) {}
		} message: {
			Text(importError ?? "")
		}
	}

	/// First on the right, where the Home has it.
	private var filterMenu: some ToolbarContent {
		ToolbarItem(placement: .topBarTrailing) {
			Menu("Filtra", systemImage: "line.3.horizontal.decrease") {
				Picker("Sezione", selection: $section) {
					ForEach(Section.allCases) { Text($0.rawValue).tag($0) }
				}
				.pickerStyle(.inline)
			}
		}
	}

	/// Just left of the filter, with the actions of the section shown.
	private var actionsMenu: some ToolbarContent {
		ToolbarItem(placement: .topBarTrailing) {
			switch section {
			case .followed: followedActions
			case .history: historyActions
			}
		}
	}

	@ViewBuilder
	private var followedActions: some View {
		if subscriptions.isImporting {
			ProgressView()
		} else {
			Menu("Altro", systemImage: "ellipsis") {
				Button("Gestisci categorie", systemImage: "folder") { isManagingCategories = true }
				Divider()
				Button("Importa", systemImage: "square.and.arrow.down") { isImporting = true }
				let backup = subscriptions.backup(history: history.backup)
				ShareLink(item: backup, preview: SharePreview("Libreria")) {
					Label("Esporta", systemImage: "square.and.arrow.up")
				}
				.disabled(backup.isEmpty)
			}
		}
	}

	private var historyActions: some View {
		Menu("Altro", systemImage: "ellipsis") {
			// Red like the button under it: a menu can't color its text any other way.
			Button(
				history.isPaused ? "Riprendi" : "Sospendi",
				systemImage: history.isPaused ? "play.circle" : "pause.circle",
				role: .destructive
			) {
				history.isPaused.toggle()
			}
			Button("Cancella", systemImage: "trash", role: .destructive) { isConfirmingClear = true }
				.disabled(history.entries.isEmpty)
		}
		// On the button, so it points at where it was asked from.
		.confirmationDialog("Cancellare la cronologia?", isPresented: $isConfirmingClear, titleVisibility: .visible) {
			Button("Cancella", role: .destructive) { history.clear() }
		} message: {
			Text("Spariranno anche i punti in cui hai lasciato i video.")
		}
	}

	private var hasImportError: Binding<Bool> {
		Binding(get: { importError != nil }, set: { if !$0 { importError = nil } })
	}

	/// A backup has the channels, and the history too since it's been in there.
	private func importBackup(_ result: Result<URL, Error>) {
		Task {
			do {
				let url = try result.get()
				let isScoped = url.startAccessingSecurityScopedResource()
				defer { if isScoped { url.stopAccessingSecurityScopedResource() } }
				let data = try Data(contentsOf: url)
				try await subscriptions.importBackup(data)
				history.importBackup(data)
			} catch {
				importError = "Il file selezionato non è un backup valido."
			}
		}
	}
}

/// The followed channels, grouped by category.
private struct FollowedList: View {
	@Binding var newCategoryChannelID: String?

	@Environment(SubscriptionStore.self) private var subscriptions

	private struct ChannelSection: Identifiable {
		let id: String
		let title: String?
		let channels: [Channel]
	}

	var body: some View {
		List(sections) { section in
			if let title = section.title {
				SectionTitle(title: title)
			}
			ForEach(section.channels) { row(for: $0) }
		}
		.contentList()
		.refreshable { await subscriptions.refresh() }
		.overlay {
			if subscriptions.channels.isEmpty {
				ContentUnavailableView(
					"Non segui ancora nessun canale",
					systemImage: "rectangle.stack",
					description: Text("Cerca i tuoi canali preferiti e tocca «Segui» per ritrovarli qui.")
				)
			}
		}
	}

	private func row(for channel: Channel) -> some View {
		NavigationLink(value: ChannelRoute(id: channel.id, name: channel.name)) {
			ChannelRow(channel: channel)
		}
		.contentRow()
		.swipeActions {
			Button("Smetti di seguire", systemImage: "minus.circle", role: .destructive) {
				subscriptions.toggleFollow(channel)
			}
		}
		.contextMenu {
			CategoryMenu(channel: channel, newCategoryChannelID: $newCategoryChannelID)
			Button("Smetti di seguire", systemImage: "minus.circle", role: .destructive) {
				subscriptions.toggleFollow(channel)
			}
		}
	}

	/// Groups by category. With no categories at all, it's a single list with no headers.
	private var sections: [ChannelSection] {
		let sorted = subscriptions.channels.sorted {
			$0.name.localizedStandardCompare($1.name) == .orderedAscending
		}
		let byCategory = subscriptions.categories.compactMap { category -> ChannelSection? in
			let channels = sorted.filter { $0.category == category }
			return channels.isEmpty ? nil : ChannelSection(id: category, title: category, channels: channels)
		}
		let others = sorted.filter { $0.category == nil }
		guard !others.isEmpty else { return byCategory }
		let title = byCategory.isEmpty ? nil : "Senza categoria"
		return byCategory + [ChannelSection(id: "", title: title, channels: others)]
	}
}

/// The videos watched, most recent first, grouped by day.
private struct HistoryList: View {
	@Environment(HistoryStore.self) private var history

	private struct Day: Identifiable {
		let id: String
		var entries: [HistoryEntry]
	}

	var body: some View {
		List(days) { day in
			SectionTitle(title: day.id)
			ForEach(day.entries) { entry in
				VideoRow(video: entry.video, isInHistory: true)
					.swipeActions {
						Button("Rimuovi", systemImage: "minus.circle", role: .destructive) {
							history.remove(entry.id)
						}
					}
			}
		}
		.contentList()
		.overlay {
			if history.entries.isEmpty {
				ContentUnavailableView(
					"Nessun video nella cronologia",
					systemImage: "clock",
					description: Text(history.isPaused
						? "La cronologia è sospesa: puoi riprenderla dal pulsante «…»."
						: "I video che guardi per almeno 30 secondi compaiono qui.")
				)
			}
		}
	}

	private var days: [Day] {
		var days: [Day] = []
		for entry in history.recent {
			let title = Format.historyDay(entry.watchedAt)
			if days.last?.id == title {
				days[days.count - 1].entries.append(entry)
			} else {
				days.append(Day(id: title, entries: [entry]))
			}
		}
		return days
	}
}
