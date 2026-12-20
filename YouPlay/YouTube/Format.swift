import Foundation

enum Format {
	private static let locale = Locale(identifier: "it_IT")

	@MainActor
	private static let relativeFormatter: RelativeDateTimeFormatter = {
		let formatter = RelativeDateTimeFormatter()
		formatter.locale = locale
		formatter.unitsStyle = .full
		return formatter
	}()

	@MainActor
	static func relative(_ date: Date) -> String {
		relativeFormatter.localizedString(for: date, relativeTo: .now)
	}

	/// "LIVE ALLE 21:00" if scheduled for today, otherwise "LIVE IL 25/09".
	static func upcoming(_ date: Date) -> String {
		"LIVE \(startTime(date).uppercased())"
	}

	/// "alle 21:00" if today, otherwise "il 25/09".
	static func startTime(_ date: Date) -> String {
		if Calendar.current.isDateInToday(date) {
			return "alle \(date.formatted(.dateTime.hour(.twoDigits(amPM: .omitted)).minute(.twoDigits).locale(locale)))"
		}
		return "il \(date.formatted(.dateTime.day(.twoDigits).month(.twoDigits).locale(locale)))"
	}

	/// A day of the history: "Oggi", "Ieri", "Questa settimana", then "12 dicembre", with the year if it isn't this one.
	static func historyDay(_ date: Date) -> String {
		let calendar = Calendar.current
		if calendar.isDateInToday(date) { return "Oggi" }
		if calendar.isDateInYesterday(date) { return "Ieri" }
		let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: date), to: calendar.startOfDay(for: .now)).day ?? 0
		if days < 7 { return "Questa settimana" }
		let sameYear = calendar.isDate(date, equalTo: .now, toGranularity: .year)
		let style = Date.FormatStyle.dateTime.day().month(.wide).locale(locale)
		return date.formatted(sameYear ? style : style.year())
	}

	static func duration(seconds: Int) -> String {
		let (hours, minutes, rest) = (seconds / 3600, seconds % 3600 / 60, seconds % 60)
		let tail = String(format: "%02d", rest)
		return hours > 0
			? "\(hours):\(String(format: "%02d", minutes)):\(tail)"
			: "\(minutes):\(tail)"
	}

	/// "985K visualizzazioni", "7,1 Mln di visualizzazioni": the same wording InnerTube uses.
	static func views(_ count: Int) -> String {
		func compact(_ value: Double) -> String {
			let text = value >= 10 ? String(Int(value)) : String(format: "%.1f", value)
			return text.replacingOccurrences(of: ".0", with: "").replacingOccurrences(of: ".", with: ",")
		}
		switch count {
		case ..<1000: return "\(count) visualizzazioni"
		case ..<1_000_000: return "\(compact(Double(count) / 1000))K visualizzazioni"
		default: return "\(compact(Double(count) / 1_000_000)) Mln di visualizzazioni"
		}
	}

	/// Parses InnerTube's "2 settimane fa" or "Trasmesso in streaming 3 giorni fa".
	static func date(fromRelative text: String) -> Date? {
		let units: [(Calendar.Component, [String])] = [
			(.minute, ["minut"]), (.hour, ["ora", "ore"]), (.day, ["giorn"]),
			(.weekOfYear, ["settiman"]), (.month, ["mes"]), (.year, ["ann"]), (.second, ["second"]),
		]
		let lowercased = text.lowercased()
		guard
			let match = lowercased.firstMatch(of: /(\d+)\s+([a-zà-ú]+)\s+fa/),
			let count = Int(match.1)
		else { return nil }
		let word = String(match.2)
		guard let unit = units.first(where: { $0.1.contains(where: word.hasPrefix) })?.0 else { return nil }
		// From the start of the minute, so that the same text gives the same date whichever channel answers first,
		// and videos with equal dates keep their order.
		let minute = Date(timeIntervalSinceReferenceDate: (Date.timeIntervalSinceReferenceDate / 60).rounded(.down) * 60)
		return Calendar.current.date(byAdding: unit, value: -count, to: minute)
	}
}
