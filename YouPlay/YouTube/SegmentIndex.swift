import Foundation

/// The `sidx` box of a fragmented MP4: where each segment is in the file, and how long it lasts.
struct SegmentIndex: Sendable {
	struct Segment: Sendable {
		let offset: Int
		let length: Int
		let duration: Double
	}

	let segments: [Segment]

	static func load(for format: AdaptiveFormat) async throws -> SegmentIndex {
		var request = URLRequest(url: format.url)
		request.setValue("bytes=\(format.indexRange.lowerBound)-\(format.indexRange.upperBound)", forHTTPHeaderField: "Range")
		let (data, _) = try await URLSession.shared.data(for: request)
		guard let index = SegmentIndex(data, at: format.indexRange.lowerBound) else {
			throw URLError(.cannotParseResponse)
		}
		return index
	}

	/// `data` starts with the box, found at `start` in the file.
	init?(_ data: Data, at start: Int) {
		let bytes = [UInt8](data)
		var position = 0
		/// A big-endian integer of `count` bytes.
		func read(_ count: Int) -> Int? {
			guard position + count <= bytes.count else { return nil }
			defer { position += count }
			return bytes[position..<position + count].reduce(0) { $0 << 8 | Int($1) }
		}

		guard
			let size = read(4),
			read(4) == 0x73696478, // "sidx"
			let version = read(1),
			read(3 + 4) != nil, // Flags and reference ID.
			let timescale = read(4), timescale > 0,
			// Version 1 has 64-bit times and offsets.
			read(version > 0 ? 8 : 4) != nil, // Earliest presentation time.
			let firstOffset = read(version > 0 ? 8 : 4),
			read(2) != nil,
			let count = read(2)
		else { return nil }

		// Offsets count from the end of the box.
		var offset = start + size + firstOffset
		var segments: [Segment] = []
		for _ in 0..<count {
			// The top bit marks a reference to another index, which YouTube doesn't use.
			guard let reference = read(4), reference >> 31 == 0, let duration = read(4), read(4) != nil else { return nil }
			segments.append(Segment(offset: offset, length: reference, duration: Double(duration) / Double(timescale)))
			offset += reference
		}
		guard !segments.isEmpty else { return nil }
		self.segments = segments
	}
}
