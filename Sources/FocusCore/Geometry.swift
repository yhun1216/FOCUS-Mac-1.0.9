import Foundation

// MARK: - TimetableGeometry

/// Display day is independent of the immutable 06:00 study-accounting day.
public enum TimetableGeometry {
    public struct Segment: Equatable {
        public var day: Int
        public var start: Double
        public var end: Double
        public var lane: Int
        public var lanes: Int
        public var index: Int
    }

    public static func displayDay(_ instant: Date, _ boundary: Int) -> Date {
        instant.addingMinutes(-clamp(boundary, 0, 1439)).startOfDay
    }

    public static func monday(_ date: Date) -> Date {
        let d = date.startOfDay
        return d.addingDays(-((d.dotNetWeekday + 6) % 7))
    }

    public static func start(_ monday: Date, _ day: Int, _ boundary: Int) -> Date {
        monday.startOfDay.addingDays(day).addingMinutes(boundary)
    }

    /// Rounds to `step` minutes (midpoint away from zero).
    public static func snap(_ minutes: Double, _ step: Int = 5) -> Int {
        Int((minutes / Double(step)).rounded(.toNearestOrAwayFromZero)) * step
    }

    /// Lane layout of intervals for the week starting `monday`, days cut at `boundary` minutes.
    public static func layout(_ intervals: [(Date, Date)], _ monday: Date, _ boundary: Int) -> [Segment] {
        var result: [Segment] = []
        for day in 0..<7 {
            let a = start(monday, day, boundary)
            var items: [(index: Int, start: Double, end: Double)] = []
            for (i, s) in intervals.enumerated() {
                let st = max(0, s.0.timeIntervalSince(a) / 60)
                let en = min(1440, s.1.timeIntervalSince(a) / 60)
                if en > st { items.append((i, st, en)) }
            }
            items.sort { x, y in
                if x.start != y.start { return x.start < y.start }
                if x.end != y.end { return x.end > y.end }
                return x.index < y.index
            }
            var laneEnds: [Double] = []
            var cluster: [Segment] = []
            var clusterEnd = -1.0
            func flush() {
                for item in cluster {
                    var s = item
                    s.lanes = laneEnds.count
                    result.append(s)
                }
                cluster.removeAll()
                laneEnds.removeAll()
                clusterEnd = -1
            }
            for item in items {
                if item.start >= clusterEnd && !cluster.isEmpty { flush() }
                var lane = laneEnds.firstIndex { $0 <= item.start } ?? -1
                if lane < 0 {
                    lane = laneEnds.count
                    laneEnds.append(item.end)
                } else {
                    laneEnds[lane] = item.end
                }
                clusterEnd = max(clusterEnd, item.end)
                cluster.append(Segment(day: day, start: item.start, end: item.end, lane: lane, lanes: 1, index: item.index))
            }
            if !cluster.isEmpty { flush() }
        }
        return result
    }

    /// Drag (move) or resize result, snapped to 5 minutes.
    public static func move(_ startIn: Date, _ endIn: Date, dayDelta: Int, minuteDelta: Double, resize: Bool) -> (start: Date, end: Date) {
        let delta = snap(minuteDelta)
        if resize {
            let start = startIn.startOfDay.addingMinutes(Int(startIn.timeOfDayMinutes.rounded(.down)))
            var next = endIn.startOfDay.addingMinutes(snap(endIn.timeOfDayMinutes) + delta + dayDelta * 1440)
            if next < start.addingMinutes(5) { next = start.addingMinutes(5) }
            if next >= start.addingDays(1) { next = start.addingMinutes(1435) }
            return (start, next)
        }
        var moved = startIn.addingDays(dayDelta).addingMinutes(delta)
        moved = moved.startOfDay.addingMinutes(snap(moved.timeOfDayMinutes))
        let duration = max(5, min(1435, (endIn.timeIntervalSince(startIn) / 60).rounded(.toNearestOrEven)))
        return (moved, moved.addingTimeInterval(duration * 60))
    }
}

// MARK: - TimetableTextSize

public enum TimetableTextSize {
    /// Bounded font size (11…9) for a timetable tile.
    public static func forTile(width: Double, height: Double, titleLength: Int) -> Double {
        let innerWidth = max(1, width - 8)
        let innerHeight = max(1, height - 4)
        var size = 11
        while size >= 9 {
            let perLine = max(1, Int(innerWidth / Double(size)))
            let lines = max(1, Int((Double(max(1, titleLength)) / Double(perLine)).rounded(.up)))
            let timeSpace = height >= max(30, Double(size) * 3.5) ? 12.0 : 0
            if Double(lines) * Double(size) * 1.25 + timeSpace <= innerHeight { return Double(size) }
            size -= 1
        }
        return 9
    }
}

// MARK: - RecommendationGeometry

public enum RecommendationGeometry {
    public struct Block: Equatable {
        public var start: Date
        public var end: Date
        public var title: String

        public init(start: Date, end: Date, title: String) {
            self.start = start
            self.end = end
            self.title = title
        }
    }

    public static func clip(_ block: Block, _ start: Date, _ end: Date) -> Block? {
        let a = block.start < start ? start : block.start
        let z = block.end > end ? end : block.end
        return z > a ? Block(start: a, end: z, title: block.title) : nil
    }

    /// "지난 시간" chunk of a 06–23 planning day.
    public static func past(_ day: Date, _ now: Date) -> Block? {
        let d = day.startOfDay
        return clip(Block(start: d.addingHours(6), end: now, title: "지난 시간"), d.addingHours(6), d.addingHours(23))
    }

    public static func merge(_ blocks: [Block]) -> [Block] {
        var titles: [String] = []
        var groups: [String: [Block]] = [:]
        for b in blocks {
            if groups[b.title] == nil { titles.append(b.title) }
            groups[b.title, default: []].append(b)
        }
        var result: [Block] = []
        for title in titles {
            let items = (groups[title] ?? []).enumerated().sorted { x, y in
                if x.element.start != y.element.start { return x.element.start < y.element.start }
                return x.offset < y.offset
            }.map { $0.element }
            var prior: Block?
            for item in items {
                if item.end <= item.start { continue }
                if var p = prior, item.start <= p.end {
                    p.end = item.end > p.end ? item.end : p.end
                    prior = p
                    continue
                }
                if let p = prior { result.append(p) }
                prior = item
            }
            if let p = prior { result.append(p) }
        }
        return result
    }
}

// MARK: - RefreshCadence

/// Wall-clock bucket: date changes and clock edits also invalidate it.
public final class RefreshCadence {
    private var bucket: Int64?

    public init() {}

    public func due(_ now: Date, minutes: Int = 1) -> Bool {
        let size = Double(60 * max(1, minutes))
        let local = now.timeIntervalSince1970 + Double(DotNetDate.calendar.timeZone.secondsFromGMT(for: now))
        let b = Int64((local / size).rounded(.down))
        if bucket == b { return false }
        bucket = b
        return true
    }
}

// MARK: - DeadlineCountdown (§3.24)

public enum DeadlineCountdown {
    /// "D-n" (> 24 h), "mm:ss" (≤ 5 min), duration otherwise, or "마감 초과 · {d}".
    public static func format(_ due: Date, _ now: Date) -> String {
        let left = due.timeIntervalSince(now)
        if left <= 0 {
            return "마감 초과 · " + WorkloadPlan.duration(max(0, Int((-left / 60).rounded(.down))))
        }
        if left / 3600 > 24 {
            return "D-" + String(max(1, now.daysUntil(due)))
        }
        if left / 60 <= 5 {
            let seconds = Int(left.rounded(.up))
            return String(format: "%02d:%02d", seconds / 60, seconds % 60)
        }
        return WorkloadPlan.duration(Int((left / 60).rounded(.up)))
    }
}

// MARK: - WidgetLayout (§1.5)

/// Adaptive one/two-row strip. Font sizes never scale.
public enum WidgetLayout {
    public static let gap = 3.0
    public static let sectionChrome = 6.0
    public static let labelWidth = 32.0
    public static let overflowWidth = 84.0

    public struct Section: Equatable {
        /// -1 = the "+N개 ↗" overflow button.
        public var group: Int
        public var start: Int
        public var count: Int
        public var cardRows: Int

        public var columns: Int { group < 0 ? 0 : (count + cardRows - 1) / cardRows }

        public func width(_ cellWidth: Double) -> Double {
            if group < 0 { return WidgetLayout.overflowWidth }
            return WidgetLayout.sectionChrome + WidgetLayout.labelWidth + WidgetLayout.gap + Double(columns) * cellWidth + Double(columns - 1) * WidgetLayout.gap
        }
    }

    public struct Band: Equatable {
        public var sections: [Section]

        public var rows: Int { sections.isEmpty ? 0 : (sections.map(\.cardRows).max() ?? 0) }
        public var columns: Int { sections.reduce(0) { $0 + $1.columns } }
        public var fixedWidth: Double { sections.reduce(0.0) { $0 + $1.width(0) } + Double(max(0, sections.count - 1)) * WidgetLayout.gap }
        public func width(_ cellWidth: Double) -> Double { fixedWidth + Double(columns) * cellWidth }
        public func height(_ cellHeight: Double) -> Double {
            rows == 0 ? 0 : WidgetLayout.sectionChrome + Double(rows) * cellHeight + Double(rows - 1) * WidgetLayout.gap
        }
    }

    public struct Layout: Equatable {
        public var bands: [Band]
        public var cellWidth: Double
        public var contentWidth: Double
        public var windowWidth: Double
        public var total: Int
        public var hidden: Int

        public var rows: Int { bands.reduce(0) { $0 + $1.rows } }
        public var visible: Int { total - hidden }
        public func contentHeight(_ cellHeight: Double) -> Double {
            bands.reduce(0.0) { $0 + $1.height(cellHeight) } + Double(max(0, bands.count - 1)) * WidgetLayout.gap
        }
    }

    static func sideBySide(_ counts: [Int], _ rows: Int) -> [Band] {
        var sections: [Section] = []
        for (i, n) in counts.enumerated() where n > 0 {
            sections.append(Section(group: i, start: 0, count: n, cardRows: min(rows, n)))
        }
        return sections.isEmpty ? [] : [Band(sections: sections)]
    }

    static func split(_ counts: [Int], _ cutIn: Int) -> [Band] {
        var first: [Section] = []
        var second: [Section] = []
        var cut = cutIn
        for (i, n) in counts.enumerated() {
            let left = clamp(cut, 0, n)
            if left > 0 { first.append(Section(group: i, start: 0, count: left, cardRows: 1)) }
            if n > left { second.append(Section(group: i, start: left, count: n - left, cardRows: 1)) }
            cut = max(0, cut - n)
        }
        return [Band(sections: first), Band(sections: second)]
    }

    static func candidates(_ counts: [Int], _ maxRows: Int, _ marker: Bool) -> [[Band]] {
        let total = counts.reduce(0, +)
        var arrangements: [[Band]] = [sideBySide(counts, 1)]
        if maxRows >= 2 && total > 1 {
            if counts.contains(where: { $0 > 1 }) { arrangements.append(sideBySide(counts, 2)) }
            if total > 1 {
                for cut in 1..<total {
                    arrangements.append(split(counts, cut))
                }
            }
        }
        var result: [[Band]] = []
        for bands in arrangements {
            if !marker {
                result.append(bands)
                continue
            }
            let overflow = Section(group: -1, start: 0, count: 1, cardRows: 1)
            if bands.isEmpty {
                result.append([Band(sections: [overflow])])
                continue
            }
            for b in bands.indices {
                var copy = bands
                copy[b] = Band(sections: bands[b].sections + [overflow])
                result.append(copy)
            }
        }
        return result
    }

    static func width(_ bands: [Band], _ cellWidth: Double) -> Double {
        bands.isEmpty ? 0 : (bands.map { $0.width(cellWidth) }.max() ?? 0)
    }

    static func height(_ bands: [Band], _ cellHeight: Double) -> Double {
        bands.reduce(0.0) { $0 + $1.height(cellHeight) } + Double(max(0, bands.count - 1)) * gap
    }

    static func fitCell(_ bands: [Band], _ preferred: Double, _ availableWidth: Double) -> Double {
        var cell = preferred
        for band in bands {
            if band.fixedWidth > availableWidth { return 0 }
            if band.columns > 0 {
                cell = min(cell, ((availableWidth - band.fixedWidth) / Double(band.columns)).rounded(.down))
            }
        }
        return cell
    }

    static func fit(_ counts: [Int], _ preferredCell: Double, _ minimumCell: Double, _ availableWidth: Double, _ availableHeight: Double,
                    _ cellHeight: Double, _ maxRows: Int, _ marker: Bool) -> (bands: [Band], cell: Double)? {
        if counts.reduce(0, +) == 0 && !marker { return ([], preferredCell) }
        var possible: [(bands: [Band], cell: Double)] = []
        for b in candidates(counts, maxRows, marker) where height(b, cellHeight) <= availableHeight + 0.01 {
            let c = fitCell(b, preferredCell, availableWidth)
            if c >= minimumCell { possible.append((b, c)) }
        }
        if possible.isEmpty { return nil }
        let total = counts.reduce(0, +)
        let bestCell = possible.map { $0.cell }.max() ?? 0
        var best = possible.filter { $0.cell >= bestCell - 0.01 }
        if total <= 3 {
            if let one = best.first(where: { $0.bands.reduce(0) { $0 + $1.rows } <= 1 }) { return one }
        }
        let intact = best.filter { $0.bands.count <= 1 }
        if !intact.isEmpty { best = intact }
        let narrowest = best.map { width($0.bands, $0.cell) }.min() ?? 0
        return best.first { width($0.bands, $0.cell) <= narrowest + 0.01 }
    }

    public static func chooseAdaptive(_ countsIn: [Int], preferredCell preferredIn: Double, minimumCell minimumIn: Double, cellHeight: Double,
                                      headerWidth: Double, availableWidth widthIn: Double, availableHeight heightIn: Double,
                                      preferredWindowWidth: Double? = nil, previewGroup: Int = -1) -> Layout {
        let counts = countsIn.map { max(0, $0) }
        let total = counts.reduce(0, +)
        let availableWidth = max(1, widthIn)
        let availableHeight = max(0, heightIn)
        let minimumCell = max(1, minimumIn)
        let preferredCell = max(minimumCell, preferredIn)
        let maxRows = 2 * cellHeight + sectionChrome + gap <= availableHeight ? 2 : 1
        func finish(_ candidate: (bands: [Band], cell: Double), _ all: Int, _ hidden: Int) -> Layout {
            let content = width(candidate.bands, candidate.cell)
            let window = min(availableWidth, max(headerWidth, max(content, preferredWindowWidth ?? 0)))
            return Layout(bands: candidate.bands, cellWidth: candidate.cell, contentWidth: content, windowWidth: window, total: all, hidden: hidden)
        }
        let absoluteCapacity = Int(((availableWidth + gap) / (minimumCell + gap)).rounded(.down)) * maxRows
        if total <= absoluteCapacity, let full = fit(counts, preferredCell, minimumCell, availableWidth, availableHeight, cellHeight, maxRows, false) {
            return finish(full, total, 0)
        }
        var visible = [Int](repeating: 0, count: counts.count)
        guard var best = fit(visible, minimumCell, minimumCell, availableWidth, availableHeight, cellHeight, maxRows, true) else {
            return Layout(bands: [], cellWidth: minimumCell, contentWidth: 0, windowWidth: min(availableWidth, max(headerWidth, preferredWindowWidth ?? 0)), total: total, hidden: total)
        }
        var changed = true
        while changed && visible.reduce(0, +) < absoluteCapacity {
            changed = false
            for i in counts.indices {
                if visible[i] >= counts[i] { continue }
                if i == previewGroup && counts.indices.contains(where: { $0 != previewGroup && visible[$0] < counts[$0] }) { continue }
                visible[i] += 1
                if let attempt = fit(visible, minimumCell, minimumCell, availableWidth, availableHeight, cellHeight, maxRows, true) {
                    best = attempt
                    changed = true
                } else {
                    visible[i] -= 1
                }
            }
        }
        return finish(best, total, total - visible.reduce(0, +))
    }
}
